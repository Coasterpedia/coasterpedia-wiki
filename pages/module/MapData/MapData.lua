require("strict")
local p = {}

local cargo = mw.ext.cargo
local getArgs = require('Module:Arguments').getArgs
local cargoUtils = require('Module:CargoUtils')
local checkType = require('libraryUtil').checkType

-- ---------------------------------------------------------------------------
-- The map's three zoom tiers, as three queries.
--
-- Coasterpedia:Map plots ~7,600 operating attractions. Handing all of them to
-- Leaflet at world zoom costs 3.4 MB of HTML and answers a question nobody
-- asks ("how many pins are under this blob"). So the map asks for a different
-- shape of data at each zoom:
--
--   countries()  z<=3   ~107 rows   one bubble per country
--   parks()      z 4-9  ~1,600 rows one marker per park
--   bbox()       z>=10  on demand   the individual attractions in view
--
-- Measured on the live wiki, every one of these queries -- grouped or not,
-- scanning the whole table -- costs 30-40 ms. Cargo's *renderer* is what costs
-- 200-1,400 ms, and jsonEncode skips it. So none of this is precomputed: each
-- call runs live and the parser cache holds the result.
-- ---------------------------------------------------------------------------

-- Every attraction table shares the Coord/Park/Country/Status column names, so
-- one query shape serves all three. `kind` is the key the gadget counts by.
local TABLES = {
	{ name = 'Roller_Coasters', kind = 'coaster' },
	{ name = 'Rides',           kind = 'ride'    },
	{ name = 'Water_Slides',    kind = 'slide'   },
}

local KINDS = { 'coaster', 'ride', 'slide' }

-- Cargo silently caps a single query at $wgCargoMaxQueryLimit -- asking for
-- more rows than the cap returns the cap, and nothing says so. Page instead.
-- See Module:AttractionBrowser, which learned this the hard way.
local PAGE_SIZE = 2500
local MAX_PAGES = 20

--- Run a query in pages, accumulating every row.
---
--- `orderBy` must be a TOTAL order: OFFSET without one lets the database return
--- rows in a different order per page, duplicating some and dropping others.
--- The grouped columns always suffice.
---
--- @param tables string
--- @param fields string
--- @param args table    `where` / `groupBy`; limit+offset are ours
--- @param orderBy string
--- @return table[]
local function queryPaged(tables, fields, args, orderBy)
	local out, offset = {}, 0
	for _ = 1, MAX_PAGES do
		local page = cargo.query(tables, fields, {
			where   = args.where,
			groupBy = args.groupBy,
			orderBy = orderBy,
			limit   = PAGE_SIZE,
			offset  = offset,
		})
		for _, row in ipairs(page) do
			table.insert(out, row)
		end
		if #page < PAGE_SIZE then
			break
		end
		offset = offset + PAGE_SIZE
	end
	return out
end

--- Emit the payload where the parser cannot reinterpret it.
---
--- The JSON is returned as wikitext, so any wikitext-significant character
--- inside a value is live: a page title holding '' becomes italics, and an
--- unstripped [[link]] becomes an <a href="..."> whose quotes break the JSON
--- outright. cleanName handles the values we control, but _pageName and a
--- park's link target are page titles that must survive verbatim and cannot be
--- cleaned. nowiki escapes them to HTML entities, which the browser decodes
--- back to the exact original when the gadget reads .textContent.
---
--- The quotes are then put back: " carries no wikitext meaning, and at two per
--- key and value nowiki's &#34; was four fifths of the escaping. The gsub can
--- only ever hit an entity nowiki wrote, because a literal &#34; in the data
--- arrives as &#38;#34;.
local function wrapJson(data)
	local json = mw.text.nowiki(mw.text.jsonEncode(data)):gsub('&#34;', '"')
	-- Not searchable: the payload is data, not prose (see Module:Maps).
	return '<div class="cp-map-data navigation-not-searchable" style="display:none">' .. json .. '</div>'
end

