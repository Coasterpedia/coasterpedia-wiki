-- Offline checks for Module:CompanyParks and Module:Navplate/Company.
--
--   cd Modules/CompanyNavplate-harness && lua5.4 run.lua
--
-- Modules load straight from Modules/, so this cannot drift from what deploys.

require( 'env' )
local CP = require( 'Module:CompanyParks' )
local NC = require( 'Module:Navplate/Company' )

local pass, fail = 0, 0
local function t( name, fn )
	local ok, err = pcall( fn )
	if ok then pass = pass + 1 else fail = fail + 1; print( 'FAIL ' .. name .. '\n  ' .. tostring( err ) ) end
end
local function has( s, needle ) return string.find( s, needle, 1, true ) ~= nil end
local function eq( a, b, what ) assert( a == b, ( what or '' ) .. ': got ' .. tostring( a ) .. ', want ' .. tostring( b ) ) end

--------------------------------------------------------------------------------
-- Fixtures: History x Amusement_Parks rows for one company, as getParks reads
--------------------------------------------------------------------------------

local function spell( page, role, pos, park )
	return {
		Page = page, Name = park.Name, Country = park.Country, Status = park.Status or 'Operating',
		Opened = park.Opened, Closed = park.Closed, HistType = role, Spell = tostring( pos ),
	}
end

local MERLIN = {
	spell( 'Alton Towers', 'owner', 1, { Name = 'Alton Towers', Country = 'United Kingdom' } ),
	spell( 'Alton Towers', 'operator', 1, { Name = 'Alton Towers', Country = 'United Kingdom' } ),
	spell( 'Legoland Billund', 'operator', 1, { Name = 'Legoland Billund', Country = '[[Denmark]]' } ),
	spell( 'Gardaland', 'owner', 1, { Name = 'Gardaland', Country = 'Italy', Status = '[[Operating]]' } ),
	-- Sold, then back as operator: present.
	spell( 'Heide Park Resort', 'owner', 2, { Name = 'Heide Park Resort', Country = 'Germany' } ),
	spell( 'Heide Park Resort', 'operator', 1, { Name = 'Heide Park Resort', Country = 'Germany' } ),
	-- Still theirs when it closed: former.
	spell( 'Abenteuer Park Oberhausen', 'owner', 1, { Name = 'Abenteuer Park Oberhausen', Country = 'Germany', Status = 'Defunct', Opened = '2001', Closed = '2004' } ),
	-- Sold on: former.
	spell( 'Sandcastle Waterpark', 'owner', 2, { Name = 'Sandcastle Waterpark', Country = 'United Kingdom' } ),
	-- Two parks sharing a name.
	spell( 'Sea Life (Blackpool)', 'owner', 1, { Name = 'Sea Life', Country = 'United Kingdom', Opened = '1990' } ),
	spell( 'Sea Life (Brighton)', 'owner', 1, { Name = 'Sea Life', Country = 'United Kingdom', Opened = '1872', Closed = '1872' } ),
	spell( 'Eye Ship', 'owner', 1, { Name = 'Eye Ship', Country = 'Ship' } ),
	spell( 'Somewhere', 'owner', 1, { Name = 'Somewhere' } ),
	spell( 'Cancelled Land', 'owner', 1, { Name = 'Cancelled Land', Country = 'Spain', Status = 'Cancelled' } ),
	-- No Name stored: the title without its disambiguator.
	spell( 'Ünterpark (Austria)', 'owner', 1, { Country = 'Austria' } ),
}

--------------------------------------------------------------------------------
-- CompanyParks._shapeParks
--------------------------------------------------------------------------------

local parks = CP._shapeParks( MERLIN )
local byPage = {}
for _, park in ipairs( parks ) do byPage[ park.page ] = park end

