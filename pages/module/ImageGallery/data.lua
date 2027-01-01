--[[
	Module:ImageGallery/data

	The render-free half of Module:ImageGallery: which documented photos a
	subject has, grouped by the spell each was taken in, and which one leads;
	for a park page, every photo taken there beside the park's roster; and for a
	product page, every installation beside its photos.
	Module:ImageGallery draws them; Module:LeadImage reads leadFilesFor from here
	without loading a renderer.

	imagesFor and leadFilesFor live together because they share a memo -- an
	infobox that has gathered a subject answers a list's lead lookup for it --
	and because both must reach the same lead, which spellRank guarantees.

	See design-system/DR-004-scoped-aggregates.md §4.
]]

require('strict')

local libraryUtil = require('libraryUtil')
local checkType   = libraryUtil.checkType

local cargoUtils = require('Module:CargoUtils')
local Travelling = require('Module:Travelling')
local Scope      = require('Module:Scope')
local cargo      = mw.ext.cargo

local p = {}

local IMAGES_TABLE = 'Images'
local PAST_TABLE   = 'Roller_Coaster_Past_Locations'

-- Images.Type is the class of subject depicted, not the kind of photo. Only
-- these two need naming; every other value is a photo of an attraction and gets
-- identical treatment.
local LOGO_TYPE = 'Logo'
local PARK_TYPE = 'Park'

-- Type is a list field: HOLDS is the only operator it takes.
local TYPE_NOT_LOGO = 'I.Type HOLDS NOT "' .. LOGO_TYPE .. '"'
local TYPE_IS_PARK  = 'I.Type HOLDS "' .. PARK_TYPE .. '"'

-- Cargo joins are LEFT OUTER, so a title with no photos yields one all-empty
-- phantom row. This drops them.
local FILE_PRESENT = 'I._pageName IS NOT NULL AND I._pageName != ""'

-- Fields projected from Images. Licence is deliberately absent: empty on 97.9%
-- of rows, so the caption links through to the File page instead.
local IMAGE_FIELDS = table.concat({
	'I._pageName=File',
	'I.Park=Park',
	-- The showman a travelling ride toured with. A photo records a park OR an
	-- operator, never both, so this is the other half of "which spell is this?".
	'I.Operator=Operator',
	'I.Date=Date',
	-- How much of the date was recorded (1 day, 2 month, 3 year). mw.ext.cargo
	-- returns only the fields asked for, and format_date returns nil without it.
	-- Unprefixed and aliased: 'I.Date__precision' is rejected, and unaliased it
	-- arrives as 'Date  precision'.
	'Date__precision=DatePrecision',
	'I.Author=Author',
	'I.Description=Description',
	'I.Type=Type',
}, ',')

-- Ceiling on each batched query — about an order of magnitude of headroom over a
-- 100-subject result page. The photo query is newest-first across the whole
-- batch, so truncation costs the subject whose photos are all old its lead.
-- Raise this rather than page the query.
local BATCH_LIMIT = 5000

-- A subject's display name lives in whichever attraction or park table holds its
-- infobox, and a gallery is handed only a page title. So every such table in
-- Module:Scope's registry is joined off _pageData in one query and whichever
-- Name comes back non-empty wins, in registry order.
local NAME_TABLES, NAME_FIELDS, NAME_JOIN, NAME_ALIASES = { '_pageData=PD' }, {}, {}, {}
for _, entry in ipairs(Scope.new():tables()) do
	local alias = entry.kind:upper()
	table.insert(NAME_TABLES, entry.name .. '=' .. alias)
	table.insert(NAME_FIELDS, alias .. '.Name=N_' .. entry.kind)
	table.insert(NAME_JOIN, 'PD._pageName=' .. alias .. '._pageName')
	table.insert(NAME_ALIASES, 'N_' .. entry.kind)
end

local function emptyToNil(v)
	if v == nil then return nil end
	v = tostring(v)
	return v ~= '' and v or nil
end

--- Flatten an editor-supplied Wikitext value to something safe to drop into
--- generated wikitext, capped at `limit` characters.
---
--- These values land inside [[File:...|alt=...]], where a stray pipe or bracket
--- corrupts the grid, and inside a JSON payload the parser expands before the
--- gadget parses it, where a bracket pair becomes a link and a quote pair
--- italics. Tags go first: a Description may hold rendered HTML, and unclosed
--- divs emitted into a hidden payload adopt the rest of the article.
---@param text string|nil
---@param limit number
---@return string|nil
function p.plainText(text, limit)
	if text == nil then return nil end
	-- A line break separates words; dropping it glues two park names together.
	text = text:gsub('<!%-%-.-%-%->', ''):gsub('<%s*[Bb][Rr]%s*/?%s*>', ' ')
		:gsub('<[^<>]*>', '')
		:gsub('[%[%]|{}]', ' '):gsub("''+", ' ')
		:gsub('%s+', ' '):match('^%s*(.-)%s*$')
	if text == '' then return nil end
	if mw.ustring.len(text) > limit then
		text = mw.ustring.sub(text, 1, limit - 3) .. '…'
	end
	return text
end
local plainText = p.plainText

--------------------------------------------------------------------------------
-- Title identity
--------------------------------------------------------------------------------

-- Cargo's collation is case- and accent-insensitive, so '=', 'IN' and 'HOLDS'
-- read "SpinOsaurus"/"Spinosaurus" and "Vértigo"/"Vertigo" as one string, where
-- MediaWiki sees two pages (the wiki has ten such pairs). Cargo rejects BINARY
-- and COLLATE in a join, so every row is re-checked here with Lua '=='.

local TITLE_SEPARATOR = '#'