--- The status filter shared by every tier.
---
--- `status=all` drops the filter entirely; anything else is matched literally,
--- so the four variants the wiki currently spends four pages on (operating /
--- everything / slides / alpine) become one parameter.
---
--- @param status string|nil
--- @return string
--- @param requireCoords boolean  false for the aggregate tiers, which count
---        unmapped attractions too so the map can say what it is NOT showing
local function baseWhere(status, coordColumn, requireCoords)
	local clauses = { '_pageNamespace = 0' }
	if requireCoords then
		table.insert(clauses, coordColumn .. '__lat IS NOT NULL')
		table.insert(clauses, coordColumn .. '__lon IS NOT NULL')
	end
	if status and status ~= 'all' then
		table.insert(clauses, string.format('Status = "%s"', cargoUtils.escapeSql(status)))
	end
	return table.concat(clauses, ' AND ')
end

-- Counting only what has coordinates makes a country's bubble a claim about the
-- country when it is really a claim about our coverage: 445 of the UK's 2,465
-- operating rides carry a Coord. So both numbers are gathered -- the mapped
-- count sizes the bubble, the total keeps the tooltip honest. AVG ignores
-- NULLs, so the centroid is still the mean of the mapped rows only.
local MAPPED = 'SUM(CASE WHEN Coord__lat IS NOT NULL THEN 1 ELSE 0 END)=n'

local function totalKey(kind)
	return kind .. 'T'
end

local function newCounts()
	local counts = {}
	for _, kind in ipairs(KINDS) do
		counts[kind] = 0
		counts[totalKey(kind)] = 0
	end
	return counts
end

local function toNumber(value)
	return tonumber(value) or nil
end

--- A centroid is an AVG(), so it arrives with the full float tail --
--- 41.482487142857146 rather than 41.48249. Five decimals is about a metre,
--- which is far finer than a park-sized bubble can express, and trimming the
--- tail is a fifth of the parks payload.
local function round5(value)
	if not value then return nil end
	return math.floor(value * 1e5 + 0.5) / 1e5
end

-- ---------------------------------------------------------------------------
-- Tier 1 -- countries
-- ---------------------------------------------------------------------------

--- One row per country: per-kind counts plus the centroid of its attractions.
---
--- The centroid is what anchors the bubble. It needs no country-shape lookup
--- and it lands where the attractions actually are, which for a country like
--- the USA is a good deal more honest than the geographic centre.
---
--- @param frame table
--- @return string
function p.countries(frame)
	local args = getArgs(frame)
	local byCountry = {}
	local order = {}

	for _, entry in ipairs(TABLES) do
		local rows = queryPaged(entry.name,
			'Country=c,COUNT(*)=a,' .. MAPPED .. ',AVG(Coord__lat)=y,AVG(Coord__lon)=x',
			{ where = baseWhere(args.status or 'operating', 'Coord', false), groupBy = 'Country' },
			'Country')

		for _, row in ipairs(rows) do
			-- cleanName returns NIL for an empty value, and `nil ~= ''` is true,
			-- so without the fallback a NULL Country walked straight into
			-- byCountry[nil]. Only reachable once the coord filter came off:
			-- the rows with no Country are travelling attractions (Euro Coaster,
			-- Jet Star, Tattoo / Infinity Coaster and two rides), which have no
			-- fixed country and no coordinate either, so they had never been
			-- returned before. Skipping them is right -- they belong to no
			-- country bubble -- but they must be skipped, not indexed.
			local country = cargoUtils.cleanName(row.c or '') or ''
			if country ~= '' then
				local bucket = byCountry[country]
				if not bucket then
					bucket = { c = country, counts = newCounts(), latSum = 0, lonSum = 0, total = 0 }
					byCountry[country] = bucket
					table.insert(order, country)
				end
				local n = math.floor(toNumber(row.n) or 0)
				local all = math.floor(toNumber(row.a) or 0)
				local lat, lon = toNumber(row.y), toNumber(row.x)
				bucket.counts[entry.kind] = bucket.counts[entry.kind] + n
				bucket.counts[totalKey(entry.kind)] = bucket.counts[totalKey(entry.kind)] + all
				bucket.all = (bucket.all or 0) + all
				-- Re-weight each table's mean by its row count so the merged
				-- centroid is the mean of all attractions, not of the three means.
				if lat and lon then
					bucket.latSum = bucket.latSum + lat * n
					bucket.lonSum = bucket.lonSum + lon * n
					bucket.total = bucket.total + n
				end
			end
		end
	end

	table.sort(order)
	local out = {}
	for _, country in ipairs(order) do
		local bucket = byCountry[country]
		if bucket.total > 0 then
			local row = {
				c = bucket.c,
				y = round5(bucket.latSum / bucket.total),
				x = round5(bucket.lonSum / bucket.total),
				t = bucket.total,
				a = bucket.all or bucket.total,
			}
			for _, kind in ipairs(KINDS) do
				row[kind] = bucket.counts[kind]
				row[totalKey(kind)] = bucket.counts[totalKey(kind)]
			end
			table.insert(out, row)
		end
	end

	return wrapJson({ tier = 'country', rows = out })
