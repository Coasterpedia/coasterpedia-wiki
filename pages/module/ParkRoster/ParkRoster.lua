--[[
	Module:ParkRoster

	Render-free core answering a single question: given a resolved park page,
	what attractions are *currently* there, and what has *formerly* been there?

	Deliberately opinion-free. It returns plain query-fact rows — no ordering,
	no status ranking, no rendering, no display strings. Consumers project and
	sort. This keeps one stable contract shareable across the image-upload
	subject cascade (Module:ImageSubjects), future automated park pages, and
	anything else that needs a park's current-and-former roster, without any
	of them inheriting each other's presentation choices.

	Depends only on Module:CargoUtils for canonical link matching and redirect
	resolution.
]]

require('strict')

local libraryUtil = require('libraryUtil')
local checkType   = libraryUtil.checkType

local cargoUtils = require('Module:CargoUtils')
local cargo      = mw.ext.cargo

local p = {}

-- The three tables carrying an attraction's primary (currently-present)
-- infobox. Each exposes a single-link Park field, a Status, and a Coord.
-- Roller_Coasters covers roller / powered / alpine (the Class column
-- distinguishes them; the roster does not care which).
local ATTRACTION_TABLES = { 'Roller_Coasters', 'Rides', 'Water_Slides' }

-- Each table records indoors its own way, and Water_Slides has no Owner:
-- naming a column a table lacks kills the whole query.
local EXTRA_FIELDS = {
	Roller_Coasters = ',Owner,Category1,Category2,Category3,Category4,Category5,Category6',
	Rides           = ',Owner,Indoor',
	Water_Slides    = ',Environment',
}