t( 'one park per page', function()
	eq( #parks, 12, 'parks' )
end )
t( 'the lowest spell of each role is kept', function()
	eq( byPage[ 'Heide Park Resort' ].roles.owner, 2, 'owner' )
	eq( byPage[ 'Heide Park Resort' ].roles.operator, 1, 'operator' )
end )
t( 'either role in force makes a park current and present', function()
	assert( byPage[ 'Heide Park Resort' ].present )
	assert( byPage[ 'Legoland Billund' ].present )
end )
t( 'a linked status still counts', function()
	assert( byPage[ 'Gardaland' ].present )
end )
t( 'a park that closed while theirs is current but not present', function()
	assert( byPage[ 'Abenteuer Park Oberhausen' ].current )
	assert( not byPage[ 'Abenteuer Park Oberhausen' ].present )
end )
t( 'cancelled is former, as for attractions', function()
	assert( not byPage[ 'Cancelled Land' ].present )
end )
t( 'a park sold on is neither', function()
	assert( not byPage[ 'Sandcastle Waterpark' ].current )
	assert( not byPage[ 'Sandcastle Waterpark' ].present )
end )
t( 'a missing name falls back to the title without its disambiguator', function()
	eq( byPage[ 'Ünterpark (Austria)' ].name, 'Ünterpark', 'name' )
end )
t( 'sorted by folded name', function()
	eq( parks[ 1 ].page, 'Abenteuer Park Oberhausen', 'first' )
	-- Folded, Ü sorts as u: ahead of a Z, where its raw bytes would put it after.
	local withZoo = CP._shapeParks( { MERLIN[ #MERLIN ], spell( 'Zoo', 'owner', 1, { Name = 'Zoo' } ) } )
	eq( withZoo[ 1 ].page, 'Ünterpark (Austria)', 'Ü before Z' )
end )

--------------------------------------------------------------------------------
-- Navplate/Company._plateArgs
--------------------------------------------------------------------------------

local args = NC._plateArgs( 'Merlin Entertainments', parks, true )

local function rowsOf( a )
	local out, n = {}, 1
	while a[ 'header' .. n ] or a[ 'list' .. n ] do
		out[ #out + 1 ] = a[ 'header' .. n ] and ( '# ' .. a[ 'header' .. n ] ) or a[ 'label' .. n ]
		n = n + 1
	end
	return out
end

t( 'title, subtitle and open state', function()
	eq( args.title, '[[Merlin Entertainments|Merlin Entertainments]]', 'title' )
	eq( args.subtitle, 'Owner or operator', 'subtitle' )
	eq( args.open, 'true', 'open' )
	eq( NC._plateArgs( 'X', parks, false ).open, 'false', 'closed' )
end )
t( 'Present then Former, a row per country, ships and no-country last', function()
	local got = table.concat( rowsOf( args ), ' | ' )
	eq( got, '# Present | Austria | Denmark | Germany | Italy | United Kingdom | Ships | Other'
		.. ' | # Former | Germany | Spain | United Kingdom', 'rows' )
end )
t( 'a country row lists its parks alphabetically', function()
	local uk
	for n = 1, 20 do if args[ 'label' .. n ] == 'United Kingdom' then uk = args[ 'list' .. n ]; break end end
	assert( uk:find( 'Alton Towers', 1, true ) < uk:find( 'Sea Life', 1, true ), uk )
	assert( not has( uk, 'Sandcastle' ), 'sold park in Present' )
end )
t( 'shared names show their page title; unique names their name', function()
	local all = {}
	for k, v in pairs( args ) do if k:match( '^list' ) then all[ #all + 1 ] = v end end
	all = table.concat( all )
	assert( has( all, '[[Sea Life (Blackpool)|Sea Life (Blackpool)]]' ), all )
	assert( has( all, '[[Sea Life (Brighton)|Sea Life (Brighton)]]' ), all )
	assert( has( all, '[[Ünterpark (Austria)|Ünterpark]]' ), all )
end )
t( 'a disambiguated company title drops its disambiguator', function()
	eq( NC._plateArgs( 'Plopsa (company)', parks, true ).title, '[[Plopsa (company)|Plopsa]]', 'title' )
end )
t( 'only former parks: Former is the first header', function()
	local a = NC._plateArgs( 'X', { byPage[ 'Sandcastle Waterpark' ], byPage[ 'Abenteuer Park Oberhausen' ] }, false )
	eq( a.header1, 'Former', 'header1' )
	assert( not has( table.concat( rowsOf( a ), '|' ), 'Present' ) )
end )

--------------------------------------------------------------------------------
-- CompanyParks._shapeCompanies
--------------------------------------------------------------------------------

t( 'companies: in force first, plain text skipped, joint spells split, redirects merged', function()
	local resolve = function( title ) return ( { [ 'Merlin' ] = 'Merlin Entertainments' } )[ title ] or title end
	local c = CP._shapeCompanies( {
		{ Name = '[[Tussauds Group]]', HistType = 'owner', Spell = '2' },
		{ Name = 'A local family', HistType = 'owner', Spell = '3' },
		{ Name = '[[Merlin|Merlin]]', HistType = 'operator', Spell = '1' },
		{ Name = '[[Merlin Entertainments]]', HistType = 'owner', Spell = '1' },
		{ Name = '[[Pearson]] / [[Lazard]]', HistType = 'owner', Spell = '4' },
		{ Name = '[[Tussauds Group]]', HistType = 'operator', Spell = '5' },
	}, resolve )
	local pages = {}
	for i, x in ipairs( c ) do pages[ i ] = x.page .. ( x.current and '*' or '' ) end
	eq( table.concat( pages, ', ' ), 'Merlin Entertainments*, Tussauds Group, Lazard, Pearson', 'companies' )
end )
t( 'at the same spell an owner comes before an operator', function()
	local c = CP._shapeCompanies( {
		{ Name = '[[Zed Operating]]', HistType = 'owner', Spell = '1' },
		{ Name = '[[Alpha Operating]]', HistType = 'operator', Spell = '1' },
	} )
	eq( c[ 1 ].page, 'Zed Operating', 'first' )
end )

--------------------------------------------------------------------------------
-- Queries
--------------------------------------------------------------------------------

t( 'getParks: both roles, every title, parks only, main namespace, unlimited', function()
	QUERIES = {}
	CARGO = function( tables )
		if tables == '_pageData' then return { { PageTitle = 'Merlin' } } end
		return MERLIN
	end
	local got = CP.getParks( 'Merlin Entertainments' )
	eq( #got, 12, 'parks' )
	local q = QUERIES[ #QUERIES ]
	eq( q.tables, 'History,Amusement_Parks', 'tables' )
	eq( q.args.join, 'History._pageID = Amusement_Parks._pageID', 'join' )
	eq( q.args.limit, 5000, 'limit' )
	local w = q.args.where
	assert( has( w, '(History.Type = "owner" OR History.Type = "operator")' ), w )
	assert( has( w, '%[[Merlin Entertainments]]%' ) and has( w, '%[[Merlin|%' ), w )
	assert( has( w, 'History.Name = "Merlin"' ), 'bare title match: ' .. w )
	assert( has( w, 'History._pageNamespace = 0' ), w )
end )
t( 'companiesOfPark: no linked names, no redirect query', function()
	QUERIES = {}
	CARGO = function() return { { Name = 'Someone', HistType = 'owner', Spell = '1' } } end
	eq( #CP.companiesOfPark( 42 ), 0, 'companies' )
	eq( #QUERIES, 1, 'queries' )
	assert( has( QUERIES[ 1 ].args.where, '_pageID = 42' ) )
end )

--------------------------------------------------------------------------------
-- Rendering
--------------------------------------------------------------------------------

local function wire()
	QUERIES = {}
	CARGO = function( tables, fields, a )
		if tables == 'History' then
			return {
				{ Name = '[[Merlin Entertainments]]', HistType = 'owner', Spell = '1' },
				{ Name = '[[Tussauds Group]]', HistType = 'owner', Spell = '2' },
			}
		elseif tables == '_pageData' then
			return {}
		elseif tables == 'History,Amusement_Parks' then
			if has( a.where, 'Tussauds' ) then
				-- One park: the page itself. No plate.
				return { spell( 'Alton Towers', 'owner', 2, { Name = 'Alton Towers', Country = 'United Kingdom' } ) }
			end
			return MERLIN
		end
		error( 'unexpected query on ' .. tables )
	end
end

t( 'a park page draws a plate per company with two or more parks', function()
	wire()
	local s = NC._render( 7 )
	local _, plates = s:gsub( 'class="template%-navplate"', '' )
	eq( plates, 1, 'plates' )
	assert( has( s, '<details class="template-navplate" open="true"' ), s:sub( 1, 300 ) )
	assert( has( s, 'Owner or operator' ) )
	assert( has( s, '[[Merlin Entertainments|Merlin Entertainments]]' ) )
	assert( not has( s, 'Tussauds' ) )
	assert( has( s, '<templatestyles src="Module:Navplate/styles.css"/>' ) )
end )
t( 'main: off the main namespace, or unsaved, draws nothing and queries nothing', function()
	wire()
	CURRENT = { text = 'Park footer', id = 5, namespace = 10 }
	eq( NC.main( { args = {} } ), '', 'template ns' )
	CURRENT = { text = 'New park', id = 0, namespace = 0 }
	eq( NC.main( { args = {} } ), '', 'unsaved' )
	eq( #QUERIES, 0, 'queries' )
end )
t( 'main: page= names the park, through a redirect', function()
	wire()
	PAGES[ 'Alton Towers' ] = { text = 'Alton Towers', id = 7, namespace = 0 }
	PAGES[ 'Alton' ] = { text = 'Alton', id = 8, namespace = 0, isRedirect = true, redirectTarget = PAGES[ 'Alton Towers' ] }
	CURRENT = { text = 'Elsewhere', id = 1, namespace = 4 }
	local s = NC.main( { args = { page = ' Alton ' } } )
	assert( has( s, 'template-navplate' ), s )
	assert( has( QUERIES[ 1 ].args.where, '_pageID = 7' ), QUERIES[ 1 ].args.where )
end )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