end

-- ---------------------------------------------------------------------------
-- Tier 2 -- parks
-- ---------------------------------------------------------------------------

--- One row per park: per-kind counts plus the centroid of its attractions.
---
--- Deliberately NOT sourced from Amusement_Parks.Coordinates. Only 820 of the
--- wiki's 2,101 park articles carry coordinates, but their attractions do --
--- 1,628 distinct parks are reachable this way against 632 operating ones with
--- their own Coordinates. Centroid-of-attractions loses no park that has
--- anything to show.
---
--- Park is a wikitext string, so SQL groups on the raw markup and two spellings
--- of one park ([[Cedar Point]] vs [[Cedar Point|the park]]) arrive as separate
--- groups. Merging on the extracted link target folds them back together.
---
--- The merge key carries the COUNTRY as well, because a Park value is often
--- plain text rather than a link and two unrelated parks then collide on it:
--- Central Park Carousel (New York) and Mars (Central Park (Brest)) both store
--- a bare "Central Park", so keying on name alone averaged New York with
--- Belarus and put a marker in the middle of the Atlantic. Same name in two
--- countries is two parks. Same name twice in ONE country still merges, but
--- the centroid then stays local instead of crossing an ocean.
---
--- @param frame table
--- @return string
function p.parks(frame)
	local args = getArgs(frame)
	local byPark = {}
	local order = {}

	for _, entry in ipairs(TABLES) do
		local rows = queryPaged(entry.name,
			'Park=k,Country=c,COUNT(*)=a,' .. MAPPED .. ',AVG(Coord__lat)=y,AVG(Coord__lon)=x',
			{ where = baseWhere(args.status or 'operating', 'Coord', false), groupBy = 'Park,Country' },
			'Park,Country')

		for _, row in ipairs(rows) do
			local raw = row.k or ''
			-- extractLinkTarget returns nil when a value holds more than one
			-- link, so an attraction shared by two parks groups under the
			-- combined name rather than being dropped or double-counted.
			local target = cargoUtils.extractLinkTarget(raw) or cargoUtils.cleanName(raw)
			local country = cargoUtils.cleanName(row.c or '') or ''
			if target and target ~= '' then
				local key = target .. '\0' .. country
				local bucket = byPark[key]
				if not bucket then
					bucket = {
						p = target,
						-- cleanName, not stripLink: stripLink resolves a SOLE
						-- wikilink and hands anything else back untouched, so a
						-- two-park value ([[Universal Studios Florida]] -
						-- [[Universal Islands of Adventure]], as Hogwarts Express
						-- has) survived as raw markup, got re-parsed into <a
						-- href="..."> inside the data div, and its quotes broke
						-- the JSON. cleanName strips every link plus bold/italic.
						d = cargoUtils.cleanName(raw) or '',
						c = country,
						counts = newCounts(), latSum = 0, lonSum = 0, total = 0,
					}
					byPark[key] = bucket
					table.insert(order, key)
				end
				local n = math.floor(toNumber(row.n) or 0)
				local all = math.floor(toNumber(row.a) or 0)
				local lat, lon = toNumber(row.y), toNumber(row.x)
				bucket.counts[entry.kind] = bucket.counts[entry.kind] + n
				bucket.counts[totalKey(entry.kind)] = bucket.counts[totalKey(entry.kind)] + all
				bucket.all = (bucket.all or 0) + all
				if lat and lon then
					bucket.latSum = bucket.latSum + lat * n
					bucket.lonSum = bucket.lonSum + lon * n
					bucket.total = bucket.total + n
				end
			end
		end
	end

	table.sort(order)
	local out = {}
	for _, key in ipairs(order) do
		local bucket = byPark[key]
		if bucket.total > 0 then
			local row = {
				p = bucket.p,
				d = bucket.d ~= '' and bucket.d or bucket.p,
				c = bucket.c ~= '' and bucket.c or nil,
				y = round5(bucket.latSum / bucket.total),
				x = round5(bucket.lonSum / bucket.total),
				t = bucket.total,
				a = bucket.all or bucket.total,
			}
			for _, kind in ipairs(KINDS) do
				row[kind] = bucket.counts[kind]
				row[totalKey(kind)] = bucket.counts[totalKey(kind)]
			end
			table.insert(out, row)
		end
	end

	return wrapJson({ tier = 'park', rows = out })
