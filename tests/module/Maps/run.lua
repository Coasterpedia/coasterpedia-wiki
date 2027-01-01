--[[
  Modules/Maps-harness/run.lua

  Checks the SQL Module:Maps.queryPoints issues, and the payload it wraps.

  The SQL is the whole point. Cargo does not report a bad field: an unknown
  column kills the entire query and returns nothing, which on a wiki page looks
  exactly like "this park has no attractions with coordinates". So this harness
  records every cargo.query call the four infobox specs make and asserts on the
  fields, the where, the join and the order.

  Run from this directory:

      cp ../Maps.lua Module_Maps.lua
      cp ../CargoUtils.lua Module_CargoUtils.lua
      lua5.4 run.lua

  It stubs mw.ext.cargo rather than snapshotting the wiki -- what is being
  tested is the query, not the data.
]]

-- ── Scribunto stand-ins ────────────────────────────────────────────────────
local calls = {}
local nextRows = {}

mw = {
	ext = {
		cargo = {
			query = function( tables, fields, opts )
				table.insert( calls, { tables = tables, fields = fields, opts = opts } )
				local rows = table.remove( nextRows, 1 ) or {}
				return rows
			end,
		},
	},
	log = function() end,
	text = {
		nowiki = function( s ) return ( s:gsub( '[<>&"\']', function( c )
			return '&#' .. c:byte() .. ';'
		end ) ) end,
		trim = function( s ) return ( tostring( s ):gsub( '^%s+', '' ):gsub( '%s+$', '' ) ) end,
	},
	title = {
		getCurrentTitle = function()
			return { text = 'Cedar Point', prefixedText = 'Cedar Point' }
		end,
	},
	language = {
		getContentLanguage = function()
			return { lc = function( _, s ) return string.lower( s ) end }
		end,
	},
}

local function encode( v )
	local t = type( v )
	if t == 'nil' then return 'null' end
	if t == 'boolean' then return tostring( v ) end
	if t == 'number' then
		if v == math.floor( v ) and math.abs( v ) < 1e15 then return string.format( '%d', v ) end
		return ( string.format( '%.6f', v ):gsub( '0+$', '' ):gsub( '%.$', '' ) )
	end
	if t == 'string' then
		return '"' .. v:gsub( '[\\"]', '\\%0' ):gsub( '\n', '\\n' ) .. '"'
	end
	local n = 0
	for _ in pairs( v ) do n = n + 1 end
	if #v == n then
		local parts = {}
		for _, item in ipairs( v ) do table.insert( parts, encode( item ) ) end
		return '[' .. table.concat( parts, ',' ) .. ']'
	end
	local keys = {}
	for k in pairs( v ) do table.insert( keys, k ) end
	table.sort( keys )
	local parts = {}
	for _, k in ipairs( keys ) do
		table.insert( parts, encode( tostring( k ) ) .. ':' .. encode( v[ k ] ) )
	end
	return '{' .. table.concat( parts, ',' ) .. '}'
end
mw.text.jsonEncode = encode

package.preload[ 'strict' ] = function() return {} end
package.preload[ 'libraryUtil' ] = function()
	return { checkType = function() end, checkTypeForNamedArg = function() end }
end
package.preload[ 'Module:CargoUtils' ] = function()
	return dofile( 'Module_CargoUtils.lua' )
end

local maps = dofile( 'Module_Maps.lua' )

-- ── assertions ─────────────────────────────────────────────────────────────
local fails, checks = 0, 0

local function check( label, ok, detail )
	checks = checks + 1
	if ok then
		print( '  ok   ' .. label )
	else
		fails = fails + 1
		print( '  FAIL ' .. label .. ( detail and ( '\n         ' .. tostring( detail ) ) or '' ) )
	end
end

local function reset( rowSets )
	calls = {}
	nextRows = rowSets or {}
end

local function findCall( pattern )
	for _, call in ipairs( calls ) do
		if call.tables:find( pattern, 1, true ) then return call end
	end
	return nil
end

-- Every column any query names, so a typo in a field list or a where clause is
-- caught here rather than as an empty map on the wiki.
--
-- Taken from the live schemas (cargo-describe-table), not from memory. Note
-- Amusement_Parks has NO Park column -- a country or company scope that tried
-- to filter parks by Park would kill the query, and this table is what says so.
local ATTRACTION_COLUMNS = {
	_pageName = true, _pageNamespace = true, _pageID = true, _ID = true,
	Name = true, Park = true, Location = true, State = true, Country = true,
	Status = true, Coord = true, Coord__lat = true, Coord__lon = true,
	Manufacturer = true, Builder = true, Designer = true, Operator = true,
	Opened = true, Closed = true, Section = true, Subsection = true,
	-- Product is declared on all three, but as a LIST on Water_Slides only.
	-- Cardinality is not a column-existence question, so it is not modelled
	-- here -- the product section below asserts the operator instead.
	Product = true,
}

local KNOWN_COLUMNS = {
	Roller_Coasters = ATTRACTION_COLUMNS,
	Rides = ATTRACTION_COLUMNS,
	Water_Slides = ATTRACTION_COLUMNS,
	Amusement_Parks = {
		_pageName = true, _pageNamespace = true, _pageID = true, _ID = true,
		Name = true, Location = true, Country = true, State = true,
		Status = true, Opened = true, Closed = true, Opening = true,
		Operated = true, Owner = true, Operator = true, Operating_Season = true,
		Area = true, Website = true,
		Coordinates = true, Coordinates__lat = true, Coordinates__lon = true,
	},
	History = {
		_pageName = true, _pageNamespace = true, _pageID = true, Name = true,
		Type = true, Position = true,
	},
	-- Cargo's own page table, joined by the park-coordinate lookup:
	-- _pageNameOrRedirect is the redirect target for a redirect and the page
	-- itself otherwise, which is what makes one join cover both.
	_pageData = {
		_pageName = true, _pageNamespace = true, _pageID = true, _ID = true,
		_pageTitle = true, _pageNameOrRedirect = true,
	},
	Roller_Coaster_Past_Locations = {
		_pageName = true, _pageNamespace = true, _pageID = true,
		Name = true, Park = true, Location = true, State = true, Country = true,
		Operator = true, Ordering = true, Opened = true, Closed = true,
		Section = true, Subsection = true, Cost = true, Construction = true,
		Replaced = true, Replacement = true,
		PastCoord = true, PastCoord__lat = true, PastCoord__lon = true,
	},
}