-- The stint table: one row per past location. Despite the name it holds
-- every attraction type. `_pageName` is the attraction's *current* page;
-- `Name` is the former name at that stint (often empty = inherited);
-- `Park` is the former park (sometimes a bare, unlinked showman string,
-- which simply won't match a park page — the desired behaviour).
local PAST_TABLE = 'Roller_Coaster_Past_Locations'

-- Synthetic status marker for a formerly-present attraction, mirroring the
-- convention in Module:Maps (which labels past-location points "Relocated").
local RELOCATED_STATUS = 'Relocated'

local DEFAULT_LIMIT = 500

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------

local function emptyToNil(v)
	if v == nil or v == '' then return nil end
	return v
end

--------------------------------------------------------------------------------
-- WHERE builders (pure)
--------------------------------------------------------------------------------

--- Match rows whose Park links (plainly or piped) to any of `titles`,
--- restricted to the main namespace. Returns nil when there are no titles.
local function currentWhere(titles)
	local match = cargoUtils.buildWikilinkMatchClause('Park', titles)
	if not match then return nil end
	return match .. ' AND _pageNamespace = 0'
end
p._currentWhere = currentWhere

--- Match stint rows whose former Park links to any of `titles`. Structurally
--- identical to currentWhere today, kept separate so the two can diverge
--- (e.g. if the stint schema grows) without a shared surprise.
local function formerlyWhere(titles)
	local match = cargoUtils.buildWikilinkMatchClause('Park', titles)
	if not match then return nil end
	return match .. ' AND _pageNamespace = 0'
end
p._formerlyWhere = formerlyWhere

--------------------------------------------------------------------------------
-- Row shaping (pure)
--------------------------------------------------------------------------------

--- Shape a current-occupant row from one of the attraction tables.
--- `lat`/`lon` come from the Coord coordinate field's virtual subfields
--- (Coord__lat / Coord__lon) — numbers, or nil when the attraction has no
--- coordinate. Consumers that need distance (the upload wizard's ride picker)
--- read these; the raw Coord string is not carried (nothing consumed it and
--- lat/lon is the more useful shape, e.g. for a future park-page map).
--- Whether the row says the attraction is indoors: an Indoor category on a
--- coaster, Indoor on a ride, Environment "Indoors" on a water slide.
local function isIndoor(row)
	if row.Indoor == '1' or row.Indoor == 1 or row.Indoor == true then return true end
	if (row.Environment or ''):lower() == 'indoors' then return true end
	for i = 1, 6 do
		local category = cargoUtils.cleanName(row['Category' .. i])
		if category and category:lower() == 'indoor' then return true end
	end
	return false
end
p._isIndoor = isIndoor

--- `park`, `owner` and `location` are raw, for Module:Travelling.classify: a
--- row whose Park links here can still be travelling or in storage.
local function shapeCurrentRow(row, tableName)
	return {
		page     = row._pageName,
		name     = emptyToNil(row.Name),
		status   = emptyToNil(row.Status),
		present  = true,
		opened   = emptyToNil(row.Opened),
		closed   = emptyToNil(row.Closed),
		-- EDTF (A9): also set when the date is uncertain and Opened is empty.
		openedEdtf = emptyToNil(row.Opened_EDTF),
		closedEdtf = emptyToNil(row.Closed_EDTF),
		lat      = tonumber(row.Lat),
		lon      = tonumber(row.Lon),
		park     = emptyToNil(row.Park),
		owner    = emptyToNil(row.Owner),
		location = emptyToNil(row.Location),
		country  = emptyToNil(row.Country),
		image    = emptyToNil(row.Image),
		indoor   = isIndoor(row),
		source   = tableName,
	}
end
p._shapeCurrentRow = shapeCurrentRow

--- Shape a formerly-present row from a stint. `attrInfo` (nil-safe) carries
--- the current attraction's Name (for the former-name fallback) and, when
--- relocation was resolved, its current Park.
local function shapeFormerlyRow(stint, attrInfo, resolveRelocation)
	attrInfo = attrInfo or {}
	local formerName = emptyToNil(stint.Name)
	return {
		page         = stint._pageName,
		name         = formerName or attrInfo.name,   -- former name, else current
		status       = RELOCATED_STATUS,
		present      = false,
		coord        = emptyToNil(stint.PastCoord),
		formerName   = formerName,
		opened       = emptyToNil(stint.Opened),
		closed       = emptyToNil(stint.Closed),
		openedEdtf   = emptyToNil(stint.Opened_EDTF),
		closedEdtf   = emptyToNil(stint.Closed_EDTF),
		nowAt        = resolveRelocation and attrInfo.park or nil,
		-- The attraction's own |image=, as set on its current infobox.
		image        = attrInfo.image,
		-- The table the (still-existing) current attraction lives in, so a
		-- consumer can type-scope formerly-present rows. nil when unresolved.
		currentTable = attrInfo.table,
		source       = PAST_TABLE,
	}
end
p._shapeFormerlyRow = shapeFormerlyRow

--------------------------------------------------------------------------------
-- Attraction lookup for formerly rows
--------------------------------------------------------------------------------

--- Given the stint rows, batch-fetch the current attraction rows they point
--- at (one lookup per attraction table, keyed by _pageName) so formerly rows
--- can fall back to the current Name and — when requested — carry the current
--- Park as "now at". Returns a map: _pageName -> { name, image?, park? }.
function p._fetchAttractionInfo(stints, resolveRelocation)
	local names, seen = {}, {}
	for _, s in ipairs(stints) do
		local pn = s._pageName
		if pn and not seen[pn] then
			seen[pn] = true
			table.insert(names, pn)
		end
	end

	local info = {}
	if #names == 0 then return info end

	local inList = {}
	for _, n in ipairs(names) do
		table.insert(inList, '"' .. cargoUtils.escapeSql(n) .. '"')
	end
	local where  = '_pageName IN (' .. table.concat(inList, ',') .. ') AND _pageNamespace = 0'
	local fields = resolveRelocation and '_pageName,Name,Image,Park' or '_pageName,Name,Image'

	for _, tableName in ipairs(ATTRACTION_TABLES) do
		local res = cargo.query(tableName, fields, { where = where, limit = DEFAULT_LIMIT })
		for _, row in ipairs(res) do
			local pn = row._pageName
			if pn and not info[pn] then
				info[pn] = {
					name  = emptyToNil(row.Name),
					image = emptyToNil(row.Image),
					park  = resolveRelocation and emptyToNil(row.Park) or nil,
					-- The current attraction table (a plain fact: where this
					-- relocated attraction now lives) so a consumer can derive
					-- its type. nil when the attraction no longer exists in any
					-- current table (page gone / fully demolished).
					table = tableName,
				}
			end
		end
	end
	return info
end

--------------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------------

--- Return the roster for a park.
---@param parkPage string   Park page title (canonicalised internally via redirects).
---@param options table|nil { resolveRelocation = boolean } — when true, formerly
---   rows carry `nowAt` (the attraction's current Park). Off by default: it costs
---   the Park column in the lookup and consumers like the upload wizard don't need it.
---   { titles = string[] } — every title the park answers to, when the caller
---   has already asked; saves the redirect lookup.
---   { formerly = false } — current occupants only; skips the stint queries.
---@return table[]  Unordered rows. Current rows: { page, name, status, present=true,
---   opened?, closed?, lat?, lon?, park?, owner?, location?, country?, image?, indoor,
---   source }. Formerly rows: { page, name, status='Relocated',
---   present=false, coord?, formerName?, opened?, closed?, nowAt?, currentTable?,
---   image?, source }. `image` is the attraction's own |image=, raw.
function p.getRoster(parkPage, options)
	checkType('Module:ParkRoster.getRoster', 1, parkPage, 'string')
	if options ~= nil then
		checkType('Module:ParkRoster.getRoster', 2, options, 'table')
	end
	options = options or {}
	local resolveRelocation = options.resolveRelocation == true

	local titles = options.titles or cargoUtils.findAllTitlesForPage(parkPage)
	local rows = {}

	-- Current occupants across the three attraction tables.
	local curWhere = currentWhere(titles)
	if curWhere then
		for _, tableName in ipairs(ATTRACTION_TABLES) do
			local res = cargo.query(tableName,
				'_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,'
					.. 'Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image'
					.. EXTRA_FIELDS[tableName], {
				where = curWhere, limit = DEFAULT_LIMIT,
			})
			for _, row in ipairs(res) do
				table.insert(rows, shapeCurrentRow(row, tableName))
			end
		end
	end

	-- Formerly-present, from stints whose former Park is this park.
	local pastWhere = options.formerly ~= false and formerlyWhere(titles) or nil
	if pastWhere then
		local stints = cargo.query(PAST_TABLE, '_pageName,Name,Park,Opened,Closed,Opened_EDTF,Closed_EDTF,PastCoord', {
			where = pastWhere, limit = DEFAULT_LIMIT,
		})
		if #stints > 0 then
			local attrInfo = p._fetchAttractionInfo(stints, resolveRelocation)
			for _, stint in ipairs(stints) do
				table.insert(rows, shapeFormerlyRow(stint, attrInfo[stint._pageName], resolveRelocation))
			end
		end
	end

	return rows
end

return p