end

-- ---------------------------------------------------------------------------
-- Tier 3 -- attractions in a bounding box
-- ---------------------------------------------------------------------------

--- Build the longitude half of a bbox clause.
---
--- A box dragged across the antimeridian arrives with west > east. Left alone,
--- BETWEEN then matches nothing and the map silently empties over the Pacific;
--- splitting it into two ranges is the whole fix.
---
--- @param west number
--- @param east number
--- @return string
local function lonClause(west, east)
	if west <= east then
		return string.format('Coord__lon BETWEEN %.6f AND %.6f', west, east)
	end
	return string.format('(Coord__lon >= %.6f OR Coord__lon <= %.6f)', west, east)
end

--- The individual attractions inside a bounding box.
---
--- @param frame table  args: n, s, e, w (degrees), status, types
--- @return string
function p.bbox(frame)
	local args = getArgs(frame)

	local south, north = toNumber(args.s), toNumber(args.n)
	local west, east = toNumber(args.w), toNumber(args.e)
	if not (south and north and west and east) then
		return wrapJson({ error = 'Module:MapData.bbox: n, s, e and w are all required' })
	end

	-- A caller that only has the ride layer switched on should not pay for the
	-- other two tables.
	local wanted = {}
	if args.types and args.types ~= '' then
		for _, kind in ipairs(mw.text.split(args.types, ',', true)) do
			wanted[mw.text.trim(kind)] = true
		end
	else
		for _, kind in ipairs(KINDS) do
			wanted[kind] = true
		end
	end

	local out = {}
	for _, entry in ipairs(TABLES) do
		if wanted[entry.kind] then
			local where = table.concat({
				baseWhere(args.status or 'operating', 'Coord', true),
				string.format('Coord__lat BETWEEN %.6f AND %.6f', south, north),
				lonClause(west, east),
			}, ' AND ')

			local rows = queryPaged(entry.name,
				'_pageName=p,Park=k,Coord__lat=y,Coord__lon=x',
				{ where = where },
				'_pageName')

			for _, row in ipairs(rows) do
				table.insert(out, {
					p = row.p,
					k = cargoUtils.cleanName(row.k or ''),
					t = entry.kind,
					y = toNumber(row.y),
					x = toNumber(row.x),
				})
			end
		end
	end

	return wrapJson({ tier = 'bbox', rows = out })
end

return p