--- Every column reference in a call, as `Table.Column` where the SQL qualifies
--- it and `Column` where it does not.
local function columnsIn( call )
	local seen = {}
	local function scan( sql )
		if not sql then return end
		-- strip string literals first: a park called "Status Quo" is not a column.
		-- Both quote styles: the match clauses quote with ", and quoteList --
		-- which builds the park lookup's IN list -- quotes with '.
		sql = sql:gsub( '"[^"]*"', '""' ):gsub( "'[^']*'", "''" )
		for token in sql:gmatch( '[%w_]+%.[%w_]+' ) do seen[ token ] = true end
		for token in sql:gmatch( '[%a_][%w_]*' ) do
			if not seen[ token ] then seen[ token ] = true end
		end
	end
	scan( call.fields )
	scan( call.opts.where )
	scan( call.opts.join )
	scan( call.opts.orderBy )
	return seen
end

local SQL_WORDS = {
	AND = true, OR = true, NOT = true, IS = true, NULL = true, LIKE = true,
	HOLDS = true, BETWEEN = true, CONCAT = true, IN = true, COALESCE = true,
}

--- Cargo resolves a qualified coordinate helper (Amusement_Parks.Coord__lat) in
--- WHERE and ORDER BY but NOT in a field list -- there it throws 'No field
--- named "Coord__lat" found for the database table' and takes the whole query
--- with it. Asking for the field itself makes Cargo expand it.
---
--- This is what broke every joined map on the first deploy, so it gets its own
--- check over every query rather than living in one field-list assertion.
local function checkNoHelperInFields( label )
	local bad = {}
	for _, call in ipairs( calls ) do
		for token in call.fields:gmatch( '[%w_]+%.[%w_]+__l[ao][tn]' ) do
			table.insert( bad, token )
		end
	end
	check( label .. ': no qualified __lat/__lon in a field list', #bad == 0,
		table.concat( bad, ', ' ) )
end

