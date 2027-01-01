-- Module:Maps
-- Generic engine for #cargo_compound_query map calls. See Module:Maps/doc
-- for usage and the design rationale behind the choices below.

require('strict')

local cargoUtils = require('Module:CargoUtils')

local p = {}

local DEFAULT_LIMIT = 5000

-- Tables whose schema differs from the default.
local TABLE_SCHEMAS = {
	Roller_Coaster_Past_Locations = { coordColumn = 'PastCoord', hasStatus = false },
	Amusement_Parks = { coordColumn = 'Coordinates', hasStatus = true },
}
local DEFAULT_SCHEMA = { coordColumn = 'Coord', hasStatus = true }

local function schemaFor(tableName)
	return TABLE_SCHEMAS[tableName] or DEFAULT_SCHEMA
end

local function qualify(columns, tableName)
	local out = {}
	for _, col in ipairs(columns) do
		table.insert(out, tableName .. '.' .. col)
	end
	return out
end

-- match is a list of entries. Each entry is one of:
--   { columns = {...}, values = {...} } -- every column checked against
--     every value (the full cross product, OR'd together), using the usual
--     three-way check per column/value pair: column = "value", or an
--     unanchored [[value]] / [[value|...]] link anywhere in the field.
--   { columns = {...}, isNull = true } -- every column IS NULL (OR'd
--     together if more than one column).
-- A values entry may set list = true when its columns are Cargo list fields
-- (Water_Slides.Product, say). A list field is virtual: HOLDS and its three
-- siblings are the only operators it accepts, and '=' or LIKE against one kills
-- the whole query rather than returning nothing. The three alternatives carry
-- over one for one -- HOLDS is the member-level '=' -- so the question asked is
-- unchanged. isNull has no HOLDS spelling and is not supported for a list.
-- Either shape may set negate = true to wrap the whole entry in NOT (...)
-- (e.g. isNull + negate = "IS NOT NULL"; values + negate = "NOT IN").
-- Entries are AND'd together. qualifyTable, if given, qualifies every
-- column against that table (used for pastLocation and join segments).
local function buildMatchClause(matchEntries, qualifyTable)
	local entryClauses = {}
	for _, entry in ipairs(matchEntries) do
		local columns = qualifyTable and qualify(entry.columns, qualifyTable) or entry.columns
		local clause
		if entry.isNull then
			local parts = {}
			for _, column in ipairs(columns) do
				table.insert(parts, column .. ' IS NULL')
			end
			clause = '(' .. table.concat(parts, ' OR ') .. ')'
		else
			local eq   = entry.list and 'HOLDS' or '='
			local like = entry.list and 'HOLDS LIKE' or 'LIKE'
			local parts = {}
			for _, value in ipairs(entry.values) do
				local exact = cargoUtils.escapeSql(value)
				local likeValue = cargoUtils.escapeLikePattern(value)
				for _, column in ipairs(columns) do
					table.insert(parts, string.format(
						'%s %s "%s" OR %s %s "%%[[%s]]%%" OR %s %s "%%[[%s|%%"',
						column, eq, exact, column, like, likeValue, column, like, likeValue
					))
				end
			end
			clause = '(' .. table.concat(parts, ' OR ') .. ')'
		end
		if entry.negate then
			clause = 'NOT ' .. clause
		end
		table.insert(entryClauses, clause)
	end
	return table.concat(entryClauses, ' AND ')
end

local function buildStatusFilter(statusIn, prefix)
	prefix = prefix or ''
	local parts = {}
	for _, status in ipairs(statusIn) do
		table.insert(parts, string.format('%sStatus = "%s"', prefix, cargoUtils.escapeSql(status)))
	end
	return '(' .. table.concat(parts, ' OR ') .. ')'
end

local function buildFields(tableName, qualifyWithTableName)
	local schema = schemaFor(tableName)
	local fields = { '_pageName' }
	if schema.hasStatus then table.insert(fields, 'Status') end
	table.insert(fields, 'Opened')
	table.insert(fields, 'Closed')
	table.insert(fields, schema.coordColumn)
	if qualifyWithTableName then
		local qualified = {}
		for _, f in ipairs(fields) do
			table.insert(qualified, tableName .. '.' .. f)
		end
		return table.concat(qualified, ',')
	end
	return table.concat(fields, ',')
end

-- Opened/Closed/PastCoord come from Roller_Coaster_Past_Locations itself
-- (per-stint values, not the entity's current/overall ones); _pageName
-- comes from the joined table. Status is always the literal "Relocated"
local function buildPastLocationFields(baseTable)
	return table.concat({
		baseTable .. '._pageName',
		"CONCAT('Relocated')=Status",
		'Roller_Coaster_Past_Locations.Opened',
		'Roller_Coaster_Past_Locations.Closed',
		'Roller_Coaster_Past_Locations.PastCoord',
	}, ',')
end

-- A "join" layer evaluates match against a different table than the one
-- being queried (e.g. matching a company name against History.Name to find
-- Amusement_Parks rows), the mirror image of pastLocation (which evaluates
-- match against the base table but sources output fields from the joined
-- table). Because the direction is flipped, a join layer's own
-- layer.join.match entirely replaces spec.match for that layer -- while
-- every output field (Status/Opened/Closed/coordinate) is sourced
-- completely normally from the table being queried.
local function buildRegularSegment(match, layer, tableEntry)
	local tableName = tableEntry.name
	local schema = schemaFor(tableName)
	local icon = tableEntry.icon or layer.icon
	if not icon then
		error('Module:Maps: no icon specified for table "' .. tableName .. '" (set it on the table entry or the layer)')
	end

	local joined = layer.join ~= nil
	local coordPrefix = joined and (tableName .. '.') or ''

	local whereClauses = {
		string.format('%s%s__lat IS NOT NULL', coordPrefix, schema.coordColumn),
		string.format('%s%s__lon IS NOT NULL', coordPrefix, schema.coordColumn),
	}

	local fromTables = tableName
	local joinSuffix = ''

	if joined then
		table.insert(whereClauses, buildMatchClause(layer.join.match, layer.join.table))
		fromTables = tableName .. ',' .. layer.join.table
		joinSuffix = string.format(';join on=%s._pageID=%s._pageID', tableName, layer.join.table)
	else
		table.insert(whereClauses, buildMatchClause(match))
	end

	if layer.statusIn and #layer.statusIn > 0 then
		table.insert(whereClauses, buildStatusFilter(layer.statusIn, coordPrefix))
	end
	table.insert(whereClauses, coordPrefix .. '_pageNamespace = 0')

	return string.format(
		'tables=%s;where=%s;fields=%s;icon=%s;limit=%d%s',
		fromTables,
		table.concat(whereClauses, ' AND '),
		buildFields(tableName, joined),
		icon,
		DEFAULT_LIMIT,
		joinSuffix
	)
end

local function buildPastLocationSegment(match, layer, tableEntry)
	local baseTable = tableEntry.name
	local icon = tableEntry.icon or layer.icon
	if not icon then
		error('Module:Maps: no icon specified for table "' .. baseTable .. '" (set it on the table entry or the layer)')
	end

	local whereClauses = {
		'PastCoord__lat IS NOT NULL',
		'PastCoord__lon IS NOT NULL',
		buildMatchClause(match, baseTable),
		'Roller_Coaster_Past_Locations._pageNamespace = 0',
	}

	return string.format(
		'tables=Roller_Coaster_Past_Locations,%s;where=%s;fields=%s;icon=%s;limit=%d;join on=%s._pageID=Roller_Coaster_Past_Locations._pageID',
		baseTable,
		table.concat(whereClauses, ' AND '),
		buildPastLocationFields(baseTable),
		icon,
		DEFAULT_LIMIT,
		baseTable
	)
end

local function validateMatchEntries(entries, context)
	for _, entry in ipairs(entries) do
		if not entry.columns or #entry.columns == 0 then
			error('Module:Maps.buildSegments: every ' .. context .. ' entry needs non-empty columns')
		end
		if not entry.isNull and (not entry.values or #entry.values == 0) then
			error('Module:Maps.buildSegments: every ' .. context .. ' entry needs values or isNull')
		end
		if entry.isNull and entry.list then
			error('Module:Maps.buildSegments: ' .. context .. ' cannot combine isNull with list -- a list field has no IS NULL spelling')
		end
	end
end

-- Pure function: spec -> array of segment strings. No mw.*/frame
-- dependency, so this is unit-testable without mocking anything.
function p.buildSegments(spec)
	if type(spec) ~= 'table' then
		error('Module:Maps.buildSegments: spec must be a table')
	end
	if not spec.match or #spec.match == 0 then
		error('Module:Maps.buildSegments: spec.match is required and must be a non-empty array')
	end
	validateMatchEntries(spec.match, 'spec.match')
	if not spec.layers or #spec.layers == 0 then
		error('Module:Maps.buildSegments: spec.layers is required and must be non-empty')
	end

	local segments = {}
	for _, layer in ipairs(spec.layers) do
		if layer.pastLocation and layer.join then
			error('Module:Maps.buildSegments: a layer cannot set both pastLocation and join')
		end
		if layer.join then
			if not layer.join.table then
				error('Module:Maps.buildSegments: layer.join needs a table')
			end
			if not layer.join.match or #layer.join.match == 0 then
				error('Module:Maps.buildSegments: layer.join needs a non-empty match')
			end
			validateMatchEntries(layer.join.match, 'layer.join.match')
		end
		if not layer.tables or #layer.tables == 0 then
			error('Module:Maps.buildSegments: every layer needs at least one entry in tables')
		end
		for _, tableEntry in ipairs(layer.tables) do
			if not tableEntry.name then
				error('Module:Maps.buildSegments: every table entry needs a name')
			end
			local segment
			if layer.pastLocation then
				segment = buildPastLocationSegment(spec.match, layer, tableEntry)
			else
				segment = buildRegularSegment(spec.match, layer, tableEntry)
			end
			table.insert(segments, segment)
		end
	end
	return segments
end

-- Renders a pre-built list of segment strings as a single compound-query map.
-- Callers that need segments from more than one spec (e.g. because different
-- tables require different match columns) can call buildSegments() multiple
-- times, concatenate the results, and pass them here.
function p.renderSegments(frame, segments)
	local args = {}
	for i, segment in ipairs(segments) do
		args[i] = segment
	end
	args.format = 'leaflet'
	args.cluster = 'no'
	args.width = '100%'
	args.height = '250'
	args.default = ''

	local result = frame:callParserFunction('#cargo_compound_query', args)
	if result:find('<div class="error">', 1, true) then
		mw.log('Module:Maps: #cargo_compound_query error on ' .. mw.title.getCurrentTitle().prefixedText)
		mw.log(result)
		return ''
	end
	return result
end

function p.render(frame, spec)
	return p.renderSegments(frame, p.buildSegments(spec))
end

-- ===========================================================================
-- Point data -- the gadget path
-- ===========================================================================
--
-- renderData() answers the same question as render() and delivers it very
-- differently. render() hands the spec to #cargo_compound_query, which builds
-- the whole Leaflet map server-side: one pin image per layer, Esri's light
-- basemap whatever the reader's theme, and nothing the reader can change.
-- renderData() runs the same queries itself and emits the rows as JSON for
-- the infobox map in Gadget:AtlasMap, which draws them in the reader's theme
-- and lets them filter by type and by status.
--
-- The payload is emitted AT PARSE TIME, inside the article. Gadgets normally
-- reach Lua through action=parse; there is no reason to here, because the
-- module is already running on the page that needs the data. So the infobox
-- map costs zero network round-trips and rides the parser cache with the rest
-- of the infobox.
--
-- One row is:
--   p     page title -- the link target, and the tooltip's headline
--   k     context: the park an attraction sits in, the country a park sits in
--   t     kind: coaster | ride | slide | park
--   s     status, lowercased
--   h     1 when the row is historic FOR THIS SCOPE and its own status does
--         not say so -- a coaster's past location, or a park the company used
--         to run but still stands. A row that is merely defunct needs no flag;
--         the gadget reads that off s.
--   a     1 when the point is not the thing's own: an attraction drawn at its
--         park (queryParkFallback), or a park drawn at the middle of the
--         attractions inside it (queryAttractionFallback). Absent on a point
--         that carries its own coordinate.
--   y, x  latitude, longitude

local cargo = mw.ext.cargo

local POINT_TABLES = {
	Roller_Coasters = { kind = 'coaster', coord = 'Coord',       context = 'Park'    },
	Rides           = { kind = 'ride',    coord = 'Coord',       context = 'Park'    },
	Water_Slides    = { kind = 'slide',   coord = 'Coord',       context = 'Park'    },
	Amusement_Parks = { kind = 'park',    coord = 'Coordinates', context = 'Country' },
}

-- Roller_Coaster_Past_Locations is deliberately NOT here, because it cannot be
-- queried on its own: the table is named for coasters but every attraction type
-- writes to it (Typhoon (Canada's Wonderland) and Man o' War are water slides
-- with past locations), and a row carries nothing that says which. The kind has
-- to come from the table it is joined to, so a past-location layer always joins
-- -- see queryPastLocations.

local PAST_TABLE = 'Roller_Coaster_Past_Locations'

-- The tables whose rows stand INSIDE an Amusement_Parks row, naming it in their
-- Park column. The mirror of POINT_TABLES[t].context = 'Park', and what
-- queryAttractionFallback reads to place a park that records no coordinate.
local ATTRACTION_TABLES = { 'Roller_Coasters', 'Rides', 'Water_Slides' }

-- Cargo silently caps a single query at $wgCargoMaxQueryLimit: ask for more
-- rows than the cap and you get the cap, with nothing to say so. Page instead.
-- Four pages is 10,000 points, which is an order of magnitude past the largest
-- scope here (Vekoma, ~1,400).
local PAGE_SIZE = 2500
local MAX_PAGES = 4

--- Run a query in pages, accumulating every row.
---
--- orderBy must be a TOTAL order: OFFSET without one lets the database return
--- rows in a different order per page, duplicating some and dropping others.
---
--- @param tables string
--- @param fields string
--- @param opts table   where / join
--- @param orderBy string
--- @return table[]
local function queryPaged(tables, fields, opts, orderBy)
	local out, offset = {}, 0
	for _ = 1, MAX_PAGES do
		local page = cargo.query(tables, fields, {
			where   = opts.where,
			join    = opts.join,
			orderBy = orderBy,
			limit   = PAGE_SIZE,
			offset  = offset,
		})
		for _, row in ipairs(page) do
			table.insert(out, row)
		end
		if #page < PAGE_SIZE then break end
		offset = offset + PAGE_SIZE
	end
	return out
end

local function toNumber(value)
	return tonumber(value) or nil
end

--- Six decimals is a tenth of a metre. The stored values rarely carry more,
--- but Cargo hands lat/lon back as strings and a few have a float tail.
local function round6(value)
	if not value then return nil end
	return math.floor(value * 1e6 + 0.5) / 1e6
end

--- Cargo hands a Coordinates field back as "lat, lon" in decimal degrees --
--- "51.49337423316177, 6.876259137831159". A row with no coordinate comes back
--- as an empty string and matches nothing, which is how those rows get dropped.
local function parseCoord(value)
	if type(value) ~= 'string' then return nil end
	local lat, lon = value:match('^%s*(%-?%d+%.?%d*)%s*,%s*(%-?%d+%.?%d*)%s*$')
	if not lat then return nil end
	return round6(tonumber(lat)), round6(tonumber(lon))
end

--- The middle value, or the mean of the two middle ones for an even count.
---
--- A median rather than a mean because the inputs are hand-entered: one
--- mistyped sign puts a ride in the wrong hemisphere, which a mean carries
--- straight into the result and a median ignores.
local function median(values)
	local n = #values
	if n == 0 then return nil end
	table.sort(values)
	local mid = math.floor(n / 2)
	if n % 2 == 1 then return values[mid + 1] end
	return (values[mid] + values[mid + 1]) / 2
end

local function lower(value)
	if not value or value == '' then return nil end
	return mw.language.getContentLanguage():lc(value)
end

--- Collect one layer's rows into `out`.
---
--- seen is keyed on page + position, because a scope can reach the same thing
--- twice: Module:Infobox/manufacturer matches Manufacturer, Builder and
--- Designer, and a company that is two of the three would otherwise get two
--- pins in the same spot.
---
--- NOT on historic as well, which is what let a park company draw one park
--- twice. Sega ran Okayama Joypolis under four successive names, so its History
--- carries Sega at Position 1 AND at 2, 3 and 4; the park matched the current
--- layer and the former layer, and the two pins stacked at one point while the
--- facet counted both (42 pins for 33 parks). One page at one point is one
--- thing, whatever else in the scope also reaches it.
---
--- Which of the two survives is therefore layer ORDER, and every spec puts its
--- current layer first: a park the company runs now is current, even where it
--- also ran it under an older name.
local function collect(out, seen, rows, kind, historic, statusOverride, approx)
	for _, row in ipairs(rows) do
		local lat, lon = parseCoord(row.c)
		local page = row.p
		if lat and lon and page and page ~= '' then
			local key = page .. '\0' .. lat .. '\0' .. lon
			if not seen[key] then
				seen[key] = true
				-- n is the stint's own name on a past-location layer and the
				-- article's Name everywhere else; bn is the base table's Name,
				-- present only on a past-location layer as the fallback. Cargo
				-- collapses NULL to '' on output, so the test is emptiness, not
				-- nil -- `row.n or row.bn` would take the empty string.
				local raw = row.n
				if raw == nil or raw == '' then raw = row.bn end
				-- `or ''` because cleanName returns nil, not '', and a nil here
				-- would fall through the comparisons below.
				local name = cargoUtils.cleanName(raw or '') or ''
				table.insert(out, {
					p = page,
					n = (name ~= '' and name ~= page) and name or nil,
					-- cleanName, not stripLink: a Park value holding two links
					-- (Hogwarts Express sits in two) survives stripLink as raw
					-- markup, and raw markup inside the JSON is re-parsed into
					-- an <a href="..."> whose quotes break it outright.
					k = cargoUtils.cleanName(row.k or ''),
					t = kind,
					s = statusOverride or lower(row.s),
					h = historic and 1 or nil,
					a = approx and 1 or nil,
					y = lat,
					x = lon,
				})
			end
		end
	end
end

local function pointFields(tableName, prefix)
	local schema = POINT_TABLES[tableName]
	prefix = prefix or ''
	local fields = {
		prefix .. '_pageName=p',
		-- The title carries a disambiguator the reader does not need on a map:
		-- "Cheetah Chase (Holiday World & Splashin' Safari)" when the park is
		-- already the line underneath. Name is what the article calls itself.
		-- Checked against the schema before adding it -- all four point tables
		-- declare Name as a String, and an unknown field kills the whole query
		-- silently.
		prefix .. 'Name=n',
		prefix .. schema.context .. '=k',
		-- The WHOLE coordinate field, never Coord__lat / Coord__lon.
		--
		-- Cargo resolves a QUALIFIED helper column (Amusement_Parks.Coord__lat)
		-- in WHERE and in ORDER BY, but NOT in a field list: there it throws
		-- 'No field named "Coord__lat" found for the database table'. Asking for
		-- the field itself makes Cargo expand it to __full/__lat/__lon on its
		-- own, and the value arrives as "lat, lon" for parseCoord.
		--
		-- Unqualified Coord__lat=y does work in a single-table field list, but
		-- one shape for both is what keeps the joined layers from regressing
		-- again -- this is what broke every joined map on the first deploy.
		prefix .. schema.coord .. '=c',
	}
	-- Naming a column the table does not have kills the WHOLE query silently,
	-- so a table without Status must not be asked for one.
	if schema.hasStatus ~= false then
		table.insert(fields, prefix .. 'Status=s')
	end
	return table.concat(fields, ',')
end

--- A regular or joined layer: rows come from the table being queried.
local function queryRegular(match, layer, tableName)
	local schema = POINT_TABLES[tableName]
	if not schema then
		error('Module:Maps.queryPoints: no point schema for table "' .. tableName .. '"')
	end

	local joined = layer.join ~= nil
	local prefix = joined and (tableName .. '.') or ''

	local where = {
		prefix .. schema.coord .. '__lat IS NOT NULL',
		prefix .. schema.coord .. '__lon IS NOT NULL',
		prefix .. '_pageNamespace = 0',
	}
	if joined then
		table.insert(where, buildMatchClause(layer.join.match, layer.join.table))
	else
		table.insert(where, buildMatchClause(match))
	end
	if layer.statusIn and #layer.statusIn > 0 and schema.hasStatus ~= false then
		table.insert(where, buildStatusFilter(layer.statusIn, prefix))
	end

	return queryPaged(
		joined and (tableName .. ',' .. layer.join.table) or tableName,
		pointFields(tableName, joined and prefix or nil),
		{
			where = table.concat(where, ' AND '),
			join  = joined and string.format('%s._pageID=%s._pageID', tableName, layer.join.table) or nil,
		},
		prefix .. '_pageName,' .. prefix .. schema.coord .. '__lat,' .. prefix .. schema.coord .. '__lon'
	)
end

--- A past-location layer: the coordinate and the park always come from the
--- stint, and the kind from the base table.
---
--- matchStint picks which table the match is evaluated against, and the two
--- callers want opposite things. A manufacturer asks "things I built, wherever
--- they used to stand", so the match is the BASE table's Manufacturer. A park
--- asks "what used to stand HERE", so the match is the STINT's own Park -- the
--- base row's Park is where the attraction is now, which is somewhere else by
--- definition.
local function queryPastLocations(match, baseTable, matchStint)
	local where = {
		'PastCoord__lat IS NOT NULL',
		'PastCoord__lon IS NOT NULL',
		PAST_TABLE .. '._pageNamespace = 0',
		buildMatchClause(match, matchStint and PAST_TABLE or baseTable),
	}
	return queryPaged(
		PAST_TABLE .. ',' .. baseTable,
		table.concat({
			baseTable .. '._pageName=p',
			-- The stint carries its own name, and it is the one that belongs on
			-- a past-location pin: an attraction that was renamed when it moved
			-- was not called its current name while it stood here. The base
			-- table's Name is the fallback for a stint that never recorded one.
			PAST_TABLE .. '.Name=n',
			baseTable .. '.Name=bn',
			PAST_TABLE .. '.Park=k',
			PAST_TABLE .. '.PastCoord=c',
		}, ','),
		{
			where = table.concat(where, ' AND '),
			join  = string.format('%s._pageID=%s._pageID', baseTable, PAST_TABLE),
		},
		baseTable .. '._pageName,' .. PAST_TABLE .. '.PastCoord__lat,' .. PAST_TABLE .. '.PastCoord__lon'
	)
end

--- An IN-list is one query however long it gets, but a scope like a
--- manufacturer can reach several hundred distinct parks, so it is chunked
--- rather than concatenated into one enormous WHERE.
local PARK_LOOKUP_CHUNK = 250

--- Park page title -> its "lat, lon", for the titles that have one.
---
--- Joined through _pageData rather than read from Amusement_Parks alone,
--- because a Park value links wherever the editor linked: often to a redirect
--- ("[[Schwarzwald Park]]" for Tatzmania Loeffingen), which has no
--- Amusement_Parks row of its own. _pageNameOrRedirect is the redirect target
--- for a redirect and the page itself otherwise, so one join covers both and
--- the per-title resolvePageTitle round trips are not needed.
---
--- Coordinates__lat IS NOT NULL is what keeps a park with no coordinate out:
--- roughly three in five have none, and those attractions stay off the map
--- exactly as they are now.
local function parkCoordinates(titles)
	local out = {}
	for start = 1, #titles, PARK_LOOKUP_CHUNK do
		local chunk = {}
		for i = start, math.min(start + PARK_LOOKUP_CHUNK - 1, #titles) do
			table.insert(chunk, titles[i])
		end
		local rows = cargo.query(
			'_pageData,Amusement_Parks',
			'_pageData._pageTitle=t,Amusement_Parks.Coordinates=c',
			{
				where = '_pageData._pageTitle IN (' .. cargoUtils.quoteList(chunk) .. ')'
					.. ' AND _pageData._pageNamespace = 0'
					.. ' AND Amusement_Parks.Coordinates__lat IS NOT NULL',
				join  = '_pageData._pageNameOrRedirect=Amusement_Parks._pageName',
				limit = PAGE_SIZE,
			}
		)
		for _, row in ipairs(rows) do
			if row.t and row.t ~= '' and row.c and row.c ~= '' then
				out[row.t] = row.c
			end
		end
	end
	return out
end

--- The Park link targets in one Park value, normalised to page titles.
---
--- extractLinkTargets returns the raw string when there is no link at all --
--- a travelling ride's showman, say. That is left in: it will simply match no
--- park page, which is the same outcome as skipping it, and a park recorded
--- without a link still gets its pin when the string happens to be the title.
local function parkTitles(value)
	local out = {}
	for _, target in ipairs(cargoUtils.extractLinkTargets(value or '')) do
		local title = target:gsub('#.*$', ''):gsub('_', ' '):match('^%s*(.-)%s*$')
		if title ~= '' then table.insert(out, title) end
	end
	return out
end

--- Attractions with no coordinate of their own, drawn at their park.
---
--- An indoor coaster is the case this exists for. It has no point anyone can
--- survey -- it is inside a building, and the field is left empty rather than
--- guessed -- so every map of a scope containing one silently lost it: the
--- coordinate WHERE clause that keeps empty rows out of the other queries
--- cannot tell "nobody has measured this" from "this is not a place".
---
--- Two extra queries per layer, both skipped when nothing is missing a
--- coordinate: one for the coordinate-less rows, one for their parks.
local function queryParkFallback(match, layer, tableName)
	local schema = POINT_TABLES[tableName]
	-- Only an attraction has a park to fall back to. A park's own context is
	-- its country, and a country is not a point.
	if schema.context ~= 'Park' then return {} end

	local where = {
		schema.coord .. '__lat IS NULL',
		'COALESCE(Park,"") != ""',
		'_pageNamespace = 0',
		buildMatchClause(match),
	}
	if layer.statusIn and #layer.statusIn > 0 and schema.hasStatus ~= false then
		table.insert(where, buildStatusFilter(layer.statusIn))
	end

	local rows = queryPaged(
		tableName,
		'_pageName=p,Name=n,Park=k,Status=s',
		{ where = table.concat(where, ' AND ') },
		-- _ID, not the coordinate the other queries page on: there is no
		-- coordinate here, and OFFSET without a total order duplicates and
		-- drops rows between pages.
		'_pageName,_ID'
	)
	if #rows == 0 then return {} end

	local titles, seenTitle, perRow = {}, {}, {}
	for i, row in ipairs(rows) do
		perRow[i] = parkTitles(row.k)
		for _, title in ipairs(perRow[i]) do
			if not seenTitle[title] then
				seenTitle[title] = true
				table.insert(titles, title)
			end
		end
	end

	local coords = parkCoordinates(titles)
	local placed = {}
	for i, row in ipairs(rows) do
		-- First park with a coordinate wins. A Park value naming two (the
		-- Hogwarts Express case) is one attraction, and one attraction is one
		-- pin -- the second park is not a second thing to place.
		for _, title in ipairs(perRow[i]) do
			if coords[title] then
				table.insert(placed, {
					p = row.p, n = row.n, k = row.k, s = row.s, c = coords[title],
				})
				break
			end
		end
	end
	return placed
end

--- Park page name -> a coordinate derived from the attractions inside it.
---
--- An attraction names its park by whatever title the editor linked, which is
--- often a redirect ("[[Schwarzwald Park]]" for Tatzmania Loeffingen), so the
--- park's own name is not enough to find its rides. One _pageData read collects
--- every title that reaches each park -- the batched form of
--- CargoUtils.findAllTitlesForPage, because asking per park would be one round
--- trip each -- and the attraction tables are matched against all of them.
---
--- @param names string[]  park page names
--- @return table<string, string>  park page name -> "lat, lon"
local function attractionCoordinates(names)
	local titles, parkOf = {}, {}
	for start = 1, #names, PARK_LOOKUP_CHUNK do
		local chunk = {}
		for i = start, math.min(start + PARK_LOOKUP_CHUNK - 1, #names) do
			table.insert(chunk, names[i])
		end
		local rows = cargo.query('_pageData', '_pageTitle=t,_pageNameOrRedirect=r', {
			where = '_pageNameOrRedirect IN (' .. cargoUtils.quoteList(chunk) .. ')'
				.. ' AND _pageNamespace = 0',
			limit = PAGE_SIZE,
		})
		for _, row in ipairs(rows) do
			if row.t and row.t ~= '' and row.r and row.r ~= '' and parkOf[row.t] == nil then
				parkOf[row.t] = row.r
				table.insert(titles, row.t)
			end
		end
	end

	local clause = cargoUtils.buildWikilinkMatchClause('Park', titles)
	if clause == nil then return {} end

	local lats, lons = {}, {}
	for _, attraction in ipairs(ATTRACTION_TABLES) do
		local rows = queryPaged(attraction, '_pageName=p,Park=k,Coord=c', {
			where = clause .. ' AND Coord__lat IS NOT NULL AND _pageNamespace = 0',
		}, '_pageName')
		for _, row in ipairs(rows) do
			local lat, lon = parseCoord(row.c)
			if lat and lon then
				-- A Park value naming two parks (the Hogwarts Express case)
				-- counts towards both: the ride does stand in both.
				for _, title in ipairs(parkTitles(row.k)) do
					local park = parkOf[title]
					if park then
						lats[park] = lats[park] or {}
						lons[park] = lons[park] or {}
						table.insert(lats[park], lat)
						table.insert(lons[park], lon)
					end
				end
			end
		end
	end

	local out = {}
	for park, values in pairs(lats) do
		-- Per axis, which is not the geometric median -- a distinction without a
		-- difference across one park.
		out[park] = string.format('%.6f, %.6f', median(values), median(lons[park]))
	end
	return out
end

--- Parks with no coordinate of their own, drawn at the middle of the
--- attractions inside them.
---
--- The mirror of queryParkFallback, and it exists for the same reason read the
--- other way round: roughly three in five park articles record no coordinate,
--- so an operator's map came back empty while every park it runs had mapped
--- rides standing in it. The row is still the PARK's -- same pin, same status,
--- same link -- and only the point comes from somewhere else, flagged a = 1.
---
--- The flag is the record of where the point came from, not something the
--- tooltip says: a derived park point lands on the park either way, so the
--- reader has nothing to do with knowing it was averaged. Only the attraction
--- direction is worth spelling out, where "park location" says the ride is
--- somewhere in that park rather than on that spot.
---
--- Unlike queryParkFallback this runs on a joined layer too: the park company
--- map reaches its parks through History, and those are exactly the layers that
--- need it.
---
--- Four extra queries per layer, all skipped when every park in scope already
--- has a coordinate: one for the coordinate-less parks, one for the titles that
--- reach them, and one per attraction table.
local function queryAttractionFallback(match, layer, tableName)
	local schema = POINT_TABLES[tableName]
	-- Only a park has attractions inside it. An attraction's own fallback is the
	-- park it stands in -- queryParkFallback, the mirror of this.
	if schema.kind ~= 'park' then return {} end

	local joined = layer.join ~= nil
	local prefix = joined and (tableName .. '.') or ''

	local where = {
		prefix .. schema.coord .. '__lat IS NULL',
		prefix .. '_pageNamespace = 0',
	}
	if joined then
		table.insert(where, buildMatchClause(layer.join.match, layer.join.table))
	else
		table.insert(where, buildMatchClause(match))
	end
	if layer.statusIn and #layer.statusIn > 0 and schema.hasStatus ~= false then
		table.insert(where, buildStatusFilter(layer.statusIn, prefix))
	end

	local rows = queryPaged(
		joined and (tableName .. ',' .. layer.join.table) or tableName,
		table.concat({
			prefix .. '_pageName=p',
			prefix .. 'Name=n',
			prefix .. schema.context .. '=k',
			prefix .. 'Status=s',
		}, ','),
		{
			where = table.concat(where, ' AND '),
			join  = joined and string.format('%s._pageID=%s._pageID', tableName, layer.join.table) or nil,
		},
		-- _ID, not the coordinate the other queries page on: there is no
		-- coordinate here, and OFFSET without a total order duplicates and drops
		-- rows between pages.
		prefix .. '_pageName,' .. prefix .. '_ID'
	)
	if #rows == 0 then return {} end

	local names, seenName = {}, {}
	for _, row in ipairs(rows) do
		if row.p and row.p ~= '' and not seenName[row.p] then
			seenName[row.p] = true
			table.insert(names, row.p)
		end
	end

	local coords = attractionCoordinates(names)
	local placed, done = {}, {}
	for _, row in ipairs(rows) do
		-- A join can hand the same park back twice -- a company recorded as both
		-- owner and operator has two History rows -- and one park is one pin.
		if coords[row.p] and not done[row.p] then
			done[row.p] = true
			table.insert(placed, {
				p = row.p, n = row.n, k = row.k, s = row.s, c = coords[row.p],
			})
		end
	end
	return placed
end

--- spec -> array of point rows.
---
--- Takes the same spec shape as buildSegments(), minus the icons: a layer no
--- longer picks a pin, because the reader picks what they see. A layer may set
--- historic = true to mark everything it returns as historic for this scope
--- (park company's "used to run this park" layers), and pastLocation = true
--- keeps its existing meaning.
---
--- spec.parkFallback = true adds queryParkFallback's points to every plain
--- attraction layer: an attraction with no coordinate of its own is drawn at
--- its park. Opt-in, because it costs two queries per layer and because a
--- scope where a pin's exact position is the point does not want it.
---
--- spec.attractionFallback = true is the mirror, on every park layer joined or
--- not: a park with no coordinate of its own is drawn at the middle of the
--- attractions inside it. Opt-in on the same terms -- four queries per layer,
--- and a scope reading a park pin as a surveyed point does not want it.
---
--- spec.lifecycle names what the map's own lifecycle toggle asks, because the
--- scopes do not all ask the same question:
---
---   'operating' (default)  Operating / Everything. One word, one meaning:
---                          the status literally reads "operating", as it does
---                          on Coasterpedia:Map.
---   'current'              Current / Everything. Everything the scope has not
---                          finished with -- anything but defunct. A park
---                          under construction or standing but not operating is
---                          still one the company runs.
---
--- It changes no query. The whole scope is fetched either way and the toggle
--- filters in the browser, so this is only what the gadget is told the toggle
--- means.
---
--- @param spec table
--- @return table[]
function p.queryPoints(spec)
	if type(spec) ~= 'table' then
		error('Module:Maps.queryPoints: spec must be a table')
	end
	if not spec.match or #spec.match == 0 then
		error('Module:Maps.queryPoints: spec.match is required and must be a non-empty array')
	end
	validateMatchEntries(spec.match, 'spec.match')
	if not spec.layers or #spec.layers == 0 then
		error('Module:Maps.queryPoints: spec.layers is required and must be non-empty')
	end
	if spec.lifecycle ~= nil
			and spec.lifecycle ~= 'operating' and spec.lifecycle ~= 'current' then
		error('Module:Maps.queryPoints: spec.lifecycle must be "operating" or "current"')
	end

	local out, seen = {}, {}
	for _, layer in ipairs(spec.layers) do
		if layer.pastLocation and layer.join then
			error('Module:Maps.queryPoints: a layer cannot set both pastLocation and join')
		end
		if layer.join then
			validateMatchEntries(layer.join.match or {}, 'layer.join.match')
		end
		for _, tableEntry in ipairs(layer.tables or {}) do
			local name = tableEntry.name or tableEntry
			local schema = POINT_TABLES[name]
			if not schema then
				error('Module:Maps.queryPoints: no point schema for table "' .. name .. '"')
			end
			if layer.pastLocation then
				-- The kind is the BASE table's, never a constant: this table is
				-- named for coasters and holds every type. A stint is historic by
				-- definition, and carries no Status of its own.
				collect(out, seen,
					queryPastLocations(spec.match, name, layer.matchStint),
					schema.kind, true, 'relocated')
			else
				collect(out, seen, queryRegular(spec.match, layer, name),
					schema.kind, layer.historic or false, nil)
				-- Not on a joined layer: there the match is evaluated against
				-- the other table, and the rows come back from a table whose
				-- context is a country, not a park.
				if spec.parkFallback and not layer.join then
					collect(out, seen, queryParkFallback(spec.match, layer, name),
						schema.kind, layer.historic or false, nil, true)
				end
				-- Joined layers included, unlike parkFallback above: a park
				-- company reaches its parks through History, and the join is
				-- evaluated against History either way.
				if spec.attractionFallback then
					collect(out, seen, queryAttractionFallback(spec.match, layer, name),
						schema.kind, layer.historic or false, nil, true)
				end
			end
		end
	end
	return out
end

--- Emit the payload where the parser cannot reinterpret it.
---
--- The div is returned as wikitext, so every wikitext-significant character in
--- a value is live: a page title holding '' becomes italics, and a surviving
--- [[link]] becomes an <a href="..."> whose quotes break the JSON outright.
--- nowiki escapes them to HTML entities, which the browser decodes back to the
--- exact original when the gadget reads .textContent. Do not switch the gadget
--- to innerHTML or to a regex over the markup.
---
--- The quotes are then put back: " carries no wikitext meaning, and at two per
--- key and value nowiki's &#34; was four fifths of the escaping. It cost the
--- USA country page 380 KB of an include budget it had already overrun. The
--- gsub can only ever hit an entity nowiki wrote, because a literal &#34; in
--- the data arrives as &#38;#34;.
local function escapePayload(json)
	return ( mw.text.nowiki(json):gsub('&#34;', '"') )
end

local function wrapPayload(points, lifecycle)
	local data = { rows = points }
	-- Written only when it is not the default. The payload rides in the HTML of
	-- every article that has a map, and the USA country page has already
	-- overrun an include budget on it once.
	if lifecycle ~= nil and lifecycle ~= 'operating' then
		data.lifecycle = lifecycle
	end
	-- navigation-not-searchable keeps CirrusSearch from indexing the rows as the
	-- page's text: a country page's payload names every park in it, which made
	-- the country outrank the park and quote raw JSON as its snippet.
	return table.concat({
		'<div class="cpInfoboxMap cp-imap">',
		'<div class="cp-map-data navigation-not-searchable" style="display:none">',
		escapePayload(mw.text.jsonEncode(data)),
		'</div></div>',
	})
end

--- Render a caller-supplied list of points.
---
--- For the callers whose points are not a Cargo scope at all. Module:Infobox/ride
--- is the one: a travelling ride's locations are its OWN Coord..Coord6 columns,
--- which the module already holds as parameters, so there is nothing to query --
--- it builds the rows itself and hands them straight here.
---
--- Rows must be the shape documented at the top of this section. Nothing is
--- validated: a caller passing junk gets a map that draws nothing, which is the
--- same outcome as a caller passing no points.
---
--- @param points table[]
--- @return string
function p.renderPoints(points)
	if type(points) ~= 'table' or #points == 0 then return '' end
	return wrapPayload(points)
end

--- Render the infobox map for a spec, or '' when the scope has no points.
---
--- '' matters: renderMap() skips an empty content string, so a park with
--- nothing mapped gets no map panel rather than an empty grey box.
---
--- @param frame table   unused, kept for symmetry with render()
--- @param spec table
--- @return string
function p.renderData(frame, spec)
	local ok, points = pcall(p.queryPoints, spec)
	if not ok then
		mw.log('Module:Maps.renderData: ' .. tostring(points) .. ' on '
			.. mw.title.getCurrentTitle().prefixedText)
		return ''
	end
	if #points == 0 then return '' end
	return wrapPayload(points, spec.lifecycle)
end

return p
