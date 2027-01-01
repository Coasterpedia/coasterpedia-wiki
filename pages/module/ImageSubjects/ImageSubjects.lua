--[[
	Module:ImageSubjects

	The shared read API for the image-contribution subject cascade
	(Type -> Park -> Ride) and its standalone/travelling escape hatch. Called
	by the upload-wizard gadget now and the reverse-lookup front-end later;
	fully provable offline. Side-effect-free by construction: no writes live
	here — publishing and title-sequence allocation belong to the gadget.

	Read surface:
	  * findNearbyParks(lat, lon)      — EXIF anchor narrowing -> candidate parks
	  * getRidesForPark(parkPage)      — the gated ride picker (thin adapter
	                                     over Module:ParkRoster)
	  * searchAttractions(query)       — name search for the standalone /
	                                     travelling / "can't find the park" branch
	  * getInstallations(page)         — one attraction's past spells, newest
	                                     first (the "past owners" disclosure under
	                                     a search hit)
	  * searchParks(query)             — park name search for the Park picker
	  * titleStem(opts)                — the file-title stem (no sequence number;
	                                     the gadget owns NN)
	  * countryList()                  — the canonical country list for the
	                                     country picker (from TemplateData/values)
	  * storedImages(titles)           — which File pages have their Images row
	                                     yet (the wizard's post-publish check)

	Ordering everywhere is by "photographability" rank, then name; formerly-
	present attractions are pinned to the bottom of a park's list.
]]

require('strict')

local libraryUtil = require('libraryUtil')
local checkType   = libraryUtil.checkType

local getArgs      = require('Module:Arguments').getArgs
local cargoUtils   = require('Module:CargoUtils')
local parkRoster   = require('Module:ParkRoster')
local statusModule = require('Module:Status')
local Scope        = require('Module:Scope')
local Travelling   = require('Module:Travelling')
local cargo      = mw.ext.cargo

local p = {}

-- The wizard's kind keys, keyed by Module:Scope's. Only the spelling differs:
-- the wizard says 'water slide' where the registry says 'slide'.
local WIZARD_KIND = { coaster = 'coaster', ride = 'ride', slide = 'water slide' }

-- Kind -> table, table -> kind, and every attraction table in registry order.
-- Coasters are one table (roller/powered/alpine are subtypes the wizard does
-- not split).
local TYPE_TABLES, TABLE_TYPE, ALL_TABLES = {}, {}, {}
for _, entry in ipairs(Scope.new():tables({ attractionsOnly = true })) do
	local kind = WIZARD_KIND[entry.kind]
	TYPE_TABLES[kind] = entry.name
	TABLE_TYPE[entry.name] = kind
	ALL_TABLES[#ALL_TABLES + 1] = entry.name
end
local PAST_TABLE = 'Roller_Coaster_Past_Locations'

-- Which tables carry Owner and Location is Module:Scope's registry: naming a
-- field a table lacks fails the whole read. An attraction's showman is its Owner;
-- a photo still records it as Images.Operator.
local BASE_FIELDS     = '_pageName,Name,Park,Status,Coord'
local OPTIONAL_FIELDS = { 'Owner', 'Location' }
local function hasColumn(tableName, column)
	local entry = Scope.entry(tableName)
	return entry ~= nil and entry.columns[column] == true
end
local function fieldsFor(tableName)
	local fields = BASE_FIELDS
	for _, field in ipairs(OPTIONAL_FIELDS) do
		if hasColumn(tableName, field) then fields = fields .. ',' .. field end
	end
	return fields
end
p._fieldsFor = fieldsFor

-- A second reference point for parks and attractions: every documented photo
-- records its Park (Page) and Attraction (Page list, '#'-delimited), so a custom
-- park or ride entered through the wizard is discoverable before it has an
-- article. Both hold plain titles — unlike the attraction tables' Park, no link
-- extraction is needed.
local IMAGES_TABLE = 'Images'
-- The park table, and the test for "this title is a park we can send the cascade
-- to": a park page carries an infobox, so it has a row here.
local PARKS_TABLE  = 'Amusement_Parks'
-- Past names/owners/operators, one row per spell, keyed to the subject's own
-- page. Only Type = 'name' is read here: a park is searched by what it was
-- CALLED, which is what a photo's caption records. The table is shared with
-- attractions, which write a name history per location, so every read from it
-- has to say which kind of page it wants — see searchParks.
local HISTORY_TABLE = 'History'

-- Images.Type holds the human label the wizard writes, not the short type key
-- the cascade passes around. Map between them so an Images read can be scoped
-- like the attraction-table reads.
--
-- Type is a LIST field, and it is NOT positionally paired with the Attraction
-- list — Cargo has no such notion — so a multi-valued Type says which kinds
-- appear in the photo and nothing about which attraction is which.
local IMAGE_TYPE_LABEL = {
	['coaster']     = 'Roller coaster',
	['ride']        = 'Ride',
	['water slide'] = 'Water slide',
}
local IMAGE_TYPE_FROM_LABEL = {
	['Roller coaster'] = 'coaster',
	['Ride']           = 'ride',
	['Water slide']    = 'water slide',
}

--- The ONE kind an Images row establishes, or nil.
-- A row naming several kinds establishes none: with no pairing to the Attraction
-- list there is no way to say which of them a given attraction is, and picking
-- the first would mislabel the others. Better untyped than confidently wrong —
-- an untyped row still lists, it just does not claim a kind.
local function imageRowType(raw)
	local found
	for label in string.gmatch(raw or '', '[^#]+') do
		local key = IMAGE_TYPE_FROM_LABEL[label:match('^%s*(.-)%s*$')]
		if key then
			if found and found ~= key then return nil end
			found = key
		end
	end
	return found
end
p._imageRowType = imageRowType

local DEFAULT_LIMIT     = 500
local DEFAULT_RADIUS_KM = 10

-- Photographability rank: what a contributor can most usefully photograph on
-- site now, descending. Ties break alphabetically by name. Unknown sorts last
-- among ranked statuses; anything unrecognised sorts after that.
local STATUS_RANK = {
	['operating']                  = 1,
	['standing but not operating'] = 2,
	['under construction']         = 3,
	['under refurbishment']        = 4,
	['in storage']                 = 5,
	['defunct']                    = 6,
	['planned']                    = 7,
	['cancelled']                  = 8,
	['unknown']                    = 9,
}
local UNRANKED = 10

--------------------------------------------------------------------------------
-- Helpers (pure)
--------------------------------------------------------------------------------

local function emptyToNil(v)
	if v == nil or v == '' then return nil end
	return v
end

local function lc(s) return (s or ''):lower() end

--- Lower-case and strip accents, so a contributor who cannot type a ride's
--- diacritics still reaches it ("muhle" finds "Mühle"). Both sides of every
--- comparison go through here. Lives in Module:CargoUtils so the wizard's search
--- and Module:AttractionBrowser's cannot drift apart on what matches.
local fold = cargoUtils.fold
p._fold = fold

--- How well a row answers what was typed — lower is better, for a plain
--- ascending sort. `alt` is a secondary name the row can also have matched on
--- (a park's former name); pass nil where there is none.
---
--- Relevance leads every search's sort because '%q%' is a SUBSTRING match and
--- the alphabet alone buries the obvious answer — "Carousel" matches 256 rides.
--- Every side folds, so ranking agrees with matching.
---
--- A row with no stored Name is ranked on its title rather than demoted for
--- lacking a column: a red-link park has no Name to store, and demoting it would
--- sort by which table a row came from rather than by what was typed.
local function relevanceRank(qf, page, name, alt)
	page = fold(page or '')
	name = fold(name or '')
	if name == '' then name = page end
	alt  = alt and fold(alt) or nil
	if page == qf then return 0 end                     -- the exact page asked for
	if name == qf then return 1 end                     -- the exact name asked for
	if alt and alt == qf then return 2 end              -- exactly a name it once had
	if name:sub(1, #qf) == qf then return 3 end         -- name starts with it
	if page:sub(1, #qf) == qf then return 4 end         -- title starts with it
	if alt and alt:sub(1, #qf) == qf then return 5 end  -- a former name starts with it
	return 6                                            -- matched somewhere inside
end

--- Split an Images.Attraction Page-list ("Title A#Title B#…", plain titles) into
--- trimmed, non-empty titles. A page title can never contain '#' (reserved for
--- fragments), so it is a safe delimiter and there is no wikilink markup to parse.
local function splitAttractionList(value)
	local out = {}
	if not value or value == '' then return out end
	for part in value:gmatch('[^#]+') do
		local t = part:match('^%s*(.-)%s*$')
		if t ~= '' then table.insert(out, t) end
	end
	return out
end
p._splitAttractionList = splitAttractionList

local function statusRank(status)
	if not status or status == '' then return STATUS_RANK['unknown'] end
	return STATUS_RANK[status:lower()] or UNRANKED
end
p._statusRank = statusRank

--- Order a roster/ride list: present before formerly; within present, by
--- status rank then name; within formerly, by name. Sorts in place, returns it.
local function sortRoster(rows)
	table.sort(rows, function(a, b)
		if a.present ~= b.present then
			return a.present    -- currently-present rides first
		end
		if a.present then
			local ra, rb = statusRank(a.status), statusRank(b.status)
			if ra ~= rb then return ra < rb end
		end
		return lc(a.name) < lc(b.name)
	end)
	return rows
end
p._sortRoster = sortRoster

--- Project a ParkRoster row to the wizard's ride shape.
local function projectRide(row)
	-- Type from the table the attraction (currently) lives in. Present rows
	-- carry it as `source`; formerly-present rows carry it as `currentTable`
	-- (the current home of the relocated attraction), so a formerly row is
	-- type-scoped too — nil only when its attraction no longer exists in any
	-- current table.
	local rideType = TABLE_TYPE[row.source]
		or (row.currentTable and TABLE_TYPE[row.currentTable])
		or nil
	return {
		page       = row.page,
		name       = row.name,
		status     = row.status,
		statusRank = statusRank(row.status),
		type       = rideType,
		-- Coordinate of a current occupant, for client-side distance ordering
		-- against the photo's GPS. Numbers, or nil (no coordinate). Formerly
		-- rows have no lat/lon: distance to a relocated ride is meaningless and
		-- they are pinned to the bottom regardless.
		lat        = row.lat,
		lon        = row.lon,
		present    = row.present,
		formerName = row.formerName,
		opened     = row.opened,
		closed     = row.closed,
		nowAt      = row.nowAt and cargoUtils.stripLink(row.nowAt) or nil,
	}
end
p._projectRide = projectRide

--- Format a number for a NEAR literal without locale/precision surprises.
local function fmtNum(n)
	return string.format('%.10g', n)
end

--- Build a Cargo NEAR clause. Cargo wants the distance as "<number> <unit>".
local function nearClause(coordCol, lat, lon, radiusKm)
	return string.format('%s NEAR (%s,%s,%s km)',
		coordCol, fmtNum(lat), fmtNum(lon), fmtNum(radiusKm))
end
p._nearClause = nearClause

--- Great-circle distance in km between two lat/lon points.
local function haversineKm(lat1, lon1, lat2, lon2)
	local R   = 6371
	local rad = math.pi / 180
	local dLat = (lat2 - lat1) * rad
	local dLon = (lon2 - lon1) * rad
	local a = math.sin(dLat / 2) ^ 2
		+ math.cos(lat1 * rad) * math.cos(lat2 * rad) * math.sin(dLon / 2) ^ 2
	return R * 2 * math.atan(math.sqrt(a), math.sqrt(1 - a))
end
p._haversineKm = haversineKm

--- Distance from a queried row's Lat/Lon aliases to the photo point; nil when
--- the row has no usable coordinate.
function p._rowDistance(row, lat, lon)
	local rlat = tonumber(row.Lat)
	local rlon = tonumber(row.Lon)
	if not rlat or not rlon then return nil end
	return haversineKm(lat, lon, rlat, rlon)
end

--------------------------------------------------------------------------------
-- Redirect resolution
--------------------------------------------------------------------------------

--- Redirect resolution for a whole read at once. `prime` resolves every title a
--- step is about to ask about in one query; `get` answers from that and falls
--- back to asking for one title, so a missed prime costs a query, never a wrong
--- answer.
local function titleResolver()
	local map, r = {}, {}
	function r.prime(titles)
		local wanted = {}
		for _, t in ipairs(titles) do
			if t and t ~= '' and map[t] == nil then wanted[#wanted + 1] = t end
		end
		if #wanted > 0 then
			for t, canonical in pairs(cargoUtils.resolvePageTitles(wanted)) do map[t] = canonical end
		end
	end
	function r.get(title)
		if title == nil or title == '' then return title end
		if map[title] == nil then r.prime({ title }) end
		return map[title]
	end
	return r
end
p._titleResolver = titleResolver

--- The park link targets these rows name, appended to `into`, for one prime.
--- Only a wikilinked Park names a park (Module:Travelling.spell).
local function parkTargets(rows, into)
	into = into or {}
	for _, row in ipairs(rows) do
		local park = Travelling.spell(emptyToNil(row.Park), nil, emptyToNil(row.Location))
		if park then into[#into + 1] = park end
	end
	return into
end

--------------------------------------------------------------------------------
-- findNearbyParks
--------------------------------------------------------------------------------

--- Candidate parks near a photo's GPS. Unions two reads: parks with their own
--- coordinate (Path A, sparse but direct) and coordinated attractions whose
--- park we resolve (Path B, the higher-hit-rate path). Each result carries the
--- attraction(s) that implicated it, as optional evidence, and is ordered
--- nearest-first by the closest contributing coordinate.
---@param lat number
---@param lon number
---@param options table|nil { radiusKm = number (default 10) }
---@return table[]  { page (park), via = { {page,name?}, ... }, dist (km|nil) }
function p.findNearbyParks(lat, lon, options)
	checkType('Module:ImageSubjects.findNearbyParks', 1, lat, 'number')
	checkType('Module:ImageSubjects.findNearbyParks', 2, lon, 'number')
	if options ~= nil then
		checkType('Module:ImageSubjects.findNearbyParks', 3, options, 'table')
	end
	options = options or {}
	local radiusKm = options.radiusKm or DEFAULT_RADIUS_KM

	local byPark = {}
	local function consider(parkPage, dist, viaAttraction)
		if not parkPage or parkPage == '' then return end
		local entry = byPark[parkPage]
		if not entry then
			entry = { page = parkPage, via = {}, dist = dist }
			byPark[parkPage] = entry
		end
		if dist and (not entry.dist or dist < entry.dist) then
			entry.dist = dist
		end
		if viaAttraction then
			table.insert(entry.via, viaAttraction)
		end
	end

	-- Path A: parks with their own coordinate.
	local parkRows = cargo.query(PARKS_TABLE,
		'_pageName,Coordinates__lat=Lat,Coordinates__lon=Lon', {
			where = nearClause('Coordinates', lat, lon, radiusKm) .. ' AND _pageNamespace = 0',
			limit = DEFAULT_LIMIT,
		})
	for _, row in ipairs(parkRows) do
		consider(row._pageName, p._rowDistance(row, lat, lon), nil)
	end

	-- Path B: coordinated attractions -> their (resolved) park. Every table is read
	-- before any park is resolved, so the whole radius costs one redirect lookup.
	local attractionRows = {}
	for _, tableName in ipairs(ALL_TABLES) do
		local rows = cargo.query(tableName,
			'_pageName,Name,Park,Location,Coord__lat=Lat,Coord__lon=Lon', {
				where = nearClause('Coord', lat, lon, radiusKm) .. ' AND _pageNamespace = 0',
				limit = DEFAULT_LIMIT,
			})
		for _, row in ipairs(rows) do attractionRows[#attractionRows + 1] = row end
	end
	local resolve = titleResolver()
	resolve.prime(parkTargets(attractionRows))
	for _, row in ipairs(attractionRows) do
		local target = Travelling.spell(emptyToNil(row.Park), nil, emptyToNil(row.Location))
		if target then
			consider(
				resolve.get(target),
				p._rowDistance(row, lat, lon),
				{ page = row._pageName, name = emptyToNil(row.Name) }
			)
		end
	end

	local results = {}
	for _, entry in pairs(byPark) do
		table.insert(results, entry)
	end
	table.sort(results, function(a, b)
		local da, db = a.dist or math.huge, b.dist or math.huge
		if da ~= db then return da < db end
		return a.page < b.page   -- stable tiebreak
	end)
	return results
end

--------------------------------------------------------------------------------
-- getRidesForPark
--------------------------------------------------------------------------------

--- The gated ride picker: every attraction currently at the park plus those
--- formerly there, ordered by photographability with formerly-present pinned
--- to the bottom and labelled (present=false, status='Relocated', formerName).
---@param parkPage string
---@param options table|nil { resolveRelocation = boolean } — pass through to
---   ParkRoster to populate `nowAt` on formerly rows. Off by default.
---@return table[]  { page, name, status, statusRank, coord?, present,
---   formerName?, opened?, closed?, nowAt? }
function p.getRidesForPark(parkPage, options)
	checkType('Module:ImageSubjects.getRidesForPark', 1, parkPage, 'string')
	if options ~= nil then
		checkType('Module:ImageSubjects.getRidesForPark', 2, options, 'table')
	end
	options = options or {}

	-- Asked once here and handed to the roster, which would otherwise ask again.
	local titles = cargoUtils.findAllTitlesForPage(parkPage)
	local roster = parkRoster.getRoster(parkPage, {
		resolveRelocation = options.resolveRelocation == true,
		titles = titles,
	})

	local rides = {}
	local seen = {}
	for _, row in ipairs(roster) do
		local ride = projectRide(row)
		rides[#rides + 1] = ride
		if ride.page then seen[ride.page] = true end
	end

	-- Union rides documented only via images at this park (custom rides added
	-- through the wizard). Images.Park is a plain title, so it matches the park's
	-- canonical titles directly — no wikilink clause. Each Attraction title is
	-- redirect-resolved first, so a photo tagged with a redirect folds into the
	-- roster's canonical row. Treated as present, with no coordinate (the Images
	-- coordinate is the photo's, not the ride's).
	local inList = {}
	for _, t in ipairs(titles) do
		inList[#inList + 1] = '"' .. cargoUtils.escapeSql(t) .. '"'
	end
	local imgRows = cargo.query(IMAGES_TABLE, 'Attraction,Type', {
		where = 'Park IN (' .. table.concat(inList, ',') .. ')',
		limit = DEFAULT_LIMIT,
	})
	-- Every tagged title the roster did not already name, in one lookup.
	local resolve, unseen = titleResolver(), {}
	for _, row in ipairs(imgRows) do
		for _, title in ipairs(splitAttractionList(row.Attraction)) do
			if not seen[title] then unseen[#unseen + 1] = title end
		end
	end
	resolve.prime(unseen)
	for _, row in ipairs(imgRows) do
		local rideType = imageRowType(row.Type)
		for _, title in ipairs(splitAttractionList(row.Attraction)) do
			local canonical = seen[title] and title or resolve.get(title)
			if not seen[canonical] then
				seen[canonical] = true
				rides[#rides + 1] = {
					page       = canonical,
					name       = canonical,
					status     = nil,
					statusRank = statusRank(nil),
					type       = rideType,
					lat        = nil,
					lon        = nil,
					present    = true,
				}
			end
		end
	end

	return sortRoster(rides)
end

--------------------------------------------------------------------------------
-- Installations (shared by searchAttractions and getInstallations)
--------------------------------------------------------------------------------

--- The identity of ONE installation of an attraction: its page, plus either the
--- park it stood at (canonicalised, so a redirect-linked park does not read as
--- a second installation) or the showman/owner it toured with.
---
--- A LINKED Park means a real park, and a ride at a park has no showman. With no
--- linked park the attraction is travelling or standalone, and the wiki records
--- its showman under either of two conventions: the newer names it in Owner
--- and leaves Park empty, the older puts it straight into Park as plain unlinked
--- text. Owner wins over the unlinked-Park fallback. An owner beside a linked
--- park is a loan, and the photo still files under the park.
---
--- Deriving this identically for a current row and a past stint is what lets the
--- two be COMPARED, so a stint restating where the ride stands today collapses
--- into the current row. Callers pass only the fields their table has.
---
--- The rule is Module:Travelling.spell, shared with the gallery that groups the
--- photos this files. The owner comes back with its markup off: 70-odd stints
--- wikilink the showman. `operator` is the photo's name for it.
---@param resolve table  a titleResolver, primed with this read's park targets
local function installation(page, parkRaw, ownerRaw, locationRaw, resolve)
	local parkPage, operator = Travelling.spell(parkRaw, ownerRaw, locationRaw)
	local park = parkPage and resolve.get(parkPage) or ''
	return {
		parkPage     = parkPage,
		resolvedPark = park,
		operator     = operator,
		key          = page .. '|' .. park .. '|' .. (operator or ''),
	}
end

--- One past-locations row as the picker consumes it. `cur` supplies what the
--- stint itself does not record: the attraction's present name (both as this
--- stint's name fallback and as the "now …" note), its status for ordering, and
--- the table it lives in. A stint's own Name is set ONLY when the ride bore a
--- different name then, so most stints fall back to `cur.name`.
---@param page string
---@param s table  a Roller_Coaster_Past_Locations row
---@param cur table { name?, status?, statusRank, source }
---@param resolve table  a titleResolver
local function stintRow(page, s, cur, resolve)
	local parkRaw = emptyToNil(s.Park)
	local inst    = installation(page, parkRaw, s.Owner, s.Location, resolve)
	local name    = emptyToNil(s.Name) or cur.name or page
	local curName = cur.name or page
	return {
		page        = page,
		name        = name,
		-- Only when the ride runs under a different name today, so the picker can
		-- show "<former> — now <current>".
		currentName = (curName ~= name) and curName or nil,
		formerName  = true,
		status      = cur.status,
		statusRank  = cur.statusRank,
		park        = inst.parkPage and cargoUtils.stripLink(parkRaw) or nil,
		-- Adopt the CANONICAL park, not a redirect the stint linked.
		parkPage    = (inst.resolvedPark ~= '') and inst.resolvedPark or nil,
		operator    = inst.operator,
		location    = emptyToNil(s.Location),
		source      = cur.source,
		-- Stable identity for a per-stint list: page alone repeats.
		key         = inst.key,
	}
end

--------------------------------------------------------------------------------
-- searchAttractions
--------------------------------------------------------------------------------

--- Name search across the (optionally type-scoped) attraction tables, for the
--- standalone / travelling attraction (no park to gate on) and the "can't find
--- the park" fallback. Serves both from one read. Carries a `park` display
--- field so name collisions (two "4 Ring Roller Coaster"s) are distinguishable.
---
--- The scope is a LIST of kinds, since one photo can hold several. Scoping stays
--- here rather than in the caller because each read is capped at DEFAULT_LIMIT —
--- an unscoped search filtered client-side would silently lose hits past the cap.
--- An empty scope means every table.
---@param query string
---@param options table|nil { types = { 'coaster', 'ride', … },
---   type = 'coaster'|'ride'|'water slide' (the single-kind shorthand),
---   includePastNames = boolean (default true) }
---@return table[]  { page, name, status, statusRank, coord?, park?, parkPage?,
---   operator?, location?, source, type?, key, formerName?, currentName? } --
---   `type` is the coarse kind of the table the row came from (nil for an
---   Images-only hit, which has no attraction table); park is
---   display text (may be a plain-text placeholder such as "Stand alone");
---   parkPage is set only when the park is adoptable (a real wikilink in the
---   attraction tables, a park with a page for an Images hit). `operator` is the
---   showman/owner of a park-less installation, present or past; `location` is
---   context only. One page can yield several rows — its present installation and
---   each matching past stint — so `key` (page + park/showman), not `page`,
---   identifies a row. `hasPast` is set on a PRESENT row whose attraction has
---   past locations recorded: the picker's cue to offer an "earlier owners"
---   disclosure, answered by p.getInstallations.
function p.searchAttractions(query, options)
	checkType('Module:ImageSubjects.searchAttractions', 1, query, 'string')
	if options ~= nil then
		checkType('Module:ImageSubjects.searchAttractions', 2, options, 'table')
	end
	options = options or {}

	-- Normalise the scope to a list of recognised kinds, deduped and in the
	-- caller's order. An unrecognised kind contributes nothing rather than
	-- widening the search — silently searching everything would be a worse answer
	-- to a typo than searching nothing.
	local kinds, kindSeen = {}, {}
	local function addKind(t)
		local key = t and lc(t)
		if key and TYPE_TABLES[key] and not kindSeen[key] then
			kindSeen[key] = true
			kinds[#kinds + 1] = key
		end
	end
	for _, t in ipairs(options.types or {}) do addKind(t) end
	-- The shorthand is read alongside, not instead: a caller passing an EMPTY
	-- `types` and a `type` means the one kind, and reading only `types` would
	-- widen that to every table.
	addKind(options.type)

	local tables
	local scoped = #kinds > 0
	if scoped then
		tables = {}
		for _, key in ipairs(kinds) do tables[#tables + 1] = TYPE_TABLES[key] end
	else
		tables = ALL_TABLES
	end
	local includePastNames = options.includePastNames ~= false

	local q = query:match('^%s*(.-)%s*$')
	if q == '' then return {} end
	local like = '%' .. cargoUtils.escapeLikePattern(q) .. '%'

	local seen, out = {}, {}
	-- Every direct row, read before any is emitted, and the resolver both branches
	-- share: parks are resolved in one lookup for the whole search.
	local directRows, resolve = {}, titleResolver()
	-- The direct hits, keyed by page. The stint branch needs a page's current-row
	-- facts (name fallback, "now …" note, status ordering, type scope) whether or
	-- not this branch already found it, and for these pages they are here already
	-- — no second read.
	local direct = {}
	local function add(row, tableName)
		local page = row._pageName
		if not page or seen[page] then return end
		seen[page] = true
		-- Park carries two distinct facts, and consumers need both. `park` is the
		-- display string (what to show); `parkPage` is the link target, and ONLY
		-- exists when the field is actually wikilinked. Plenty of attractions
		-- record a park-shaped placeholder in plain text — "Stand alone",
		-- "Showman" — which reads like a park but has no page behind it, so a
		-- consumer that treats every Park value as a page ends up inventing one.
		local inst = installation(page, emptyToNil(row.Park), row.Owner, row.Location, resolve)
		local entry = {
			page       = page,
			name       = emptyToNil(row.Name),
			status     = emptyToNil(row.Status),
			statusRank = statusRank(row.Status),
			coord      = emptyToNil(row.Coord),
			park       = row.Park and cargoUtils.stripLink(row.Park) or nil,
			parkPage   = row.Park and cargoUtils.extractLinkTarget(row.Park) or nil,
			-- The showman/owner of a travelling or standalone attraction AS IT
			-- STANDS TODAY. Emitted for the same reason a stint's is: the photo's
			-- `operator=` should record who was running the ride when it was taken,
			-- and for a current-era photo that is this. nil for a ride at a park.
			operator   = inst.operator,
			-- Where a park-less attraction is, in its own words ("Travelling",
			-- "Kuta, Bali", "In storage"). Context only — the picker shows it when
			-- there is neither a park nor a showman to show.
			location   = emptyToNil(row.Location),
			source     = tableName,
			-- The present installation's identity, on the same footing as a stint's:
			-- one page can now return several rows (this one plus its past stints),
			-- so the page alone no longer identifies a row for selection.
			key        = inst.key,
		}
		direct[page] = entry
		table.insert(out, entry)
	end

	-- A query that is itself a redirect title resolves to the page it points at, so
	-- typing a ride's former or alternative title reaches the article. Only the
	-- Images branch canonicalised before, which left the attraction tables — where
	-- the ride actually lives — unreachable by any name but the current one. One
	-- indexed _pageData lookup, against the four full scans below.
	local canonical = cargoUtils.resolvePageTitle(q)
	if canonical == q then canonical = nil end

	-- Direct matches over NAME, PAGE TITLE and OWNER. Name alone is not enough:
	-- two attractions can share it (a showman running two "Dodgems"), and only the
	-- title's qualifier tells them apart — so typing the exact title of a page has
	-- to reach that page.
	--
	-- Owner joins them so the CURRENT spell is as searchable as a past one; the
	-- stint branch below has always matched Name/Park/Owner. For a travelling
	-- ride under the newer convention that is the natural query, and often the
	-- only thing separating two namesakes. Water_Slides declares no Owner, so
	-- the clause is built per table.
	local function whereFor(tableName)
		local clauses = {
			string.format('Name LIKE "%s"', like),
			string.format('_pageName LIKE "%s"', like),
		}
		if hasColumn(tableName, 'Owner') then
			clauses[#clauses + 1] = string.format('Owner LIKE "%s"', like)
		end
		if canonical then
			clauses[#clauses + 1] = string.format('_pageName = "%s"', cargoUtils.escapeSql(canonical))
		end
		return '(' .. table.concat(clauses, ' OR ') .. ') AND _pageNamespace = 0'
	end

	-- Whether any read hit its cap, so the picker can say so. A silently truncated
	-- list is worse than a short one: a contributor cannot tell "not on the wiki
	-- yet" from "past the cap", and those call for opposite actions. Asking for one
	-- row MORE than we keep detects the overflow exactly.
	local truncated = false
	for _, tableName in ipairs(tables) do
		local rows = cargo.query(tableName, fieldsFor(tableName), {
			where = whereFor(tableName),
			-- The cut has to be deterministic. Without an ORDER BY the database
			-- returns rows in whatever order it likes, so the surviving 500 were an
			-- arbitrary sample — and the careful sort at the end of this function
			-- was ranking that sample, not the matches.
			orderBy = 'Name, _pageName',
			limit   = DEFAULT_LIMIT + 1,
		})
		if #rows > DEFAULT_LIMIT then truncated = true end
		for i = 1, math.min(#rows, DEFAULT_LIMIT) do
			rows[i]._source = tableName
			directRows[#directRows + 1] = rows[i]
		end
	end

	-- Read ahead of emitting anything, so the parks both branches name resolve in
	-- one lookup rather than one per row.
	local stints = includePastNames and cargo.query(PAST_TABLE, '_pageName,Name,Owner,Park,Location,Ordering', {
		where   = string.format(
			'(Name LIKE "%s" OR Park LIKE "%s" OR Owner LIKE "%s") AND _pageNamespace = 0',
			like, like, like),
		orderBy = '_pageName, Ordering',
		limit   = DEFAULT_LIMIT,
	}) or {}
	resolve.prime(parkTargets(stints, parkTargets(directRows)))
	for _, row in ipairs(directRows) do add(row, row._source) end

	-- Former-name matches. A photo belongs to a SPECIFIC stint, so each stint is
	-- surfaced as its own option rather than collapsed into the current row:
	--   * name      — the stint's Name, falling back to the current name when the
	--                 stint recorded none (past rows often don't).
	--   * parkPage  — set ONLY when the stint's Park is a real wikilink. Plain
	--                 text is a showman/standalone naming no page, and must never
	--                 be adopted as a park.
	--   * operator  — the showman, by `installation` above.
	-- This branch never emits a current row itself; it looks one up only for the
	-- name fallback, the "now …" note, status ordering and type scoping.
	--
	-- It deliberately does NOT reach a stint that kept the ride's CURRENT name:
	-- those record Name = '' and match none of the columns below. Widening the
	-- read to every stint of every matched page is not the answer — "Waltzer"
	-- would drag in ~700 stints. Those are served on demand by p.getInstallations.
	if includePastNames then

		-- Pages whose current row still has to be read. A page the direct branch
		-- returned is not one of them (its facts are in `direct`) but is not
		-- skipped either: a ride found under its current name still has past
		-- stints, and a photo of one belongs to that stint, not to wherever the
		-- ride is today. Noise stays bounded by the query — only stints whose own
		-- Name/Park/Owner matched are in `stints` at all.
		local pages, wantPage = {}, {}
		for _, s in ipairs(stints) do
			local page = s._pageName
			if page and not direct[page] and not wantPage[page] then
				wantPage[page] = true
				table.insert(pages, page)
			end
		end

		-- One batched current-row read per (scoped) table, used purely as a lookup
		-- keyed by page — never emitted as a result itself.
		local current = {}
		if #pages > 0 then
			local inList = {}
			for _, n in ipairs(pages) do
				table.insert(inList, '"' .. cargoUtils.escapeSql(n) .. '"')
			end
			local where = '_pageName IN (' .. table.concat(inList, ',') .. ') AND _pageNamespace = 0'
			for _, tableName in ipairs(tables) do
				-- Only the base columns: this lookup supplies name/status/source, and
				-- each stint derives its own showman from its own row.
				local rows = cargo.query(tableName, BASE_FIELDS, {
					where = where, limit = DEFAULT_LIMIT,
				})
				for _, row in ipairs(rows) do
					if row._pageName and not current[row._pageName] then
						current[row._pageName] = {
							name       = emptyToNil(row.Name),
							status     = emptyToNil(row.Status),
							statusRank = statusRank(row.Status),
							source     = tableName,
						}
					end
				end
			end
		end

		-- One row per stint, deduped on (page, redirect-resolved park, operator):
		-- redirect-equal parks collapse, genuinely distinct stints each stand.
		-- Resolving the park before matching stops one installation reappearing
		-- under a linked-vs-redirect park value. Pre-seeded with the present
		-- installation of every page above, so a past row restating where the ride
		-- stands today collapses into it.
		local stintSeen = {}
		for _, entry in pairs(direct) do stintSeen[entry.key] = true end
		for _, s in ipairs(stints) do
			local page = s._pageName
			local cur  = page and (current[page] or direct[page]) or nil
			-- Skip a stint whose page is not a current attraction of the searched
			-- type (a ride/water-slide scope resolves none of these coaster pages).
			if cur then
				local row = stintRow(page, s, cur, resolve)
				if not stintSeen[row.key] then
					stintSeen[row.key] = true
					table.insert(out, row)
				end
			end
		end

		-- These pages are now fully accounted for; keep the Images branch from
		-- also listing them as custom rides. Only pages that resolved to a
		-- current row of the searched type were emitted, so only those are set.
		for _, page in ipairs(pages) do
			if current[page] then seen[page] = true end
		end
	end

	-- Attractions known only from documented images (a custom ride with no
	-- attraction row of its own). HOLDS LIKE finds rows whose Attraction list
	-- holds a match; the '#'-list is then split and only the titles that
	-- themselves match are kept, since HOLDS matched the row, not every element.
	--
	-- A documented photo records the same three facts an attraction row does, so
	-- an Images-only hit is an installation like any other and its identity is
	-- that literal triple — there is no row elsewhere to key on. Park is a Page
	-- value and is redirect-resolved first, so a photo tagged with a park's
	-- redirect and one tagged with its real title are one installation, not two.
	do
		local where = string.format('Attraction HOLDS LIKE "%s"', like)
		-- Type is a list field, so the test is HOLDS, not '=' — a photo tagged
		-- "Roller coaster#Ride" must answer to a coaster scope AND a ride one, and
		-- '=' would match neither. Several kinds OR together: the row is wanted if
		-- it holds ANY of them.
		if scoped then
			local clauses = {}
			for _, key in ipairs(kinds) do
				local label = IMAGE_TYPE_LABEL[key]
				if label then
					clauses[#clauses + 1] = string.format('Type HOLDS "%s"', cargoUtils.escapeSql(label))
				end
			end
			if #clauses > 0 then
				where = where .. ' AND (' .. table.concat(clauses, ' OR ') .. ')'
			end
		end
		local rows = cargo.query(IMAGES_TABLE, 'Attraction,Park,Operator', {
			where = where, limit = DEFAULT_LIMIT,
		})
		-- Folded, because the SQL that returned these rows folded: the wiki's
		-- collation is accent-insensitive, so `HOLDS LIKE "%u%"` matched a photo
		-- tagged "Mühle" and a raw substring re-test here would then throw it away.
		-- This is the one branch that re-checks a match in Lua, so it is the one
		-- place the two can disagree — and it serves Images-only rides, which have
		-- no article to be found through instead.
		local ql = fold(q)
		-- Every park and every matching title these rows name, resolved in one
		-- lookup before anything is emitted. Images.Park is a plain title, so it
		-- resolves as it stands.
		local wanted = {}
		for _, row in ipairs(rows) do
			wanted[#wanted + 1] = emptyToNil(row.Park)
			for _, title in ipairs(splitAttractionList(row.Attraction)) do
				if not seen[title] and fold(title):find(ql, 1, true) then
					wanted[#wanted + 1] = title
				end
			end
		end
		resolve.prime(wanted)
		-- Gathered before emitting, so the park-existence test below is one read
		-- for every candidate rather than one per photo row.
		local cands, candSeen  = {}, {}
		local parkListed, parkTitles = {}, {}
		for _, row in ipairs(rows) do
			local operator = emptyToNil(row.Operator)
			local parkRaw  = emptyToNil(row.Park)
			local park
			if parkRaw then
				park = resolve.get(parkRaw)
				if not parkListed[park] then
					parkListed[park] = true
					parkTitles[#parkTitles + 1] = park
				end
			end
			for _, title in ipairs(splitAttractionList(row.Attraction)) do
				-- Match on the title as tagged (that is what the user typed
				-- against), but return — and dedupe on — its canonical target.
				if not seen[title] and fold(title):find(ql, 1, true) then
					local canonical = resolve.get(title)
					-- A page an earlier branch already accounted for keeps ITS row:
					-- an attraction row (and its stints) knows more than a photo tag.
					if not seen[canonical] then
						local key = canonical .. '|' .. (park or '') .. '|' .. (operator or '')
						if not candSeen[key] then
							candSeen[key] = true
							cands[#cands + 1] = {
								page = canonical, park = park, operator = operator, key = key,
							}
						end
					end
				end
			end
		end

		-- Which of those parks are parks with a page: only those are adoptable, the
		-- same line the attraction branches draw between a wikilinked Park and a
		-- plain-text one. A photo tagged with a park that has no article keeps it as
		-- display text, so the cascade is never sent to a roster that cannot exist.
		local parkExists = {}
		if #parkTitles > 0 then
			local inList, listed = {}, {}
			for _, t in ipairs(parkTitles) do
				if not listed[t] then
					listed[t] = true
					inList[#inList + 1] = '"' .. cargoUtils.escapeSql(t) .. '"'
				end
			end
			local parkRows = cargo.query(PARKS_TABLE, '_pageName', {
				where = '_pageName IN (' .. table.concat(inList, ',') .. ') AND _pageNamespace = 0',
				limit = DEFAULT_LIMIT,
			})
			for _, r in ipairs(parkRows) do
				if r._pageName then parkExists[r._pageName] = true end
			end
		end

		for _, c in ipairs(cands) do
			table.insert(out, {
				page       = c.page,
				name       = c.page,
				status     = nil,
				statusRank = UNRANKED,
				coord      = nil,
				park       = c.park,
				parkPage   = (c.park and parkExists[c.park]) and c.park or nil,
				operator   = c.operator,
				source     = IMAGES_TABLE,
				key        = c.key,
			})
		end
	end

	-- Which matched attractions have past spells at all, so the picker offers its
	-- "earlier owners" disclosure only where opening one would show something.
	--
	-- A boolean, not a count: getInstallations drops stints that merely restate
	-- the present spell, so a number promised here could disagree with what
	-- opens. GROUPED rather than a plain read because the row cap counts stints,
	-- and "Waltzer" has ~700 — an ungrouped read would hit the cap and silently
	-- hide the disclosure on whichever pages fell past it.
	do
		local pages = {}
		for page in pairs(direct) do
			pages[#pages + 1] = '"' .. cargoUtils.escapeSql(page) .. '"'
		end
		if #pages > 0 then
			local rows = cargo.query(PAST_TABLE, '_pageName', {
				where   = '_pageName IN (' .. table.concat(pages, ',') .. ') AND _pageNamespace = 0',
				groupBy = '_pageName',
				limit   = DEFAULT_LIMIT,
			})
			for _, row in ipairs(rows) do
				local entry = row._pageName and direct[row._pageName]
				-- Only the PRESENT row carries it: a stint is already one of the
				-- spells the disclosure would list.
				if entry then entry.hasPast = true end
			end
		end
	end

	-- Relevance, then status, then name. Status alone buried the obvious answer, so
	-- an exact hit outranks a merely operating one — a defunct Nemesis is still
	-- what "Nemesis" meant. See relevanceRank; an attraction has no `alt` name.
	local qf = fold(q)
	for _, row in ipairs(out) do
		row._relevance = relevanceRank(qf, row.page, row.name)
	end

	-- A page can contribute several rows under one name (its present installation
	-- plus each past stint), so the tie-breaks continue past the name: present
	-- before former (where the ride IS answers more searches than where it was),
	-- then page and stint key for a stable total order.
	table.sort(out, function(a, b)
		if a._relevance ~= b._relevance then return a._relevance < b._relevance end
		if a.statusRank ~= b.statusRank then return a.statusRank < b.statusRank end
		local an, bn = lc(a.name), lc(b.name)
		if an ~= bn then return an < bn end
		if (a.formerName or false) ~= (b.formerName or false) then return not a.formerName end
		if a.page ~= b.page then return a.page < b.page end
		return (a.key or '') < (b.key or '')
	end)

	-- Project the coarse kind from the table each row came from, the same way
	-- projectRide does for a roster row, so the picker can group a multi-kind
	-- search by kind without knowing this module's table names. An Images-only
	-- hit has no attraction table and so no kind — it groups as untyped, exactly
	-- as an Images-only roster row does.
	for _, row in ipairs(out) do
		row.type = TABLE_TYPE[row.source]
		-- Scratch space for the sort above, not part of the row's contract — and it
		-- would otherwise ride out to the gadget in the JSON payload.
		row._relevance = nil
	end
	-- `truncated` is a SECOND return, not a field on the list: the frame API JSON-
	-- encodes this table as an array, and a named key on it would make the encoder
	-- emit an object instead. Callers wanting only the rows keep working unchanged.
	return out, truncated
end

--------------------------------------------------------------------------------
-- getInstallations
--------------------------------------------------------------------------------

--- Every past installation of ONE attraction, newest first — the picker's
--- per-hit "past owners" disclosure. searchAttractions answers "which
--- attraction", this answers "which spell of it", and the split is what keeps
--- the first list pickable ("Waltzer" holds ~700 stints between its matches).
---
--- It is the ONLY way to reach a stint that kept the ride's current name, which
--- searchAttractions structurally cannot find: those rows record Name = ''.
---
--- Ordering 1 is the MOST RECENT past location, so the table's ascending order
--- already reads as a walk back in time — the lead-photo cascade's order.
---@param page string  the attraction's page title
---@return table[]  the same row shape searchAttractions emits for a stint
---   ({ page, name, currentName?, formerName = true, status, statusRank, park?,
---   parkPage?, operator?, location?, source, key, type? }), minus any stint
---   that merely restates where the attraction stands today. Empty when the
---   page is not a current attraction, or has no past locations.
function p.getInstallations(page)
	checkType('Module:ImageSubjects.getInstallations', 1, page, 'string')
	page = page:match('^%s*(.-)%s*$')
	if page == '' then return {} end
	local quoted = '"' .. cargoUtils.escapeSql(page) .. '"'

	-- The attraction as it stands today: stint rows borrow its name, status and
	-- table, and its installation key is what lets a stint restating the present
	-- spell be dropped rather than listed twice. Which of the three tables holds
	-- it is re-derived here — three cheap keyed reads, and the signature stays a
	-- page title.
	--
	-- Cargo's collation is case- and accent-insensitive, so '_pageName = "X"'
	-- also answers for a twin differing only that much. Every read below asks for
	-- a handful of rows and keeps only those literally this page. (A page can
	-- legitimately hold several rows: a multitrack coaster stores one per track.)
	local function isThisPage(row) return row._pageName == page end

	local cur, curRow
	for _, tableName in ipairs(ALL_TABLES) do
		if not cur then
			local rows = cargo.query(tableName, fieldsFor(tableName), {
				where = '_pageName = ' .. quoted .. ' AND _pageNamespace = 0',
				limit = 5,
			})
			local row
			for _, candidate in ipairs(rows) do
				if row == nil and isThisPage(candidate) then row = candidate end
			end
			if row then
				cur = {
					name       = emptyToNil(row.Name),
					status     = emptyToNil(row.Status),
					statusRank = statusRank(row.Status),
					source     = tableName,
				}
				curRow = row
			end
		end
	end
	-- No current row means no facts to hang a stint on (and, for an Images-only
	-- custom ride, no past-locations rows either).
	if not cur then return {} end

	local stints = cargo.query(PAST_TABLE, '_pageName,Name,Owner,Park,Location,Ordering', {
		where   = '_pageName = ' .. quoted .. ' AND _pageNamespace = 0',
		orderBy = 'Ordering',
		limit   = DEFAULT_LIMIT,
	})

	-- The present park and every stint's, in one lookup.
	local resolve = titleResolver()
	resolve.prime(parkTargets(stints, parkTargets({ curRow })))
	local curKey = installation(page, emptyToNil(curRow.Park), curRow.Owner, curRow.Location, resolve).key

	-- Deduped on the installation key, seeded with the present spell: a stint
	-- recording the same park/showman the attraction has today is that same
	-- installation restated, and offering it as a past option would file a photo
	-- to a spell that never ended.
	local seen, out = { [curKey] = true }, {}
	for _, s in ipairs(stints) do
		local row = stintRow(page, s, cur, resolve)
		if isThisPage(s) and not seen[row.key] then
			seen[row.key] = true
			row.type = TABLE_TYPE[row.source]
			table.insert(out, row)
		end
	end
	return out
end

--------------------------------------------------------------------------------
-- searchParks
--------------------------------------------------------------------------------

--- Park name search for the Subject stage's Park picker (type-to-search) and
--- the "can't find the park" fallback. Unions two sources so a park is findable
--- whether or not it has a page of its own:
---   Phase 1 — Amusement_Parks: parks with a page. The primary source; carries
---     Country/State/Status for the picker's context line.
---   Phase 2 — attraction rows whose Park link matches no Amusement_Parks page:
---     red-link parks existing only as a reference on their rides. Mirrors
---     Module:Navplate-Park. Selecting one hands getRidesForPark the canonical
---     link target, closing the gap where a ride page exists but its park page
---     does not.
--- Both phases LIKE, main namespace only, deduped by canonical page. A red-link
--- park has no Name of its own, but its Country/State come from the linked
--- attraction. Facts-only: values are returned raw and the frame adapter cleans
--- them. State disambiguates same-named US parks.
---@param query string
---@param options table|nil  (reserved; none yet)
---@return table[]  { page, name?, country?, state?, status?, formerName? } —
---   best match first, then alphabetical. `formerName` is set only on a park
---   reached through a name it no longer has, and is that name.
function p.searchParks(query, options)
	checkType('Module:ImageSubjects.searchParks', 1, query, 'string')
	if options ~= nil then
		checkType('Module:ImageSubjects.searchParks', 2, options, 'table')
	end

	local q = query:match('^%s*(.-)%s*$')
	if q == '' then return {} end
	local like = '%' .. cargoUtils.escapeLikePattern(q) .. '%'

	local seen, out = {}, {}

	-- Phase 1: parks with their own page.
	local parkRows = cargo.query(PARKS_TABLE, '_pageName,Name,Location,Country,State,Status', {
		where = string.format(
			'(Name LIKE "%s" OR _pageName LIKE "%s") AND _pageNamespace = 0', like, like),
		limit = DEFAULT_LIMIT,
	})
	for _, row in ipairs(parkRows) do
		local page = row._pageName
		if page and not seen[page] then
			seen[page] = true
			local country = emptyToNil(row.Country)
			table.insert(out, {
				page     = page,
				article  = true,
				name     = emptyToNil(row.Name),
				location = emptyToNil(row.Location),
				country  = country,
				-- State disambiguates same-named US parks (e.g. the two "Peppa
				-- Pig Theme Park"s). Only ever set for USA in the cargo data;
				-- guarded to USA so a stray value elsewhere is ignored.
				state   = country == 'USA' and emptyToNil(row.State) or nil,
				status  = emptyToNil(row.Status),
			})
		end
	end

	-- Phase 1b: parks matched by a name they used to have. A contributor filing an
	-- old photo types the name it had THEN — the caption and the ticket both say
	-- "Camelot", not whatever the site is called now — and Amusement_Parks holds
	-- only the current name. The History table records each past name against the
	-- park's page, so the search follows it back.
	--
	-- After Phase 1 deliberately: a park still called what was typed beats one
	-- that was called it once, and `seen` keeps the direct hit.
	--
	-- The matched historic name rides out as `formerName` so the picker can say
	-- why a park that does not appear to match is in the list.
	--
	-- Scoped to parks by the join, and it has to be: attractions write
	-- Type = 'name' rows against their own pages too, and unscoped this read
	-- would spend its row limit on rides and lose the park entirely. The join
	-- also carries the context line back in the same read, which used to take a
	-- second batched Amusement_Parks lookup.
	--
	-- Cargo joins are LEFT OUTER, which emits a row per History match with an
	-- all-empty right side; the IS NOT NULL guard is what makes this an inner
	-- join. Aliases are mandatory here — a table-qualified _pageName comes back
	-- under a key Lua cannot address.
	local H, P = HISTORY_TABLE, PARKS_TABLE
	local histRows = cargo.query(H .. ',' .. P,
		H .. '._pageName=Page,' .. H .. '.Name=FormerName,'
			.. P .. '.Name=Name,' .. P .. '.Location=Location,' .. P .. '.Country=Country,'
			.. P .. '.State=State,' .. P .. '.Status=Status', {
		join    = H .. '._pageID=' .. P .. '._pageID',
		where   = string.format(
			'%s.Type = "name" AND %s.Name LIKE "%s" AND %s._pageNamespace = 0 '
				.. 'AND %s._pageID IS NOT NULL',
			H, H, like, H, P),
		groupBy = H .. '._pageName,' .. H .. '.Name',
		limit   = DEFAULT_LIMIT,
	})
	for _, row in ipairs(histRows) do
		local page = row.Page
		if page and not seen[page] then
			seen[page] = true
			local country = emptyToNil(row.Country)
			table.insert(out, {
				page       = page,
				article    = true,
				name       = emptyToNil(row.Name),
				location   = emptyToNil(row.Location),
				country    = country,
				state      = country == 'USA' and emptyToNil(row.State) or nil,
				status     = emptyToNil(row.Status),
				formerName = emptyToNil(row.FormerName),
			})
		end
	end

	-- Phase 2 reads red-link parks referenced only by attraction rows; Phase 3,
	-- parks known only from documented images (a custom park entered through the
	-- wizard). Both are read before either emits, so every park they name resolves
	-- in one lookup. A title Phase 1 already found is canonical and not asked.
	local attractionParks = {}
	for _, tableName in ipairs(ALL_TABLES) do
		local rows = cargo.query(tableName, 'Park,Location,Country,State', {
			where   = string.format('Park LIKE "%s" AND _pageNamespace = 0', like),
			groupBy = 'Park',
			limit   = DEFAULT_LIMIT,
		})
		for _, row in ipairs(rows) do attractionParks[#attractionParks + 1] = row end
	end
	local imgParks = cargo.query(IMAGES_TABLE, 'Park', {
		where   = string.format('Park LIKE "%s"', like),
		groupBy = 'Park',
		limit   = DEFAULT_LIMIT,
	})
	local resolve, unseen = titleResolver(), {}
	for _, target in ipairs(parkTargets(attractionParks)) do
		if not seen[target] then unseen[#unseen + 1] = target end
	end
	for _, row in ipairs(imgParks) do
		local target = emptyToNil(row.Park)
		if target and not seen[target] then unseen[#unseen + 1] = target end
	end
	resolve.prime(unseen)

	-- Phase 2.
	local targetSeen = {}
	for _, row in ipairs(attractionParks) do
		-- Only a wikilinked Park names a park (Module:Travelling.spell): bare text
		-- is a showman, with no page to select.
		local target = Travelling.spell(emptyToNil(row.Park), nil, emptyToNil(row.Location))
		if target and not targetSeen[target] then
			targetSeen[target] = true
			local canonical = seen[target] and target or resolve.get(target)
			if not seen[canonical] then
				seen[canonical] = true
				-- No page of its own -> no Name; Country/State come from the
				-- linked attraction. State is USA-guarded to match Phase 1.
				local country = emptyToNil(row.Country)
				table.insert(out, {
					page     = canonical,
					location = emptyToNil(row.Location),
					country  = country,
					state   = country == 'USA' and emptyToNil(row.State) or nil,
				})
			end
		end
	end

	-- Phase 3. Images.Park is a plain title; no Name/Country/State, so these come
	-- back page-only, exactly like a Phase-2 red-link park.
	for _, row in ipairs(imgParks) do
		local target = emptyToNil(row.Park)
		if target then
			local canonical = seen[target] and target or resolve.get(target)
			if not seen[canonical] then
				seen[canonical] = true
				table.insert(out, { page = canonical })
			end
		end
	end

	-- Relevance, then the alphabet. Alphabetical alone had the same fault the
	-- attraction search was fixed for: "Sea World" is a substring of a dozen park
	-- titles, and A–Z is no help in telling which one was asked for. A park matched
	-- only by a former name ranks on that name too, so typing what a park used to
	-- be called still puts it first.
	local qf = fold(q)
	for _, row in ipairs(out) do
		row._relevance = relevanceRank(qf, row.page, row.name, row.formerName)
	end
	table.sort(out, function(a, b)
		if a._relevance ~= b._relevance then return a._relevance < b._relevance end
		return lc(a.page) < lc(b.page)
	end)
	-- Scratch space for the sort, not part of the row's contract — and it would
	-- otherwise ride out to the gadget in the JSON payload.
	for _, row in ipairs(out) do row._relevance = nil end
	return out
end

--------------------------------------------------------------------------------
-- titleStem
--------------------------------------------------------------------------------

--- Build the file-title stem, no sequence number. The gadget owns NN because
--- only it holds the batch in memory and only it does the write; same-batch
--- de-confliction is impossible anywhere else.
---   name + park -> "Name (Park) YYYY"
---   name only   -> "Name YYYY"            (standalone / travelling)
---   no name     -> "Unidentified photo YYYY"
--- Year is appended when supplied (EXIF capture year, else upload year); the
--- raw Type label is never used as identity.
---@param opts table { name?, park?, year? }
---@return string
function p.titleStem(opts)
	checkType('Module:ImageSubjects.titleStem', 1, opts, 'table')
	local name = emptyToNil(opts.name)
	local park = emptyToNil(opts.park)
	local year = emptyToNil(opts.year and tostring(opts.year) or nil)

	local stem
	if name and park then
		stem = string.format('%s (%s)', name, park)
	elseif name then
		stem = name
	else
		stem = 'Unidentified photo'
	end
	if year then
		stem = stem .. ' ' .. year
	end
	return stem
end

--------------------------------------------------------------------------------
-- countryList
--------------------------------------------------------------------------------

--- The canonical country list for the Subject stage's country picker. Sourced
--- from Module:Infobox/values — the same suggestedvalues the infobox
--- TemplateData uses — so updating the list on-wiki updates the picker with no
--- gadget change. Returned verbatim: 'UK'/'USA'/'ship' are the forms parks
--- actually store. The picker also allows free text, so this need not be
--- exhaustive.
---@return string[]
function p.countryList()
	-- Required lazily: only the country read needs it, not the cascade reads.
	return require('Module:Infobox/values').country
end

--------------------------------------------------------------------------------
-- storedImages
--------------------------------------------------------------------------------

-- One parse carries the whole list in its URL, so the gadget sends a chunk.
local STORED_IMAGES_MAX = 100

--- Which of these File pages Cargo holds an Images row for. The wizard asks after
--- publishing: it purges articles only for photos whose row has landed, and
--- re-saves the File pages whose row never did.
---@param titles string[]  full page names as _pageName stores them, "File:X.jpg"
---@return string[]        the ones with a row, in no particular order
function p.storedImages(titles)
	checkType('Module:ImageSubjects.storedImages', 1, titles, 'table')
	if #titles == 0 then return {} end
	if #titles > STORED_IMAGES_MAX then
		error('storedImages: at most ' .. STORED_IMAGES_MAX .. ' titles at a time')
	end
	local rows = cargo.query(IMAGES_TABLE, '_pageName=Page', {
		where   = '_pageName IN (' .. cargoUtils.quoteList(titles) .. ')',
		groupBy = '_pageName',
		limit   = #titles,
	})
	local out = {}
	for _, row in ipairs(rows) do out[#out + 1] = row.Page end
	return out
end

--------------------------------------------------------------------------------
-- Frame API (gadget transport)
--
-- The gadget cannot run Cargo (action=cargoquery is admin-only), so it reads the
-- cascade as Module:AttractionBrowser is read: action=parse of an #invoke whose
-- JSON output is wrapped in a hidden <div> and extracted browser-side.
--
-- ONE dispatch entry, not a frame function per read: the natural names are the
-- pure contract, shared with on-wiki Lua callers, and must not be made
-- frame-aware. `fn` selects; the pure functions are called untouched.
--
-- Display strings are cleaned HERE, at the transport boundary, so they stay
-- facts-only for Lua consumers. A raw Name like ''unknown'' or [[X|Y]] would
-- otherwise be re-parsed as italics or a link inside the emitted div.
--------------------------------------------------------------------------------

--- Emit a payload as the hidden data div the gadget extracts. Distinct class
--- from AB's `ab-data` so a page hosting both gadgets never cross-reads.
local function wrapJson(data)
	return '<div class="imagesubjects-data" style="display:none">' ..
		mw.text.jsonEncode(data) .. '</div>'
end
p._wrapJson = wrapJson

local function cleanFields(row, fields)
	for _, f in ipairs(fields) do
		row[f] = cargoUtils.cleanName(row[f])
	end
end

--- Lifecycle group ('live' / 'transit' / 'ended') for a row's status, so the
--- picker can paint it with .t-status--<group>. Module:Status owns the
--- name→group map and nothing else may restate it, which is why this is here
--- rather than derived from statusRank on the client.
---
--- Set only when the row actually has a status: p.group() is total and answers
--- 'ended' for nil, which would paint a status-less row red for saying nothing.
--- Applied at the API boundary beside cleanFields rather than in the pure reads
--- — it is a rendering fact, and only the rendered list wants it.
local function tagStatusGroup(row)
	if row.status and row.status ~= '' then
		row.statusGroup = statusModule.group(row.status)
	end
end

-- fn -> handler(args) -> wrapped JSON string. Each reads the getArgs table,
-- coerces (args arrive as strings), calls the pure function, cleans display
-- strings, and wraps. Errors bubble to pcallWrapped as an { error } div.
local READS = {
	findNearbyParks = function(args)
		local lat, lon = tonumber(args.lat), tonumber(args.lon)
		if not (lat and lon) then
			error('findNearbyParks: numeric lat and lon required')
		end
		local parks = p.findNearbyParks(lat, lon, { radiusKm = tonumber(args.radiusKm) })
		for _, park in ipairs(parks) do
			for _, v in ipairs(park.via) do
				v.name = cargoUtils.cleanName(v.name)
			end
		end
		return wrapJson({ parks = parks })
	end,

	getRidesForPark = function(args)
		if not args.park or args.park == '' then
			error('getRidesForPark: park required')
		end
		local rides = p.getRidesForPark(args.park, {
			resolveRelocation = args.resolveRelocation == '1' or args.resolveRelocation == 'true',
		})
		for _, ride in ipairs(rides) do
			cleanFields(ride, { 'name', 'formerName', 'nowAt' })
			tagStatusGroup(ride)
		end
		return wrapJson({ rides = rides })
	end,

	searchAttractions = function(args)
		-- The kinds arrive '#'-joined, matching how the wizard joins every other
		-- list it sends. `type` remains accepted as the single-kind shorthand.
		local types = {}
		for t in string.gmatch(emptyToNil(args.types) or '', '[^#]+') do
			types[#types + 1] = t:match('^%s*(.-)%s*$')
		end
		local results, truncated = p.searchAttractions(args.q or '', {
			types            = types,
			type             = emptyToNil(args.type),
			includePastNames = args.includePastNames ~= '0',
		})
		for _, r in ipairs(results) do
			-- parkPage is a page title, not display text — cleanName would strip
			-- markup that is legitimately part of a title. currentName/operator are
			-- display strings (former-name stint rows), so they clean like name/park,
			-- and so does location: a stint's ''unknown'' otherwise renders as
			-- <i>unknown</i> inside the JSON.
			cleanFields(r, { 'name', 'park', 'currentName', 'operator', 'location' })
			tagStatusGroup(r)
		end
		-- nil rather than false when the read was complete, so the common case adds
		-- nothing to the payload at all.
		return wrapJson({ results = results, truncated = truncated or nil })
	end,

	getInstallations = function(args)
		if not args.page or args.page == '' then
			error('getInstallations: page required')
		end
		local results = p.getInstallations(args.page)
		for _, r in ipairs(results) do
			-- parkPage is a page title, not display text; the rest are display
			-- strings, cleaned exactly as searchAttractions cleans its stint rows.
			cleanFields(r, { 'name', 'park', 'currentName', 'operator', 'location' })
			tagStatusGroup(r)
		end
		return wrapJson({ results = results })
	end,

	searchParks = function(args)
		local results = p.searchParks(args.q or '')
		for _, r in ipairs(results) do
			-- formerName is History's Name, a String column but written by hand, so
			-- it is cleaned like every other display string rather than trusted.
			cleanFields(r, { 'name', 'location', 'country', 'state', 'formerName' })
		end
		return wrapJson({ results = results })
	end,

	titleStem = function(args)
		return wrapJson({ stem = p.titleStem({
			name = emptyToNil(args.name),
			park = emptyToNil(args.park),
			year = emptyToNil(args.year),
		}) })
	end,

	countryList = function()
		-- Plain ASCII country names (no wikitext) — no cleaning needed.
		return wrapJson({ countries = p.countryList() })
	end,

	storedImages = function(args)
		-- '#'-joined like every list the wizard sends; '#' can't appear in a title.
		local titles = {}
		for t in string.gmatch(args.titles or '', '[^#]+') do
			t = mw.text.trim(t)
			if t ~= '' then titles[#titles + 1] = t end
		end
		return wrapJson({ stored = p.storedImages(titles) })
	end,
}
p._READS = READS

local function dispatch(args)
	local handler = READS[args.fn or '']
	if not handler then
		error('ImageSubjects.api: unknown fn "' .. tostring(args.fn) .. '"')
	end
	return handler(args)
end

--- Single gadget entry point. {{#invoke:ImageSubjects|api|fn=<name>|...}}
--- Mirrors AttractionBrowser's pcall-to-error-div contract.
function p.api(frame)
	local ok, result = pcall(dispatch, getArgs(frame))
	if not ok then
		return wrapJson({ error = tostring(result) })
	end
	return result
end

return p