--- No query may name a column its tables do not have.
local function checkColumns( label )
	local bad = {}
	for _, call in ipairs( calls ) do
		local tables = {}
		for name in call.tables:gmatch( '[^,]+' ) do
			tables[ #tables + 1 ] = ( name:gsub( '^%s+', '' ):gsub( '%s+$', '' ) )
		end
		for token in pairs( columnsIn( call ) ) do
			local qualifier, column = token:match( '^([%w_]+)%.([%w_]+)$' )
			if qualifier then
				local schema = KNOWN_COLUMNS[ qualifier ]
				if schema and not schema[ column ] then
					table.insert( bad, token )
				end
			elseif not SQL_WORDS[ token ] and not KNOWN_COLUMNS[ token ] then
				-- unqualified: must exist in at least one of the query's tables
				local found = false
				for _, name in ipairs( tables ) do
					if KNOWN_COLUMNS[ name ] and KNOWN_COLUMNS[ name ][ token ] then found = true end
				end
				if not found and token:match( '^[%u_]' ) then
					table.insert( bad, token .. ' (in ' .. call.tables .. ')' )
				end
			end
		end
	end
	table.sort( bad )
	check( label .. ': every column exists', #bad == 0, table.concat( bad, ', ' ) )
end

-- ── the infobox specs, verbatim from the modules ───────────────────────────
local page = 'Cedar Point'

local SPECS = {}

SPECS.park = {
	match = { { columns = { 'Park' }, values = { page } } },
	layers = {
		{ tables = { { name = 'Roller_Coasters' }, { name = 'Rides' }, { name = 'Water_Slides' } } },
		{
			tables = { { name = 'Roller_Coasters' }, { name = 'Rides' }, { name = 'Water_Slides' } },
			pastLocation = true,
			matchStint = true,
		},
	},
}

SPECS.person = {
	match = { { columns = { 'Designer' }, values = { page } } },
	layers = {
		{ tables = { { name = 'Roller_Coasters' }, { name = 'Rides' }, { name = 'Water_Slides' } } },
		{
			tables = { { name = 'Roller_Coasters' }, { name = 'Rides' }, { name = 'Water_Slides' } },
			pastLocation = true,
		},
	},
}

local mfrTables = { { name = 'Roller_Coasters' }, { name = 'Rides' }, { name = 'Water_Slides' } }
SPECS.manufacturer = {
	match = { { columns = { 'Manufacturer', 'Builder', 'Designer' }, values = { page } } },
	layers = {
		{ tables = mfrTables },
		{ tables = mfrTables, pastLocation = true },
	},
}

-- Module:CountryPage. Four tables, and a State clause only for a US state.
SPECS.country = {
	match = {
		{ columns = { 'Country' }, values = { 'USA' } },
		{ columns = { 'State' }, values = { 'Florida' } },
	},
	layers = {
		{
			tables = {
				{ name = 'Roller_Coasters' }, { name = 'Rides' },
				{ name = 'Water_Slides' }, { name = 'Amusement_Parks' },
			},
		},
	},
}

local function historyMatch( positionIsFirst )
	return { table = 'History', match = {
		{ columns = { 'Name' }, values = { page } },
		{ columns = { 'Type' }, values = { 'owner', 'operator' } },
		{ columns = { 'Position' }, values = { '1' }, negate = not positionIsFirst },
	} }
end
SPECS.company = {
	match = {
		{ columns = { 'Operator' }, values = { page } },
		{ columns = { 'Park' }, isNull = true },
		{ columns = { 'Location' }, values = { 'Travelling', 'Traveling' }, negate = true },
	},
	layers = {
		{ tables = { { name = 'Amusement_Parks' } }, join = historyMatch( true ) },
		{ tables = { { name = 'Amusement_Parks' } }, join = historyMatch( false ), historic = true },
		{ tables = { { name = 'Roller_Coasters' }, { name = 'Rides' } } },
	},
}

-- Module:Infobox/product/common. One class at a time -- the product's own table
-- is its class -- and the only spec whose match rides a Cargo LIST field.
local function productSpec( attraction, isList )
	local tables = { { name = attraction } }
	return {
		match = { { columns = { 'Product' }, values = { 'TORNADO (ProSlide product)' },
			list = isList } },
		layers = {
			{ tables = tables },
			{ tables = tables, pastLocation = true },
		},
	}
end
SPECS.coasterProduct = productSpec( 'Roller_Coasters', false )
SPECS.slideProduct   = productSpec( 'Water_Slides', true )

-- ── park ───────────────────────────────────────────────────────────────────
print( '\npark:' )
reset()
maps.queryPoints( SPECS.park )
check( 'six queries -- three tables, current and past', #calls == 6, #calls )
checkColumns( 'park' )
checkNoHelperInFields( 'park' )

local coasters = findCall( 'Roller_Coasters' )
-- Name as well as _pageName: the title carries a disambiguator the map does
-- not want to show, and all four point tables declare Name as a String. A field
-- a table does not have kills the whole query and returns nothing, which on the
-- page is indistinguishable from "no attractions have coordinates", so the
-- field list is pinned here on purpose.
check( 'asks for the five point fields',
	coasters.fields == '_pageName=p,Name=n,Park=k,Coord=c,Status=s',
	coasters.fields )
check( 'requires both coordinate halves',
	coasters.opts.where:find( 'Coord__lat IS NOT NULL', 1, true ) and
	coasters.opts.where:find( 'Coord__lon IS NOT NULL', 1, true ) )
check( 'mainspace only', coasters.opts.where:find( '_pageNamespace = 0', 1, true ) ~= nil )
check( 'no status filter -- the reader does that now',
	coasters.opts.where:find( 'Status =' ) == nil, coasters.opts.where )
check( 'orderBy is a total order, as OFFSET needs',
	coasters.opts.orderBy == '_pageName,Coord__lat,Coord__lon', coasters.opts.orderBy )
check( 'matches the park three ways -- plain, [[link]] and [[link|display]]',
	select( 2, coasters.opts.where:gsub( 'Park ', '' ) ) == 3, coasters.opts.where )

local past = findCall( 'Roller_Coaster_Past_Locations' )
check( 'past locations use PastCoord, not Coord',
	past.fields:find( 'PastCoord=c', 1, true ) and not past.fields:find( ',Coord=', 1, true ),
	past.fields )
check( 'past locations are not asked for a Status they do not have',
	past.fields:find( 'Status' ) == nil, past.fields )
-- The park asks what used to stand HERE, so the match is the STINT's Park. The
-- base row's Park is where the attraction is NOW, which is somewhere else by
-- definition -- matching that returns nothing.
check( 'the park map matches the stint\'s Park, not the base table\'s',
	past.opts.where:find( 'Roller_Coaster_Past_Locations.Park ', 1, true ) ~= nil and
	past.opts.where:find( 'Roller_Coasters.Park ', 1, true ) == nil, past.opts.where )
check( 'and joins, because only the base table says what kind a stint is',
	past.opts.join ~= nil, tostring( past.opts.join ) )

-- ── person ─────────────────────────────────────────────────────────────────
print( '\nperson:' )
reset()
maps.queryPoints( SPECS.person )
check( 'six queries -- three tables, current and past', #calls == 6, #calls )
checkColumns( 'person' )
checkNoHelperInFields( 'person' )

-- The coaster one specifically: all three tables get a past-location query,
-- and the assertions below are about which table each part is sourced from.
local pastJoin
for _, call in ipairs( calls ) do
	if call.opts.join and call.tables:find( 'Roller_Coaster_Past_Locations,Roller_Coasters', 1, true ) then
		pastJoin = call
	end
end
check( 'the past-location join is on _pageID',
	pastJoin and pastJoin.opts.join == 'Roller_Coasters._pageID=Roller_Coaster_Past_Locations._pageID',
	pastJoin and pastJoin.opts.join )
check( 'the match is evaluated against the BASE table, the coordinate against the stint',
	pastJoin and pastJoin.opts.where:find( 'Roller_Coasters.Designer', 1, true ) ~= nil and
	pastJoin.opts.where:find( 'PastCoord__lat IS NOT NULL', 1, true ) ~= nil,
	pastJoin and pastJoin.opts.where )
check( 'the page name comes from the base table, not the stint',
	pastJoin and pastJoin.fields:find( 'Roller_Coasters._pageName=p', 1, true ) ~= nil,
	pastJoin and pastJoin.fields )

-- ── manufacturer ───────────────────────────────────────────────────────────
print( '\nmanufacturer:' )
reset()
maps.queryPoints( SPECS.manufacturer )
checkColumns( 'manufacturer' )
checkNoHelperInFields( 'manufacturer' )
local mfr = findCall( 'Roller_Coasters' )
check( 'all three credit columns are OR\'d in one clause',
	mfr.opts.where:find( 'Manufacturer', 1, true ) and
	mfr.opts.where:find( 'Builder', 1, true ) and
	mfr.opts.where:find( 'Designer', 1, true ), mfr.opts.where )

-- ── park company ───────────────────────────────────────────────────────────
print( '\npark company:' )
reset()
maps.queryPoints( SPECS.company )
check( 'four queries -- two park layers plus coasters and rides', #calls == 4, #calls )
checkColumns( 'company' )
checkNoHelperInFields( 'company' )

local parks = findCall( 'Amusement_Parks' )
check( 'a park\'s coordinate column is Coordinates, not Coord',
	parks.fields:find( 'Amusement_Parks.Coordinates=c', 1, true ) ~= nil, parks.fields )
check( 'a park\'s context is its country',
	parks.fields:find( 'Amusement_Parks.Country=k', 1, true ) ~= nil, parks.fields )
check( 'the History join is on _pageID',
	parks.opts.join == 'Amusement_Parks._pageID=History._pageID', parks.opts.join )
check( 'the join layer matches History, not the spec match',
	parks.opts.where:find( 'History.Name', 1, true ) ~= nil and
	parks.opts.where:find( 'Operator', 1, true ) == nil, parks.opts.where )
check( 'every field is qualified once the query has two tables',
	parks.fields:find( '^Amusement_Parks%._pageName=p' ) ~= nil, parks.fields )

local former
for _, call in ipairs( calls ) do
	if call.opts.where and call.opts.where:find( 'NOT (History.Position', 1, true ) then former = call end
end
check( 'the former-tenure layer negates Position = 1', former ~= nil,
	'no NOT (History.Position...) clause found' )

local travelling = findCall( 'Rides' )
check( 'travelling attractions keep the spec match, including the IS NULL',
	travelling.opts.where:find( 'Park IS NULL', 1, true ) ~= nil, travelling.opts.where )
check( 'and the negated Location clause',
	travelling.opts.where:find( 'NOT (Location', 1, true ) ~= nil, travelling.opts.where )

-- ── country ────────────────────────────────────────────────────────────────
print( '\ncountry:' )
reset()
maps.queryPoints( SPECS.country )
check( 'one query per table, unjoined', #calls == 4, #calls )
checkColumns( 'country' )
checkNoHelperInFields( 'country' )

local cParks = findCall( 'Amusement_Parks' )
check( 'a park in a country scope is queried unjoined, so its fields are bare',
	cParks.opts.join == nil and cParks.fields:find( '^_pageName=p' ) ~= nil, cParks.fields )
check( 'and still on Coordinates, not Coord',
	cParks.fields:find( 'Coordinates=c', 1, true ) ~= nil, cParks.fields )
check( 'Country and State are AND\'d, not OR\'d -- a state is a narrowing',
	cParks.opts.where:find( ') AND (', 1, true ) ~= nil, cParks.opts.where )

local cCoasters = findCall( 'Roller_Coasters' )
check( 'no status filter -- the reader has the toggle now',
	cCoasters.opts.where:find( 'Status =' ) == nil, cCoasters.opts.where )

-- ── product ────────────────────────────────────────────────────────────────
-- Water_Slides.Product is a list field and the other two are not, so the
-- operator has to come from the TABLE. Getting it wrong is not a near miss:
-- Cargo rejects the whole query and the page shows an empty map, which is
-- indistinguishable from a product with no installations placed.
print( '\nproduct:' )

reset()
maps.queryPoints( SPECS.coasterProduct )
check( 'two queries -- one table, current and past', #calls == 2, #calls )
checkColumns( 'coaster product' )
checkNoHelperInFields( 'coaster product' )

local cpCurrent = calls[ 1 ]
check( 'a string Product keeps = and LIKE',
	cpCurrent.opts.where:find( 'Product = "', 1, true ) ~= nil
		and cpCurrent.opts.where:find( 'Product LIKE', 1, true ) ~= nil,
	cpCurrent.opts.where )
check( 'and never reaches for HOLDS',
	cpCurrent.opts.where:find( 'HOLDS', 1, true ) == nil, cpCurrent.opts.where )
check( 'no status filter -- the old spec had two lists that between them lost '
	.. 'planned and unknown',
	cpCurrent.opts.where:find( 'Status =' ) == nil, cpCurrent.opts.where )

reset()
maps.queryPoints( SPECS.slideProduct )
check( 'two queries for the list class too', #calls == 2, #calls )
checkColumns( 'slide product' )
checkNoHelperInFields( 'slide product' )

local spCurrent, spPast = calls[ 1 ], calls[ 2 ]
check( 'a list Product uses HOLDS for the equality alternative',
	spCurrent.opts.where:find( 'Product HOLDS "', 1, true ) ~= nil, spCurrent.opts.where )
check( 'and HOLDS LIKE for both link alternatives',
	select( 2, spCurrent.opts.where:gsub( 'HOLDS LIKE', '' ) ) == 2, spCurrent.opts.where )
check( 'no operator Cargo would reject survives -- not = , not bare LIKE',
	spCurrent.opts.where:find( 'Product =' ) == nil
		and spCurrent.opts.where:find( 'Product LIKE' ) == nil,
	spCurrent.opts.where )

-- The past-location layer joins, so the match is qualified. HOLDS takes exactly
-- one token after it, and the qualifier belongs on the LEFT of the operator --
-- Water_Slides.Product HOLDS "x", never Product HOLDS Water_Slides."x".
check( 'the joined past-location match is qualified against the base table',
	spPast.opts.where:find( 'Water_Slides.Product HOLDS', 1, true ) ~= nil,
	spPast.opts.where )
check( 'and the coordinate still comes from the stint',
	spPast.opts.where:find( 'PastCoord__lat IS NOT NULL', 1, true ) ~= nil,
	spPast.opts.where )
-- A stint records where a thing STOOD, not what it is: it has no Product of its
-- own, so matchStint would filter on a column that does not exist and kill the
-- query.
check( 'the match is not evaluated against the stint, which has no Product',
	spPast.opts.where:find( 'Roller_Coaster_Past_Locations.Product', 1, true ) == nil,
	spPast.opts.where )

-- ── park fallback ──────────────────────────────────────────────────────────
-- An indoor coaster has no coordinate to record, so the coordinate WHERE
-- clause that keeps empty rows out of every other query dropped it from the
-- map outright. parkFallback places it at its park instead.
print( '\npark fallback:' )

local fallbackSpec = productSpec( 'Roller_Coasters', false )
fallbackSpec.parkFallback = true

reset( {
	{ -- the ordinary layer: an installation that carries its own coordinate
		{ p = 'Steel Vengeance', n = 'Steel Vengeance', k = '[[Cedar Point]]',
			s = 'Operating', c = '41.48249, -82.68362' },
	},
	{ -- the ones with none. No c at all -- the query never asks for it.
		{ p = 'Achterbahn (Bayern Park)', n = 'Achterbahn', k = '[[Bayern Park]]', s = 'operating' },
		-- a piped link: the target is what the lookup needs, not the display
		{ p = 'Buzz Coaster', n = 'Buzz Coaster', k = '[[Funland (Indonesia)|Funland]]', s = 'operating' },
		{ p = 'Kaninus', n = 'Kaninus', k = '[[BonBon-Land]]', s = 'in storage' },
	},
	{ -- the park lookup. Funland is absent: two in three parks have no
	  -- coordinate either, and those attractions stay off the map.
		{ t = 'Bayern Park', c = '48.6, 12.7' },
		{ t = 'BonBon-Land', c = '55.260516, 11.860919' },
	},
	{}, -- past locations
} )
local fbPoints = maps.queryPoints( fallbackSpec )
check( 'four queries -- the layer, its coordinate-less rows, their parks, the past',
	#calls == 4, #calls )
checkColumns( 'park fallback' )
checkNoHelperInFields( 'park fallback' )

local fbRows, fbParks = calls[ 2 ], calls[ 3 ]
check( 'the fallback asks only for rows with no coordinate of their own',
	fbRows.opts.where:find( 'Coord__lat IS NULL', 1, true ) ~= nil, fbRows.opts.where )
check( 'and only for rows that name a park to fall back to',
	fbRows.opts.where:find( 'COALESCE(Park,"") != ""', 1, true ) ~= nil, fbRows.opts.where )
check( 'the scope\'s own match still rides on it',
	fbRows.opts.where:find( 'Product', 1, true ) ~= nil, fbRows.opts.where )
-- OFFSET without a total order duplicates and drops rows between pages, and
-- the coordinate the other queries page on does not exist here by definition.
check( 'paged on a total order that does not involve a coordinate',
	fbRows.opts.orderBy == '_pageName,_ID', fbRows.opts.orderBy )
check( 'it never asks for the coordinate column it just said is null',
	fbRows.fields:find( 'Coord', 1, true ) == nil, fbRows.fields )

check( 'the park lookup joins through _pageData, so a Park linking to a '
	.. 'redirect still resolves',
	fbParks.opts.join == '_pageData._pageNameOrRedirect=Amusement_Parks._pageName',
	fbParks.opts.join )
check( 'it looks up the link TARGET, not the piped display text',
	fbParks.opts.where:find( "'Funland (Indonesia)'", 1, true ) ~= nil
		and fbParks.opts.where:find( "'Funland'", 1, true ) == nil,
	fbParks.opts.where )
check( 'and asks each park once, however many attractions cite it',
	select( 2, fbParks.opts.where:gsub( "'", '' ) ) == 6, fbParks.opts.where )
check( 'a park with no coordinate is excluded in SQL, not in Lua',
	fbParks.opts.where:find( 'Amusement_Parks.Coordinates__lat IS NOT NULL', 1, true ) ~= nil,
	fbParks.opts.where )

local fbByPage = {}
for _, row in ipairs( fbPoints ) do fbByPage[ row.p ] = row end
check( 'an attraction with no coordinate is placed at its park',
	fbByPage[ 'Achterbahn (Bayern Park)' ] ~= nil
		and fbByPage[ 'Achterbahn (Bayern Park)' ].y == 48.6, #fbPoints )
check( 'and flagged, so the tooltip can say the pin is the park\'s',
	fbByPage[ 'Achterbahn (Bayern Park)' ].a == 1 )
check( 'it keeps its own status, which is what the reader filters on',
	fbByPage[ 'Kaninus' ].s == 'in storage', fbByPage[ 'Kaninus' ].s )
check( 'a point carrying its own coordinate is not flagged',
	fbByPage[ 'Steel Vengeance' ].a == nil )
check( 'an attraction whose park has no coordinate either is still dropped',
	fbByPage[ 'Buzz Coaster' ] == nil and #fbPoints == 3, #fbPoints )

-- The lookup is the second of the two, so nothing missing a coordinate means
-- neither runs past the first.
reset( { {}, {}, {} } )
maps.queryPoints( fallbackSpec )
check( 'no coordinate-less rows costs no park lookup', #calls == 3, #calls )

-- ── attraction fallback ────────────────────────────────────────────────────
-- The mirror of the above, and the reason it exists: three in five park
-- articles record no coordinate, so an operator's map came back empty while
-- every park it runs had mapped rides standing in it.
print( '\nattraction fallback:' )

local afSpec = {
	match = SPECS.company.match,
	layers = SPECS.company.layers,
	attractionFallback = true,
}

reset( {
	{ -- L1: a park that carries its own coordinate
		{ p = 'Parc Saint Paul', n = 'Parc Saint Paul', k = '[[France]]',
			s = 'Operating', c = '49.45, 2.13' },
	},
	{ -- L1 fallback: the parks with none. No c -- the query never asks for it.
		{ p = 'Bagatelle', n = 'Bagatelle', k = '[[France]]', s = 'operating' },
		{ p = 'Drayton Manor Resort', n = 'Drayton Manor Resort',
			k = '[[United Kingdom]]', s = 'operating' },
	},
	{ -- L1 fallback: every title that reaches those parks
		{ t = 'Bagatelle', r = 'Bagatelle' },
		{ t = 'Drayton Manor Resort', r = 'Drayton Manor Resort' },
		{ t = 'Drayton Manor', r = 'Drayton Manor Resort' },
	},
	{ -- L1 fallback: Roller_Coasters. Bagatelle's five are the live values.
		{ p = "Coleoz'Arbres",   k = '[[Bagatelle]]', c = '50.429189, 1.599114' },
		{ p = 'Famous Jack',     k = '[[Bagatelle]]', c = '50.430361, 1.599568' },
		{ p = 'Gaz Express',     k = '[[Bagatelle]]', c = '50.429024, 1.602062' },
		{ p = 'Spirale Express', k = '[[Bagatelle]]', c = '50.430383, 1.60534'  },
		{ p = 'Triops',          k = '[[Bagatelle]]', c = '50.429295, 1.598988' },
		{ p = 'Shockwave', k = '[[Drayton Manor Resort]]', c = '52.611800, -1.726900' },
		-- linked through a redirect, and piped: the target is what the lookup
		-- keys on, and the redirect is what makes it reach this park at all.
		{ p = 'The Wave', k = '[[Drayton Manor|Drayton Manor]]', c = '52.612500, -1.727500' },
		-- a mistyped sign, which is what the median is here to survive
		{ p = 'Troublesome Trucks', k = '[[Drayton Manor Resort]]', c = '-52.600000, -1.730000' },
	},
	{}, {},  -- L1 fallback: Rides, Water_Slides
	{},      -- L2 regular
	{},      -- L2 fallback: no coordinate-less parks, so it stops here
	{}, {},  -- L3: Roller_Coasters, Rides
} )
local afPoints = maps.queryPoints( afSpec )
check( 'ten queries -- and the three lookups are skipped on the layer with '
	.. 'nothing missing a coordinate', #calls == 10, #calls )
checkColumns( 'attraction fallback' )
checkNoHelperInFields( 'attraction fallback' )

local afParks, afTitles, afRides = calls[ 2 ], calls[ 3 ], calls[ 4 ]
check( 'the fallback asks only for parks with no coordinate of their own',
	afParks.opts.where:find( 'Amusement_Parks.Coordinates__lat IS NULL', 1, true ) ~= nil,
	afParks.opts.where )
check( 'it runs on a joined layer, which is the whole point of it',
	afParks.opts.join == 'Amusement_Parks._pageID=History._pageID', afParks.opts.join )
check( "and evaluates the layer's join match, not the spec's",
	afParks.opts.where:find( 'History.Name', 1, true ) ~= nil
		and afParks.opts.where:find( 'Operator', 1, true ) == nil, afParks.opts.where )
check( 'it never asks for the coordinate column it just said is null',
	afParks.fields:find( 'Coordinates', 1, true ) == nil, afParks.fields )
check( 'paged on a total order that does not involve a coordinate',
	afParks.opts.orderBy == 'Amusement_Parks._pageName,Amusement_Parks._ID',
	afParks.opts.orderBy )

check( 'the titles are collected in one read, not one per park',
	afTitles.tables == '_pageData'
		and afTitles.opts.where:find( '_pageNameOrRedirect IN', 1, true ) ~= nil,
	afTitles.opts.where )
check( 'the rides are matched against every title, redirects included',
	afRides.opts.where:find( '[[Drayton Manor]]', 1, true ) ~= nil
		and afRides.opts.where:find( '[[Drayton Manor Resort]]', 1, true ) ~= nil,
	afRides.opts.where )
check( 'and only rides that carry a coordinate are asked for',
	afRides.opts.where:find( 'Coord__lat IS NOT NULL', 1, true ) ~= nil,
	afRides.opts.where )

local afByPage = {}
for _, row in ipairs( afPoints ) do afByPage[ row.p ] = row end

check( 'a park with no coordinate is placed at the middle of its rides',
	afByPage.Bagatelle ~= nil and afByPage.Bagatelle.y == 50.429295
		and afByPage.Bagatelle.x == 1.599568,
	afByPage.Bagatelle and ( afByPage.Bagatelle.y .. ', ' .. afByPage.Bagatelle.x ) )
check( 'a mistyped sign moves it nowhere -- the median ignores the outlier a '
	.. 'mean would carry',
	afByPage[ 'Drayton Manor Resort' ].y == 52.6118
		and afByPage[ 'Drayton Manor Resort' ].x == -1.7275,
	afByPage[ 'Drayton Manor Resort' ].y .. ', ' .. afByPage[ 'Drayton Manor Resort' ].x )
check( 'it stays a park pin, not one of the rides it was derived from',
	afByPage.Bagatelle.t == 'park', afByPage.Bagatelle.t )
check( 'it keeps its own status, which is what the reader filters on',
	afByPage.Bagatelle.s == 'operating', afByPage.Bagatelle.s )
-- The flag is the record of where the point came from, not something the
-- tooltip says: a derived park point lands on the park either way.
check( 'and is flagged as derived rather than surveyed',
	afByPage.Bagatelle.a == 1 )
check( 'a park carrying its own coordinate is not flagged',
	afByPage[ 'Parc Saint Paul' ].a == nil )

-- A park whose rides have no coordinates either cannot be placed, and must not
-- be emitted at (nil, nil).
reset( {
	{},
	{ { p = 'Aquacolors', n = 'Aquacolors', k = '[[Croatia]]', s = 'operating' } },
	{ { t = 'Aquacolors', r = 'Aquacolors' } },
	{}, {}, {},
	{}, {},
	{}, {},
} )
local afNone = maps.queryPoints( afSpec )
check( 'a park whose rides have no coordinates either is dropped, not emitted '
	.. 'at nil', #afNone == 0, #afNone )

-- Only a park has attractions inside it. An attraction's own fallback is its
-- park, which is parkFallback -- asking both of one layer would be two answers
-- to one question.
reset( { {}, {}, {}, {}, {}, {}, {}, {} } )
maps.queryPoints( { match = SPECS.company.match, attractionFallback = true,
	layers = { { tables = { { name = 'Roller_Coasters' }, { name = 'Rides' } } } } } )
check( 'an attraction layer costs no fallback query at all', #calls == 2, #calls )

-- ── rows and payload ───────────────────────────────────────────────────────
print( '\nrows:' )
reset( {
	{ -- Roller_Coasters. c is the shape Cargo really returns for a
	  -- Coordinates field: decimal degrees, "lat, lon".
		{ p = 'Steel Vengeance', n = 'Steel Vengeance', k = '[[Cedar Point]]', s = 'Operating', c = '41.48249, -82.68362' },
		-- Name differs from the title, which is the case the field exists for:
		-- the title disambiguates, the article does not.
		{ p = 'Wildcat (Cedar Point)', n = 'Wildcat', k = '[[Cedar Point]]', s = 'Defunct', c = '41.4812, -82.6841' },
		-- an empty coordinate, which is what a row with none comes back as:
		-- must be dropped, not emitted at (nil, nil)
		{ p = 'Ghost', k = '[[Cedar Point]]', s = 'Operating', c = '' },
	},
	{}, {}, -- Rides, Water_Slides
	-- the three past-location queries, one per base table. The slide is the
	-- Typhoon (Canada's Wonderland) case: a WATER SLIDE with a past location,
	-- in a table named for coasters.
	-- n is the STINT's name, bn the base table's. Wild Mouse stood here under an
	-- earlier name; Typhoon's stint recorded none, so it falls back.
	{ { p = 'Wild Mouse', n = "''[[Wildcat]]''", bn = 'Wild Mouse',
		k = "''[[Cedar Point]]''", c = '41.4800, -82.6800' } },
	{},
	{ { p = 'Typhoon', n = '', bn = 'Typhoon Falls',
		k = '[[Cedar Point]]', c = '41.4700, -82.6700' } },
} )
local points = maps.queryPoints( SPECS.park )
check( 'a row with no coordinate is dropped', #points == 4, #points )

local byPage = {}
for _, row in ipairs( points ) do byPage[ row.p ] = row end

check( 'status is lowercased so one comparison serves every spelling',
	byPage[ 'Steel Vengeance' ].s == 'operating', byPage[ 'Steel Vengeance' ].s )
check( 'the "lat, lon" string is parsed into two numbers',
	byPage[ 'Steel Vengeance' ].y == 41.48249 and byPage[ 'Steel Vengeance' ].x == -82.68362,
	tostring( byPage[ 'Steel Vengeance' ].y ) .. '/' .. tostring( byPage[ 'Steel Vengeance' ].x ) )
check( 'the park name is cleaned of link markup',
	byPage[ 'Steel Vengeance' ].k == 'Cedar Point', byPage[ 'Steel Vengeance' ].k )
check( 'and of italics, which would otherwise reach the JSON as wikitext',
	byPage[ 'Wild Mouse' ].k == 'Cedar Point', byPage[ 'Wild Mouse' ].k )
check( 'an operating attraction is not flagged historic',
	byPage[ 'Steel Vengeance' ].h == nil )
check( 'a defunct one is not flagged either -- its status already says so',
	byPage[ 'Wildcat (Cedar Point)' ].h == nil and byPage[ 'Wildcat (Cedar Point)' ].s == 'defunct' )

-- Name is what the tooltip shows; the title is what it links to. Emitted only
-- where the two differ, so a manufacturer scope does not carry every title
-- twice.
check( 'Name is carried when it differs from the title',
	byPage[ 'Wildcat (Cedar Point)' ].n == 'Wildcat', byPage[ 'Wildcat (Cedar Point)' ].n )
check( 'and omitted when it is the same string',
	byPage[ 'Steel Vengeance' ].n == nil, byPage[ 'Steel Vengeance' ].n )
check( 'a past location takes the STINT\'s name, not the base table\'s',
	byPage[ 'Wild Mouse' ].n == 'Wildcat', byPage[ 'Wild Mouse' ].n )
check( 'and falls back to the base table where the stint recorded none',
	byPage[ 'Typhoon' ].n == 'Typhoon Falls', byPage[ 'Typhoon' ].n )
check( 'a past location is flagged, and carries the status the table lacks',
	byPage[ 'Wild Mouse' ].h == 1 and byPage[ 'Wild Mouse' ].s == 'relocated',
	tostring( byPage[ 'Wild Mouse' ].h ) .. '/' .. tostring( byPage[ 'Wild Mouse' ].s ) )
check( 'a relocated coaster is a coaster', byPage[ 'Wild Mouse' ].t == 'coaster',
	byPage[ 'Wild Mouse' ].t )
-- Roller_Coaster_Past_Locations is named for coasters and holds every type, so
-- a constant kind here labelled Typhoon (Canada's Wonderland) a coaster on the
-- live ProSlide map.
check( 'a relocated WATER SLIDE is a water slide, not a coaster',
	byPage[ 'Typhoon' ].t == 'slide', byPage[ 'Typhoon' ].t )

print( '\ndedupe:' )
reset( {
	{
		{ p = 'Nemesis', k = '[[Alton Towers]]', s = 'Operating', c = '52.9871, -1.8918' },
		{ p = 'Nemesis', k = '[[Alton Towers]]', s = 'Operating', c = '52.9871, -1.8918' },
	},
	{}, {}, {}, {}, {},
} )
check( 'the same attraction reached twice is one point',
	#maps.queryPoints( SPECS.park ) == 1 )

-- The park company case, and the one that made the facet read 42 parks where
-- the infobox counted 34. Sega ran Okayama Joypolis under four successive
-- names, so its History holds Sega at Position 1 AND at 2, 3 and 4: the park
-- answers the current layer and the former layer both, and the two pins stacked
-- at one point.
reset( {
	{ -- current layer: Position 1
		{ p = 'Okayama Joypolis', k = '[[Japan]]', s = 'defunct', c = '34.66, 133.91' },
		{ p = 'Tokyo Joypolis', k = '[[Japan]]', s = 'operating', c = '35.62, 139.77' },
	},
	{ -- former layer: the earlier spells, same parks, same coordinates
		{ p = 'Okayama Joypolis', k = '[[Japan]]', s = 'defunct', c = '34.66, 133.91' },
		{ p = 'Sega World Sydney', k = '[[Australia]]', s = 'defunct', c = '-33.87, 151.20' },
	},
	{}, {},  -- the travelling layer's two tables
} )
local segaPoints = maps.queryPoints( SPECS.company )
check( 'a park the company runs now AND ran before is one pin, not two',
	#segaPoints == 3, #segaPoints )

local segaByPage = {}
for _, row in ipairs( segaPoints ) do segaByPage[ row.p ] = row end
-- Layer order decides which of the two survives, and every spec puts its
-- current layer first.
check( 'and it is the CURRENT pin that survives -- the company runs it now, '
	.. 'whatever it was called when it ran it before',
	segaByPage[ 'Okayama Joypolis' ].h == nil, segaByPage[ 'Okayama Joypolis' ].h )
check( 'a park it only ran before is still historic',
	segaByPage[ 'Sega World Sydney' ].h == 1 )
check( 'and one it only runs now is still current',
	segaByPage[ 'Tokyo Joypolis' ].h == nil )

print( '\npayload:' )
reset( {
	{ { p = 'Th13teen', k = '[[Alton Towers]]', s = 'Operating', c = '52.9871, -1.8918' } },
	{}, {}, {}, {}, {},
} )
local html = maps.renderData( {}, SPECS.park )
check( 'the placeholder carries both the mount class and the style hook',
	html:find( 'class="cpInfoboxMap cp-imap"', 1, true ) ~= nil, html )
check( 'the payload is hidden', html:find( 'display:none', 1, true ) ~= nil )
check( 'and kept out of search, or CirrusSearch indexes the rows as the page text',
	html:find( 'class="cp-map-data navigation-not-searchable"', 1, true ) ~= nil, html )
local payloadText = html:match( '<div class="cp%-map%-data[^"]*" style="display:none">(.-)</div>' )
check( 'no raw angle bracket survives into the payload -- nowiki did its job',
	payloadText:find( '[<>]' ) == nil, html )
check( 'but the quotes do: " is not wikitext, and escaping it cost the USA page 380 KB',
	payloadText:find( '"p":"Th13teen"', 1, true ) ~= nil, html )

reset( { {}, {}, {}, {}, {}, {} } )
check( 'an empty scope renders nothing at all, not an empty map',
	maps.renderData( {}, SPECS.park ) == '' )

-- The lifecycle axis. It changes no query -- the whole scope is fetched either
-- way and the toggle filters in the browser -- so all the module owes the
-- gadget is the word.
check( 'the default lifecycle is not written into the payload, which rides in '
	.. 'every article that has a map',
	payloadText:find( 'lifecycle', 1, true ) == nil, payloadText )

local function payloadFor( spec )
	reset( {
		{ { p = 'Bagatelle', k = '[[France]]', s = 'operating', c = '50.42, 1.59' } },
		{}, {}, {}, {}, {}, {}, {}, {}, {},
	} )
	local out = maps.renderData( {}, spec )
	return out:match( '<div class="cp%-map%-data[^"]*" style="display:none">(.-)</div>' ) or ''
end

local companyCurrent = {}
for k, v in pairs( SPECS.company ) do companyCurrent[ k ] = v end
companyCurrent.lifecycle = 'current'
check( 'a scope that asks a different question says so in the payload',
	payloadFor( companyCurrent ):find( '"lifecycle":"current"', 1, true ) ~= nil,
	payloadFor( companyCurrent ) )

local companyDefault = {}
for k, v in pairs( SPECS.company ) do companyDefault[ k ] = v end
companyDefault.lifecycle = 'operating'
check( 'naming the default explicitly still writes nothing',
	payloadFor( companyDefault ):find( 'lifecycle', 1, true ) == nil,
	payloadFor( companyDefault ) )

local companyBad = {}
for k, v in pairs( SPECS.company ) do companyBad[ k ] = v end
companyBad.lifecycle = 'Current'
check( 'an unknown lifecycle is rejected rather than emitted -- a typo would '
	.. 'otherwise reach the gadget and silently fall back',
	maps.renderData( {}, companyBad ) == '' )

-- ── renderPoints: the caller-supplied path (Module:Infobox/ride) ───────────
print( '\ncaller-supplied points:' )
reset()
local ridePoints = {
	{ p = 'Cable Car', k = 'Attractiepark Slagharen', t = 'ride', s = 'operating',
	  y = 52.621083, x = 6.565677 },
	{ p = 'Cable Car', k = 'Attractiepark Slagharen', t = 'ride', s = 'operating',
	  y = 52.624721, x = 6.560727 },
}
local rideHtml = maps.renderPoints( ridePoints )
check( 'renderPoints issues no query at all -- the caller already has the points',
	#calls == 0, #calls )
check( 'and emits the same placeholder the Cargo-scoped path does',
	rideHtml:find( 'class="cpInfoboxMap cp-imap"', 1, true ) ~= nil, rideHtml )
check( 'with both points in it',
	select( 2, rideHtml:gsub( '"p":"Cable Car"', '' ) ) == 2, rideHtml )
check( 'no points renders nothing, so renderMap skips the panel',
	maps.renderPoints( {} ) == '' )
check( 'and neither does a non-table', maps.renderPoints( nil ) == '' )

print( '\nerrors:' )
reset()
local ok = pcall( maps.queryPoints, { layers = SPECS.park.layers } )
check( 'a spec with no match is rejected', not ok )
ok = pcall( maps.queryPoints, {
	match = SPECS.park.match,
	layers = { { tables = { { name = 'Roller_Coasters' } }, pastLocation = true, join = historyMatch( true ) } },
} )
check( 'pastLocation and join together are rejected', not ok )
ok = pcall( maps.queryPoints, {
	match = SPECS.park.match,
	layers = { { tables = { { name = 'Nonexistent_Table' } } } },
} )
check( 'an unknown table is rejected rather than queried', not ok )

-- renderData swallows all of that, because a broken map must not take the
-- article's infobox down with it.
reset()
check( 'renderData turns a bad spec into an empty string',
	maps.renderData( {}, { layers = {} } ) == '' )

print( string.format( '\n%d checks, %s', checks,
	fails == 0 and 'ALL PASS' or ( fails .. ' FAILURES' ) ) )
os.exit( fails == 0 and 0 or 1 )