--- The titles in an Images Page-list value ("Title A#Title B#…"), trimmed.
local function splitTitleList(value)
	local titles = {}
	for part in tostring(value or ''):gmatch('[^' .. TITLE_SEPARATOR .. ']+') do
		part = part:match('^%s*(.-)%s*$')
		if part ~= '' then titles[#titles + 1] = part end
	end
	return titles
end

--- Does this Page-list value hold exactly this title — case, accents and all?
local function listHoldsTitle(value, title)
	if title == nil or title == '' then return false end
	for _, held in ipairs(splitTitleList(value)) do
		if held == title then return true end
	end
	return false
end
p._listHoldsTitle = listHoldsTitle

--------------------------------------------------------------------------------
-- Spells
--------------------------------------------------------------------------------

-- Group key for a photo naming neither a park nor an operator. A real answer,
-- not a missing one: the owner of a travelling ride is often not on record, and
-- dates are too patchy to match a photo to a spell. These photos get their own
-- group, shown last.
local UNKNOWN_KEY = ''

--- Unwrap a raw Images.Park value to a bare title, without resolving redirects.
--- Images stores plain titles, so unlike an attraction's Park, unlinked text
--- here IS the park.
local function bareParkTitle(raw)
	local value = emptyToNil(raw)
	if value == nil then return nil end
	local target = cargoUtils.extractLinkTarget(value) or value
	target = target:match('^%s*(.-)%s*$')
	return target ~= '' and target or nil
end

--- Unwrap a raw operator value to a bare showman name. Past_Locations wikilinks
--- these while Images stores them plain; both normalise here so they compare.
local function bareOperator(raw)
	return cargoUtils.cleanName(raw or '')
end

--- One past-locations row read as a spell, by Module:Travelling.spell: the key a
--- photo of it would carry, and whether that key is a park or a showman. A
--- consumer must not get the kind wrong — a showman rendered as a park becomes a
--- wikilink to a venue that does not exist.
---
--- nil key means the stint records neither; callers drop it rather than let it
--- claim the UNKNOWN_KEY photos.
---@param resolved table  link target -> canonical page
---@return string|nil key, string|nil park, string|nil operator
local function eraOf(row, resolved)
	local park, operator = Travelling.spell(row.Park, row.Owner, row.Location)
	park = park and (resolved[park] or park) or nil
	return park or operator, park, operator
end

--- The park link targets a set of stints names, appended to `into`, so the
--- stints and the photos beside them resolve in one query.
local function stintParkTargets(rows, into)
	for _, row in ipairs(rows) do
		local park = Travelling.spell(row.Park, row.Owner, row.Location)
		if park then into[#into + 1] = park end
	end
	return into
end

-- Location too: whether a stint travelled, was stored or stood at a park is
-- Module:Travelling's rule, and it reads all three.
local STINT_FIELDS = '_pageName=PageName,Name=Name,Park=Park,Owner=Owner,'
	.. 'Location=Location,Opened=Opened,Closed=Closed,Ordering=Ordering,'
	.. 'Opened_EDTF=OpenedEdtf,Closed_EDTF=ClosedEdtf'

--- Every past-locations row of these pages, in one query.
local function queryStints(pages)
	if #pages == 0 then return {} end
	local wanted = {}
	for _, page in ipairs(pages) do wanted[page] = true end
	local rows = cargo.query(PAST_TABLE, STINT_FIELDS, {
		where = '_pageName IN (' .. cargoUtils.quoteList(pages) .. ')',
		limit = BATCH_LIMIT,
	}) or {}
	-- Collation guard: a twin's stints would otherwise mark this page's current
	-- park "former".
	local kept = {}
	for _, row in ipairs(rows) do
		if wanted[row.PageName] then kept[#kept + 1] = row end
	end
	return kept
end

--- Spells each page has left, keyed exactly as a photo of one would be. Presence
--- in a page's set is what makes a photo group "former".
---
--- A ride can return to a park it already left, putting one key on two stints;
--- the lower Ordering (more recent) wins, and a numbered stint beats one with
--- none.
---@return table  page -> key -> { park, operator, name, opened, closed, ordering }
local function foldEras(rows, resolved)
	local byPage = {}
	for _, row in ipairs(rows) do
		local key, park, operator = eraOf(row, resolved)
		if key then
			local former = byPage[row.PageName]
			if former == nil then former = {}; byPage[row.PageName] = former end
			local ordering = tonumber(row.Ordering)
			local existing = former[key]
			if existing == nil or (ordering ~= nil
					and (existing.ordering == nil or ordering < existing.ordering)) then
				former[key] = {
					park     = park,
					operator = operator,
					-- The name borne at THIS location; patchy, so nil-able.
					name     = emptyToNil(row.Name),
					opened   = emptyToNil(row.Opened),
					closed   = emptyToNil(row.Closed),
					openedEdtf = emptyToNil(row.OpenedEdtf),
					closedEdtf = emptyToNil(row.ClosedEdtf),
					ordering = ordering,
				}
			end
		end
	end
	return byPage
end

--- The spells a page has left, plus its current park resolved through
--- redirects — two queries, for the in-place upload's location picker.
---@param pageName string
---@param currentPark string|nil  the current park's link target
---@return table former  key -> era
---@return string|nil park  currentPark, canonical
function p.formerEras(pageName, currentPark)
	checkType('Module:ImageGallery/data.formerEras', 1, pageName, 'string')
	local stints = queryStints({ pageName })
	local resolved = cargoUtils.resolvePageTitles(stintParkTargets(stints, { currentPark }))
	local park = currentPark and (resolved[currentPark] or currentPark) or nil
	return foldEras(stints, resolved)[pageName] or {}, park
end

-- An unordered stint is still a known spell, so it must beat an unplaced photo.
local UNORDERED_RANK = math.maxinteger
local UNPLACED_RANK  = math.huge

--- Where a spell sits in the lead cascade, lower leading: the current spell,
--- then each former one by how recently the subject left it, then photos naming
--- no spell. imagesFor orders its groups by this and leadFilesFor picks by it,
--- so an infobox and a list thumbnail cannot disagree about the lead.
---@param key string  a photo's group key; UNKNOWN_KEY when it names no spell
---@param former table  key -> era, for this subject
local function spellRank(key, former)
	if key == UNKNOWN_KEY then return UNPLACED_RANK end
	local era = former[key]
	if era == nil then return 0 end
	if era.ordering == nil then return UNORDERED_RANK end
	return math.max(era.ordering, 0) + 1
end

--------------------------------------------------------------------------------
-- Gather
--------------------------------------------------------------------------------

--- Keep only the rows that name THIS page, in MediaWiki's terms rather than the
--- collation's. Two independent tests, because the collation lets a row through
--- on either side alone:
---   * Target — the _pageData row reached must be this page or a redirect to it;
---   * holds  — the Images value must exactly name the title it was joined
---     against, which for a redirect is the redirect's own title.
local function exactSubjectRows(rows, pageName, holds)
	local kept = {}
	for _, row in ipairs(rows) do
		if row.Target == pageName and holds(row) then
			kept[#kept + 1] = row
		end
	end
	return kept
end

-- The columns the guard reads, on top of IMAGE_FIELDS.
local SUBJECT_FIELDS = 'PD._pageName=Via,PD._pageNameOrRedirect=Target'

--- Every documented photo of pageName, newest first.
local function queryImages(pageName)
	local rows = cargo.query(
		IMAGES_TABLE .. '=I,_pageData=PD',
		IMAGE_FIELDS .. ',' .. SUBJECT_FIELDS .. ',I.Attraction=Attraction',
		{
			join    = 'I.Attraction HOLDS PD._pageName',
			-- HOLDS NOT keeps a row whose Type list is empty — most older File
			-- pages carry none.
			where   = 'PD._pageNameOrRedirect = "' .. cargoUtils.escapeSql(pageName) .. '"'
				.. ' AND ' .. TYPE_NOT_LOGO
				.. ' AND ' .. FILE_PRESENT,
			orderBy = 'I.Date DESC',
			limit   = 500,
		}
	) or {}
	return exactSubjectRows(rows, pageName, function(row)
		return listHoldsTitle(row.Attraction, row.Via)
	end)
end

--- Every documented photo *of a park itself*, newest first. The Type guard is
--- what keeps a park page from inhaling every ride photo filed under it.
local function queryParkImages(pageName)
	local rows = cargo.query(
		IMAGES_TABLE .. '=I,_pageData=PD',
		IMAGE_FIELDS .. ',' .. SUBJECT_FIELDS,
		{
			join    = 'I.Park = PD._pageName',
			where   = 'PD._pageNameOrRedirect = "' .. cargoUtils.escapeSql(pageName) .. '"'
				.. ' AND ' .. TYPE_IS_PARK
				.. ' AND ' .. FILE_PRESENT,
			orderBy = 'I.Date DESC',
			limit   = 500,
		}
	) or {}
	return exactSubjectRows(rows, pageName, function(row)
		return bareParkTitle(row.Park) == row.Via
	end)
end

--- One Images query row as the internal photo row every render path consumes.
--- `park` and `operator` are passed in already normalised, so a group agrees
--- with its rows.
local function photoRow(row, park, operator)
	return {
		file          = emptyToNil(row.File),
		park          = park,
		operator      = operator,
		date          = emptyToNil(row.Date),
		datePrecision = emptyToNil(row.DatePrecision),
		author        = emptyToNil(row.Author),
		description   = emptyToNil(row.Description),
		type          = emptyToNil(row.Type),
	}
end

--------------------------------------------------------------------------------
-- Display names
--------------------------------------------------------------------------------

-- The subject's current display name, threaded in from the infobox in this same
-- {{#invoke:}}. The gallery is a separate invoke and falls through to Cargo.
local subjectNames = {}

--- Drop the threaded names. Tests only.
function p._resetSubjectNames() subjectNames = {} end

--- Record the name an infobox already holds for its page. Set-once.
function p.threadSubjectName(page, name)
	if subjectNames[page] == nil then subjectNames[page] = name end
end

-- Memo of the name lookup: the name, or false for a page Cargo has no name for,
-- so a red-link park is not asked about once per card.
local displayNameCache = {}

--- Drop the looked-up names. Tests only.
function p._resetDisplayNames() displayNameCache = {} end

--- The name each of these pages goes by, batched: a gallery wants the subject's
--- plus one park name per location card. Pages Cargo has no name for are absent.
local function queryDisplayNames(pages)
	local names = {}
	if #pages == 0 then return names end
	local rows = cargo.query(
		table.concat(NAME_TABLES, ','),
		'PD._pageName=Page,' .. table.concat(NAME_FIELDS, ','),
		{
			join  = table.concat(NAME_JOIN, ','),
			where = 'PD._pageName IN (' .. cargoUtils.quoteList(pages) .. ')',
			-- A multitrack coaster stores one row per track and the join
			-- multiplies them out.
			limit = 10 * #pages,
		}
	) or {}
	for _, row in ipairs(rows) do
		local page = emptyToNil(row.Page)
		-- Flattened here: these go into piped wikilinks and parsed prose.
		local name
		for _, alias in ipairs(NAME_ALIASES) do
			name = name or plainText(row[alias], 200)
		end
		if page and name and names[page] == nil then names[page] = name end
	end
	return names
end

--- Look up every name a surface is about to show, in one query. Pages already
--- answered — threaded in, or looked up earlier — are not asked about again.
function p.primeDisplayNames(pages)
	local wanted, seen = {}, {}
	for _, page in ipairs(pages) do
		if page ~= nil and subjectNames[page] == nil
				and displayNameCache[page] == nil and not seen[page] then
			seen[page] = true
			wanted[#wanted + 1] = page
		end
	end
	if #wanted == 0 then return end
	local names = queryDisplayNames(wanted)
	for _, page in ipairs(wanted) do
		displayNameCache[page] = names[page] or false
	end
end

--- The name to show for a page: threaded in, else Cargo's, else the title —
--- which is a real answer (a park recorded as plain text lands there).
---@param pageName string
---@return string
function p.displayNameFor(pageName)
	checkType('Module:ImageGallery.displayNameFor', 1, pageName, 'string')
	local threaded = subjectNames[pageName]
	if threaded then return threaded end

	if displayNameCache[pageName] == nil then p.primeDisplayNames({ pageName }) end
	return displayNameCache[pageName] or pageName
end

--------------------------------------------------------------------------------
-- Per-page gather
--------------------------------------------------------------------------------

-- Memo of the whole result, keyed by page, shared by every surface inside ONE
-- invocation — the infobox's slot, chip and payload. It does not cross
-- {{#invoke:}}s.
local resultCache = {}

-- Memo of the batched lead lookup: a filename, or false for a subject with no
-- photo. Separate because it is derived without the full gather.
local leadFileCache = {}

-- Memo of logoFor: a filename, or false for a page with no logo.
local logoCache = {}

-- Memo of canonicalFile: the slot and the payload both ask.
local canonicalCache = {}

--- Drop every memo. Tests only; a parse never needs it.
function p._resetCache()
	resultCache    = {}
	leadFileCache  = {}
	logoCache      = {}
	canonicalCache = {}
end

--- One subject's photo rows as spell groups in cascade order: the current
--- spell, then each former one by how recently it was left, then the unplaced.
--- Shared by imagesFor and photosOfProduct, so a gallery tile and the subject's
--- own infobox reach the same lead.
---@param imageRows table[]  Images rows for this subject, newest first
---@param former table  key -> era, from foldEras
---@param resolved table  link target -> canonical page
---@return table[] groups, number total  distinct files
local function groupRows(imageRows, former, resolved)
	local groups, order = {}, {}
	local total = 0
	local seenFile = {}

	for _, row in ipairs(imageRows) do
		local file = emptyToNil(row.File)
		-- One file can be tagged with several titles that all resolve here, and the
		-- HOLDS join emits a row per match.
		if file and not seenFile[file] then
			seenFile[file] = true
			local title    = bareParkTitle(row.Park)
			local park     = title and (resolved[title] or title) or nil
			local operator = bareOperator(row.Operator)
			-- One group is one spell, named by the park or the showman, never both.
			local key = park or operator or UNKNOWN_KEY
			local group = groups[key]
			if group == nil then
				local era     = former[key]
				local unknown = key == UNKNOWN_KEY
				-- Prefer the spell's own record: where a legacy photo files a showman
				-- under `park=`, the stint knows he is a person. A branch, not
				-- `era and era.park or park` — an era's nil park is deliberate.
				local groupPark, groupOperator
				if era then
					groupPark, groupOperator = era.park, era.operator
				elseif not unknown then
					groupPark, groupOperator = park, operator
				end
				group = {
					key      = key,
					park     = groupPark,
					operator = groupOperator,
					-- Neither current nor former: claiming either asserts the one
					-- thing we don't know.
					unknown  = unknown,
					-- Former groups only — the as-of-then name.
					name     = era and era.name or nil,
					present  = era == nil and not unknown,
					ordering = era and era.ordering or nil,
					opened   = era and era.opened or nil,
					closed   = era and era.closed or nil,
					openedEdtf = era and era.openedEdtf or nil,
					closedEdtf = era and era.closedEdtf or nil,
					rows     = {},
				}
				groups[key] = group
				order[#order + 1] = group
			end
			total = total + 1
			group.rows[#group.rows + 1] = photoRow(row, park, operator)
		end
	end

	-- A subject with no past locations has one spell, so when no photo names one
	-- they are all of it. Not when some photos do: which of those spells the rest
	-- belong to is still unknown.
	if #order == 1 and order[1].unknown and next(former) == nil then
		order[1].unknown = false
		order[1].present = true
	end

	-- Cascade order, so a relocated ride with nothing at its current park fronts
	-- its last home. Within a rank the query's newest-first order survives.
	local position = {}
	for i, group in ipairs(order) do position[group] = i end
	table.sort(order, function(a, b)
		local ra, rb = spellRank(a.key, former), spellRank(b.key, former)
		if ra ~= rb then return ra < rb end
		return position[a] < position[b]
	end)

	return order, total
end

function p.imagesFor(pageName, opts)
	checkType('Module:ImageGallery.imagesFor', 1, pageName, 'string')
	if opts ~= nil then
		checkType('Module:ImageGallery.imagesFor', 2, opts, 'table')
	end
	opts = opts or {}

	if not opts.bypassCache and resultCache[pageName] then
		return resultCache[pageName]
	end

	-- Page kind comes from the edge: photos filed *against* the page first, and
	-- only with none, photos *of* it as a park. A park is never in its own
	-- Attraction column, so the two probes cannot both match.
	local subjectKind = 'attraction'
	local imageRows   = queryImages(pageName)
	if #imageRows == 0 then
		local parkRows = queryParkImages(pageName)
		if #parkRows > 0 then
			subjectKind = 'park'
			imageRows   = parkRows
		end
	end

	-- Past locations only matter to photos that exist, and a park has none.
	local stints = (subjectKind == 'attraction' and #imageRows > 0)
		and queryStints({ pageName }) or {}

	-- Every park either side names, through redirects in one query.
	local targets = stintParkTargets(stints, {})
	for _, row in ipairs(imageRows) do targets[#targets + 1] = bareParkTitle(row.Park) end
	local resolved = cargoUtils.resolvePageTitles(targets)
	local former = foldEras(stints, resolved)[pageName] or {}

	local order, total = groupRows(imageRows, former, resolved)

	-- With the groups in cascade order, the first row of the first group IS the
	-- lead.
	local lead = nil
	if order[1] then lead = order[1].rows[1] end

	local byPark = {}
	for _, group in ipairs(order) do
		if group.park then byPark[group.park] = group end
	end

	local result = {
		total       = total,
		lead        = lead,
		groups      = order,
		byPark      = byPark,
		parkCount   = #order,
		showHeaders = #order >= 2,
		subjectKind = total > 0 and subjectKind or nil,
	}

	resultCache[pageName] = result
	return result
end

--------------------------------------------------------------------------------
-- The manually-set infobox image
--------------------------------------------------------------------------------

-- An article may set |image= by hand, often on a park to a photo of a ride in
-- it — documented against the ride, so not in the park's own set. It is ADOPTED
-- into the set, display-only, so the trigger opens on what was clicked and the
-- chip counts it.

--- Normalise an infobox |image= value to the File: title the payloads carry.
--- Shared with Module:Infobox/typed, which stamps the same title onto the
--- trigger element — the two must agree exactly or the lookup misses.
---@param raw string|nil
---@return string|nil
function p.fileTitle(raw)
	checkType('Module:ImageGallery.fileTitle', 1, raw, 'string', true)
	local value = emptyToNil(raw)
	if value == nil then return nil end
	value = cargoUtils.extractLinkTarget(value) or value
	value = value:gsub('_', ' '):match('^%s*(.-)%s*$')
	-- The leading colon of an escaped link ([[:File:X.jpg]]) survives
	-- extractLinkTarget, and is not part of the title.
	value = value:gsub('^:%s*', ''):gsub('^[Ff]ile:%s*', '')
	if value == '' then return nil end
	return 'File:' .. value:sub(1, 1):upper() .. value:sub(2)
end

--- Where a File: title lands. A moved file leaves |image= naming its old title,
--- and only the new one has the Images row. A title with no _pageData row maps to
--- itself.
---@param title string  'File:…'
---@return string
function p.canonicalFile(title)
	if canonicalCache[title] then return canonicalCache[title] end
	local bare = title:gsub('^File:', '')
	local rows = cargo.query('_pageData', '_pageTitle=PageTitle,_pageNameOrRedirect=Target', {
		where = '_pageTitle = "' .. cargoUtils.escapeSql(bare) .. '" AND _pageNamespace = 6',
		-- Not 1: the collation reads "Vertigo.jpg" and "Vértigo.jpg" as one.
		limit = 5,
	}) or {}
	local canonical = title
	for _, row in ipairs(rows) do
		if row.PageTitle == bare and emptyToNil(row.Target) then
			canonical = row.Target
			break
		end
	end
	canonicalCache[title] = canonical
	return canonical
end

local function inSet(result, title)
	for _, group in ipairs(result.groups) do
		for _, row in ipairs(group.rows) do
			if row.file == title then return true end
		end
	end
	return false
end

--- The manual image's real title, and whether the subject's set already holds
--- it. Only an image that isn't an exact match costs a query.
---@param result table  an imagesFor result
---@param manualFile string|nil
---@return string|nil title, boolean held
function p.manualTitle(result, manualFile)
	local title = p.fileTitle(manualFile)
	if title == nil then return nil, false end
	if inSet(result, title) then return title, true end
	local canonical = p.canonicalFile(title)
	return canonical, canonical ~= title and inSet(result, canonical)
end

--- The title the manual image should be adopted under, or nil when there is
--- nothing to adopt.
---@param result table  an imagesFor result
---@param manualFile string|nil
---@return string|nil
function p.adoptedTitle(result, manualFile)
	local title, held = p.manualTitle(result, manualFile)
	if held then return nil end
	return title
end

--- The adopted photo's own Images row, so the overlay can credit it. A file with
--- no row still adopts, with nothing but its title.
---@param title string
---@return table
function p.adoptedRow(title)
	local rows = cargo.query(
		IMAGES_TABLE .. '=I',
		IMAGE_FIELDS,
		{
			where = 'I._pageName = "' .. cargoUtils.escapeSql(title) .. '"',
			-- Not 1: the collation reads "Vertigo.jpg" and "Vértigo.jpg" as one.
			limit = 5,
		}
	) or {}
	for _, row in ipairs(rows) do
		if emptyToNil(row.File) == title then
			return photoRow(row, bareParkTitle(row.Park), bareOperator(row.Operator))
		end
	end
	return { file = title }
end

--------------------------------------------------------------------------------
-- Logo (the infobox logo slot)
--------------------------------------------------------------------------------

-- Owner, not Subject: the batch reads below alias their per-row page as Subject.
local LOGO_FIELDS = 'I._pageName=File,I._pageID=PageID,I.Subject=Owner,I.Attraction=Attraction,'
	.. SUBJECT_FIELDS

--- One of logoFor's two reads: logos joined to pageName through `join`.
local function queryLogos(pageName, join, holds)
	local rows = cargo.query(
		IMAGES_TABLE .. '=I,_pageData=PD',
		LOGO_FIELDS,
		{
			join    = join,
			where   = 'PD._pageNameOrRedirect = "' .. cargoUtils.escapeSql(pageName) .. '"'
				.. ' AND I.Type HOLDS "' .. LOGO_TYPE .. '"'
				.. ' AND ' .. FILE_PRESENT,
			orderBy = 'I._pageID DESC',
			limit   = 20,
		}
	) or {}
	return exactSubjectRows(rows, pageName, holds)
end

--- The logo documented for pageName, as a File: title, or nil.
---
--- A logo names its page in subject=, or in attraction= when it is a ride's:
--- the backfill wrote both, and wizard uploads before Oct 2026 only the latter.
--- So two reads, one per column, since HOLDS is a join of its own. A redirect
--- left by a page move still finds the page, as photos do.
---
--- The newest upload wins. A rebrand leaves the old logo on the wiki, and the
--- one uploaded since is the one in use. Images carries no other order for a
--- logo: its Date is when the file was made, and almost none record it.
---@param pageName string
---@return string|nil
function p.logoFor(pageName)
	checkType('Module:ImageGallery/data.logoFor', 1, pageName, 'string')
	local cached = logoCache[pageName]
	if cached ~= nil then return cached or nil end

	local best, bestId = nil, -1
	local function consider(rows)
		for _, row in ipairs(rows) do
			local id = tonumber(row.PageID) or 0
			local file = emptyToNil(row.File)
			if file and id > bestId then best, bestId = file, id end
		end
	end
	consider(queryLogos(pageName, 'I.Subject = PD._pageName', function(row)
		return bareParkTitle(row.Owner) == row.Via
	end))
	consider(queryLogos(pageName, 'I.Attraction HOLDS PD._pageName', function(row)
		return listHoldsTitle(row.Attraction, row.Via)
	end))

	logoCache[pageName] = best or false
	return best
end

--------------------------------------------------------------------------------
-- Photographed pages (the browser's photo filter)
--------------------------------------------------------------------------------

-- Pages are read in batches of this many; the loop stops at the first short one.
local PHOTOGRAPHED_PAGE = 5000
local PHOTOGRAPHED_MAX_PAGES = 10

local photographedCache = {}

--- The _pageIDs of mainTable rows whose own image column is empty but which
--- have a documented photo, so a list surface can filter on "has a photo" the
--- way leadFilesFor would answer it.
---
--- Only the empty-column rows, because the column already answers for the
--- rest; that keeps the ID list in a WHERE short (316 coasters in Nov 2026,
--- against 2,471 with any documented photo). A redirect left by a page move
--- still finds the page, as leadFilesFor does.
---
--- Two shortcuts against leadFilesFor: the join compares titles collation-blind,
--- so one of the ten case-or-accent twin pairs can borrow the other's photos,
--- and a photo is counted whatever park it was taken at.
---
---@param mainTable string    a Cargo table holding one infobox row per page
---@param imageColumn string  its image column
---@param kind string|nil     'attraction' (default) or 'park', as leadFilesFor
---@return string[]  page IDs, as decimal strings
function p.photographedPageIds(mainTable, imageColumn, kind)
	checkType('Module:ImageGallery/data.photographedPageIds', 1, mainTable, 'string')
	checkType('Module:ImageGallery/data.photographedPageIds', 2, imageColumn, 'string')
	-- Both are spliced into the query as identifiers.
	if not mainTable:match('^[%w_]+$') or not imageColumn:match('^[%w_]+$') then
		error('Module:ImageGallery/data.photographedPageIds: bad identifier', 2)
	end
	kind = kind or 'attraction'
	local key = mainTable .. '\0' .. imageColumn .. '\0' .. kind
	if photographedCache[key] then return photographedCache[key] end

	local join, typeGuard
	if kind == 'park' then
		join, typeGuard = 'I.Park = PD._pageName', TYPE_IS_PARK
	else
		join, typeGuard = 'I.Attraction HOLDS PD._pageName', TYPE_NOT_LOGO
	end
	local where = typeGuard .. ' AND ' .. FILE_PRESENT
		-- The third table's LEFT OUTER phantoms: a photo of something with no
		-- row in mainTable.
		.. ' AND M._pageID IS NOT NULL AND M._pageNamespace = 0'
		.. ' AND (M.' .. imageColumn .. ' IS NULL OR M.' .. imageColumn .. ' = "")'

	local ids, offset = {}, 0
	for _ = 1, PHOTOGRAPHED_MAX_PAGES do
		local rows = cargo.query(
			IMAGES_TABLE .. '=I,_pageData=PD,' .. mainTable .. '=M',
			'M._pageID=ID',
			{
				join    = join .. ', PD._pageNameOrRedirect = M._pageName',
				where   = where,
				groupBy = 'M._pageID',
				orderBy = 'M._pageID',
				limit   = PHOTOGRAPHED_PAGE,
				offset  = offset,
			}
		) or {}
		for _, row in ipairs(rows) do
			local id = tonumber(row.ID)
			if id then ids[#ids + 1] = string.format('%d', id) end
		end
		if #rows < PHOTOGRAPHED_PAGE then break end
		offset = offset + PHOTOGRAPHED_PAGE
	end

	photographedCache[key] = ids
	return ids
end

--- Drop the photographed-page sets. Tests only.
function p._resetPhotographed()
	photographedCache = {}
end

--------------------------------------------------------------------------------
-- Batched lead lookup (list surfaces)
--------------------------------------------------------------------------------

--- The lead photo for many subjects at once — the same answer imagesFor gives,
--- in three queries rather than three per row: photos, past locations, and the
--- redirect resolve. Does not build groups or payloads a list row won't render.
---
--- @param pageNames string[]  page names; anything empty or repeated is ignored
--- @param opts table|nil      { kind = 'attraction' (default) | 'park' }
--- @return table  { [pageName] = 'File:Something.jpg' }, absent when the subject
---                has no documented photo.
function p.leadFilesFor(pageNames, opts)
	checkType('Module:ImageGallery.leadFilesFor', 1, pageNames, 'table')
	if opts ~= nil then
		checkType('Module:ImageGallery.leadFilesFor', 2, opts, 'table')
	end
	opts = opts or {}
	local kind = opts.kind or 'attraction'

	local leads, wanted = {}, {}
	local seen = {}
	for _, name in ipairs(pageNames) do
		name = emptyToNil(name)
		if name and not seen[name] then
			seen[name] = true
			-- An infobox on this page has already gathered the subject.
			local gathered = resultCache[name]
			if gathered then
				if gathered.lead then leads[name] = gathered.lead.file end
			elseif leadFileCache[name] ~= nil then
				if leadFileCache[name] ~= false then leads[name] = leadFileCache[name] end
			else
				table.insert(wanted, name)
			end
		end
	end
	if #wanted == 0 then return leads end

	-- Built from `wanted`, not `seen`: a subject served from a memo is not in the
	-- query, so a row claiming to be it is a collation artefact.
	local wantedSet = {}
	for _, name in ipairs(wanted) do wantedSet[name] = true end

	local inList = cargoUtils.quoteList(wanted)
	local join, typeGuard, subjectFields, subjectHolds
	if kind == 'park' then
		-- Photos OF the park, on the same terms as queryParkImages.
		join      = 'I.Park = PD._pageName'
		typeGuard = TYPE_IS_PARK
		subjectFields = ''
		subjectHolds  = function(row) return bareParkTitle(row.Park) == row.Via end
	else
		join      = 'I.Attraction HOLDS PD._pageName'
		typeGuard = TYPE_NOT_LOGO
		subjectFields = ',I.Attraction=Attraction'
		subjectHolds  = function(row) return listHoldsTitle(row.Attraction, row.Via) end
	end
	local photoRows = cargo.query(
		IMAGES_TABLE .. '=I,_pageData=PD',
		'PD._pageNameOrRedirect=Subject,PD._pageName=Via,I._pageName=File,I.Park=Park,'
			.. 'I.Operator=Operator' .. subjectFields,
		{
			join    = join,
			where   = 'PD._pageNameOrRedirect IN (' .. inList .. ')'
				.. ' AND ' .. typeGuard
				.. ' AND ' .. FILE_PRESENT,
			orderBy = 'I.Date DESC',
			limit   = BATCH_LIMIT,
		}
	) or {}
	-- The same two tests exactSubjectRows makes per page, against the asked-for
	-- set.
	local withPhotos = {}
	do
		local kept, listed = {}, {}
		for _, row in ipairs(photoRows) do
			if wantedSet[row.Subject] and subjectHolds(row) then
				kept[#kept + 1] = row
				if not listed[row.Subject] then
					listed[row.Subject] = true
					withPhotos[#withPhotos + 1] = row.Subject
				end
			end
		end
		photoRows = kept
	end

	-- Where each photographed subject has been; a park has no past locations.
	local stints = kind ~= 'park' and queryStints(withPhotos) or {}
	local targets = stintParkTargets(stints, {})
	for _, row in ipairs(photoRows) do targets[#targets + 1] = bareParkTitle(row.Park) end
	local resolved = cargoUtils.resolvePageTitles(targets)
	local formerByPage = foldEras(stints, resolved)

	-- Rows arrive newest-first, so each subject's first row at its best rank is
	-- the lead.
	local bestRank = {}
	for _, row in ipairs(photoRows) do
		local subject = emptyToNil(row.Subject)
		local file    = emptyToNil(row.File)
		if subject and file then
			local title = bareParkTitle(row.Park)
			local key = (title and (resolved[title] or title))
				or bareOperator(row.Operator) or UNKNOWN_KEY
			local rank = spellRank(key, formerByPage[subject] or {})
			if bestRank[subject] == nil or rank < bestRank[subject] then
				bestRank[subject] = rank
				leads[subject]    = file
			end
		end
	end

	-- false, not nil, so a subject with no photo is remembered as answered.
	for _, name in ipairs(wanted) do
		leadFileCache[name] = leads[name] or false
	end
	return leads
end

--------------------------------------------------------------------------------
-- A park's photos, by attraction (park pages)
--------------------------------------------------------------------------------

-- Attractions ride on the roster rather than the photos, so an attraction with
-- none still has an entry: that absence is the gap a park page advertises.
local ParkRoster = require('Module:ParkRoster')

--- Whether pageName is a park article: it has a row in the park table. Asked
--- only when a gallery found no attraction photos, so a ride page never pays.
---@param pageName string
---@return boolean
function p.isParkPage(pageName)
	checkType('Module:ImageGallery/data.isParkPage', 1, pageName, 'string')
	local rows = cargo.query('Amusement_Parks', '_pageName=Page', {
		where = '_pageName = "' .. cargoUtils.escapeSql(pageName) .. '"',
		-- Not 1: the collation reads a case-twin as the same page.
		limit = 5,
	}) or {}
	for _, row in ipairs(rows) do
		if row.Page == pageName then return true end
	end
	return false
end

--- Every photo taken at a park, bucketed by what it shows, beside the park's
--- roster. Render-free and opinion-free: statuses come back raw, and which of
--- them count as "here now" is the renderer's call.
---
--- Photos belong to the park they were TAKEN at (`Images.Park`), never to where
--- the attraction is now. A ride that left keeps its photos from here on this
--- page, and one with none from here is a gap here, however well covered its own
--- page is.
---
--- Six queries plus the roster's: the park's titles, its own status, its park
--- photos, its other photos, and one redirect resolve for the attraction titles
--- those name.
---
---@param parkPage string  canonical park page
---@return table {
---   park        = parkPage,
---   parkStatus  = the park's own Status, raw; nil when it has no row,
---   parkImage   = the park article's own |image=, raw,
---   parkPhotos  = photo rows of the park itself, newest first,
---   attractions = { { page, name, status, current, opened, closed,
---                     openedEdtf, closedEdtf, table,
---                     image, orphan, photos } } -- unordered. `image` is the
---                 attraction's own |image=, raw. `current` is a row from
---                 the attraction's own infobox (its Park is here, any status);
---                 otherwise a past-location stint. `orphan` marks photos filed
---                 against an attraction the roster does not place here.
---   unplaced    = photo rows naming no attraction and not of the park itself,
---   total       = distinct files across all three,
--- }
function p.photosAtPark(parkPage)
	checkType('Module:ImageGallery/data.photosAtPark', 1, parkPage, 'string')

	local titles = cargoUtils.findAllTitlesForPage(parkPage)
	local titleSet = {}
	for _, t in ipairs(titles) do titleSet[t] = true end
	local inList = cargoUtils.quoteList(titles)

	-- Images stores the park as a plain title, so IN reaches it; the collation
	-- is blind to case and accents, so every row is re-checked below.
	local function taken(extraWhere, extraFields)
		local rows = cargo.query(IMAGES_TABLE .. '=I', IMAGE_FIELDS .. (extraFields or ''), {
			where   = 'I.Park IN (' .. inList .. ') AND ' .. extraWhere .. ' AND ' .. FILE_PRESENT,
			orderBy = 'I.Date DESC',
			limit   = BATCH_LIMIT,
		}) or {}
		local kept = {}
		for _, row in ipairs(rows) do
			if titleSet[bareParkTitle(row.Park) or ''] then kept[#kept + 1] = row end
		end
		return kept
	end

	local parkStatus, parkImage
	for _, row in ipairs(cargo.query('Amusement_Parks', '_pageName=Page,Status=Status,Image=Image', {
		where = '_pageName = "' .. cargoUtils.escapeSql(parkPage) .. '"',
		-- Not 1: the collation reads a case-twin as the same page.
		limit = 5,
	}) or {}) do
		if row.Page == parkPage then
			parkStatus = emptyToNil(row.Status)
			parkImage  = emptyToNil(row.Image)
		end
	end

	local parkRows  = taken(TYPE_IS_PARK)
	-- HOLDS NOT keeps a row whose Type list is empty, as the per-page gather does.
	local otherRows = taken(TYPE_NOT_LOGO .. ' AND I.Type HOLDS NOT "' .. PARK_TYPE .. '"',
		',I.Attraction=Attraction')

	local seenFile, total = {}, 0
	local function count(file)
		if file and not seenFile[file] then
			seenFile[file] = true
			total = total + 1
		end
	end

	local parkPhotos = {}
	for _, row in ipairs(parkRows) do
		local file = emptyToNil(row.File)
		if file and not seenFile[file] then
			count(file)
			parkPhotos[#parkPhotos + 1] = photoRow(row, parkPage, nil)
		end
	end

	-- Every attraction title the photos name, through redirects in one query.
	local named = {}
	for _, row in ipairs(otherRows) do
		for _, title in ipairs(splitTitleList(row.Attraction)) do named[#named + 1] = title end
	end
	local resolved = cargoUtils.resolvePageTitles(named)

	local byPage, unplaced = {}, {}
	for _, row in ipairs(otherRows) do
		local file = emptyToNil(row.File)
		if file then
			local pages, seenPage = {}, {}
			for _, title in ipairs(splitTitleList(row.Attraction)) do
				local page = resolved[title] or title
				if not seenPage[page] then
					seenPage[page] = true
					pages[#pages + 1] = page
				end
			end
			if #pages == 0 then
				if not seenFile[file] then unplaced[#unplaced + 1] = photoRow(row, parkPage, nil) end
			else
				-- A photo of two attractions belongs to both.
				for _, page in ipairs(pages) do
					byPage[page] = byPage[page] or {}
					table.insert(byPage[page], photoRow(row, parkPage, nil))
				end
			end
			count(file)
		end
	end

	-- A page can be on the roster twice — a multitrack coaster, or a ride that
	-- came back to a park it had left. Its own infobox wins over a stint.
	local entries, entryOf = {}, {}
	for _, row in ipairs(ParkRoster.getRoster(parkPage, { titles = titles })) do
		local page = row.page
		local existing = page and entryOf[page]
		if page and (existing == nil or (row.present and not existing.current)) then
			local entry = {
				page    = page,
				name    = plainText(row.name, 200) or page,
				status  = row.present and row.status or nil,
				current = row.present == true,
				opened  = row.opened,
				closed  = row.closed,
				openedEdtf = row.openedEdtf,
				closedEdtf = row.closedEdtf,
				table   = row.present and row.source or row.currentTable,
				image   = row.image,
				photos  = byPage[page] or {},
			}
			if existing then
				for i, e in ipairs(entries) do
					if e == existing then entries[i] = entry end
				end
			else
				entries[#entries + 1] = entry
			end
			entryOf[page] = entry
		end
	end

	-- Photos filed here against an attraction the roster does not place here: a
	-- missing past location, or a Park value the roster's wikilink match misses.
	-- The photo is the evidence, so it stays on the page.
	local orphanPages = {}
	for page in pairs(byPage) do
		if not entryOf[page] then orphanPages[#orphanPages + 1] = page end
	end
	table.sort(orphanPages)
	p.primeDisplayNames(orphanPages)
	for _, page in ipairs(orphanPages) do
		entries[#entries + 1] = {
			page   = page,
			name   = p.displayNameFor(page),
			orphan = true,
			photos = byPage[page],
		}
	end

	return {
		park        = parkPage,
		parkStatus  = parkStatus,
		parkImage   = parkImage,
		parkPhotos  = parkPhotos,
		attractions = entries,
		unplaced    = unplaced,
		total       = total,
	}
end


--------------------------------------------------------------------------------
-- A product's photos, by installation (product pages)
--------------------------------------------------------------------------------

-- Ceiling on installations read per attraction table. The biggest products run
-- to a couple of hundred units; this only stops a scope gone wrong.
local PRODUCT_UNIT_LIMIT = 1000

--- Every installation of a product beside its documented photos, from every
--- location it has stood at. Render-free and opinion-free: statuses come back
--- raw, and which of them count as "standing today" is the renderer's call.
---
--- Unlike a park page, a unit's photos are not cut to one stint: a relocated
--- Boomerang is one Boomerang. They come back as the same spell groups, in the
--- same cascade order, as the unit's own page builds, so its tile leads with
--- the photo its infobox shows.
---
--- Installations come through Module:Roster under the product scope, so a unit
--- citing the product under a title it has since been moved from still counts —
--- the same set the installations table and the infobox's count read.
---
---@param productPage string  canonical product page
---@return table {
---   product = productPage,
---   units   = { { page, name, status, opened, closed, openedEdtf, closedEdtf,
---               table, place, kind,
---               park, operator, image, groups, total } } -- unordered. `place` is
---             Module:Travelling's plain label for where it is now, `kind` its
---             classification; `park` /
---             `operator` the spell a photo of it now would be filed under
---             (park canonical); `image` its article's own |image=, raw;
---             `groups` its photos as imagesFor groups them.
---   total   = distinct files across every unit,
--- }
function p.photosOfProduct(productPage)
	checkType('Module:ImageGallery/data.photosOfProduct', 1, productPage, 'string')
	-- Loaded here, not at the top: every infobox loads this module, and only a
	-- product page needs the roster's dependencies.
	local Roster = require('Module:Roster')

	local titles = cargoUtils.findAllTitlesForPage(productPage)
	local scope = Scope.new({ product = productPage }):withTitles(productPage, titles)

	local units, unitOf, pages = {}, {}, {}
	for _, block in ipairs(Roster.forScope(scope, { attractionsOnly = true, limit = PRODUCT_UNIT_LIMIT })) do
		for _, row in ipairs(block.rows) do
			if not unitOf[row.page] then
				local park, operator = Travelling.spell(row.park, row.owner, row.location)
				local where = Travelling.classify(row.park, row.owner, row.location)
				local unit = {
					page     = row.page,
					name     = plainText(row.name, 200) or row.page,
					status   = row.status,
					opened   = row.opened,
					closed   = row.closed,
					openedEdtf = row.openedEdtf,
					closedEdtf = row.closedEdtf,
					table    = block.table,
					place    = plainText(Travelling.label(row.park, row.owner, row.location), 200),
					kind     = where.kind,
					park     = park,
					operator = plainText(operator, 200),
					image    = row.image,
					groups   = {},
					total    = 0,
				}
				units[#units + 1] = unit
				unitOf[row.page] = unit
				pages[#pages + 1] = row.page
			end
		end
	end
	if #pages == 0 then
		return { product = productPage, units = units, total = 0 }
	end

	-- Every photo of every unit, in one read; the same join and guards as the
	-- per-page gather.
	local photoRows = cargo.query(
		IMAGES_TABLE .. '=I,_pageData=PD',
		IMAGE_FIELDS .. ',' .. SUBJECT_FIELDS .. ',I.Attraction=Attraction',
		{
			join    = 'I.Attraction HOLDS PD._pageName',
			where   = 'PD._pageNameOrRedirect IN (' .. cargoUtils.quoteList(pages) .. ')'
				.. ' AND ' .. TYPE_NOT_LOGO
				.. ' AND ' .. FILE_PRESENT,
			orderBy = 'I.Date DESC',
			limit   = BATCH_LIMIT,
		}
	) or {}
	local rowsOf, photographed = {}, {}
	for _, row in ipairs(photoRows) do
		if unitOf[row.Target] and listHoldsTitle(row.Attraction, row.Via) then
			if rowsOf[row.Target] == nil then
				rowsOf[row.Target] = {}
				photographed[#photographed + 1] = row.Target
			end
			table.insert(rowsOf[row.Target], row)
		end
	end

	-- Every park the stints, the photos and the units' own rows name, through
	-- redirects in one query.
	local stints = queryStints(photographed)
	local targets = stintParkTargets(stints, {})
	for _, row in ipairs(photoRows) do targets[#targets + 1] = bareParkTitle(row.Park) end
	for _, unit in ipairs(units) do targets[#targets + 1] = unit.park end
	local resolved = cargoUtils.resolvePageTitles(targets)
	local formerByPage = foldEras(stints, resolved)

	local seenFile, total = {}, 0
	for _, unit in ipairs(units) do
		if unit.park then unit.park = resolved[unit.park] or unit.park end
		local rows = rowsOf[unit.page]
		if rows then
			unit.groups, unit.total = groupRows(rows, formerByPage[unit.page] or {}, resolved)
			for _, group in ipairs(unit.groups) do
				for _, photo in ipairs(group.rows) do
					if not seenFile[photo.file] then
						seenFile[photo.file] = true
						total = total + 1
					end
				end
			end
		end
	end

	return { product = productPage, units = units, total = total }
end

return p
