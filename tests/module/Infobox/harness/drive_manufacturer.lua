-- Module:Infobox/manufacturer — the per-class counts on a manufacturer page:
-- one section per class holding "In production", "Discontinued" and
-- "Installations", and nothing at all for a class the manufacturer is absent
-- from.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

-- env.lua carries no mw.uri; the module builds the browser link with it.
mw.uri = mw.uri or {}
mw.uri.encode = mw.uri.encode or function( str, enctype )
	if enctype == 'WIKI' then return ( str:gsub( ' ', '_' ) ) end
	return ( str:gsub( '[^%w%-%._~]', function( c )
		if c == ' ' then return '+' end
		return string.format( '%%%02X', string.byte( c ) )
	end ) )
end

package.preload[ 'Module:Infobox/typed' ] = function()
	return dofile( '../../Infobox/typed.lua' )
end
package.preload[ 'Module:Maps' ] = function()
	-- renderData is the live path (Gadget:AtlasMap); render() is the Cargo map
	-- only Module:Maps/Examples still calls. Both return the same marker so a
	-- driver asserting on placement does not care which one ran.
	return { render = function() return 'MAP' end,
	         renderData = function() return 'MAP' end,
	         renderPoints = function() return 'MAP' end }
end
-- The real CargoUtils: the module builds its WHERE clause with
-- buildWikilinkMatchClause and resolves redirects with findAllTitlesForPage,
-- neither of which tenv's stub has.
package.preload[ 'Module:CargoUtils' ] = function()
	return dofile( '../../CargoUtils.lua' )
end

-- ── Cargo mock ───────────────────────────────────────────────────────────────
-- PRODUCTS keys the three product tables with pre-grouped
-- { S = <Status>, N = <count> } rows, which is what `GROUP BY Status` returns.
-- ATTRACTIONS keys the three attraction tables with a single installation count.
local PRODUCTS, ATTRACTIONS, REDIRECTS, QUERIES

local function resetCargo()
	PRODUCTS, ATTRACTIONS, REDIRECTS, QUERIES = {}, {}, nil, {}
end

mw.ext.cargo.query = function( tbl, fields, opts )
	table.insert( QUERIES, { table = tbl, fields = fields, opts = opts } )
	if tbl == '_pageData' then
		local out = {}
		for _, t in ipairs( REDIRECTS or {} ) do table.insert( out, { PageTitle = t } ) end
		return out
	end
	if PRODUCTS[ tbl ] ~= nil then return PRODUCTS[ tbl ] end
	if ATTRACTIONS[ tbl ] ~= nil then
		return { { N = tostring( ATTRACTIONS[ tbl ] ) } }
	end
	return {}
end

local function status( s, n ) return { S = s, N = tostring( n ) } end

local PAGE = { text = 'Vekoma', prefixedText = 'Vekoma', namespace = 0, id = 9001 }
mw.title.getCurrentTitle = function() return PAGE end

local M = dofile( '../../Infobox/manufacturer.lua' )

local function run( args )
	QUERIES = {}
	_G.__HARNESS_NS = PAGE.namespace
	_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
	return M.main( {
		args = args or { name = 'Vekoma', status = 'active' },
		callParserFunction = function() return '' end,
	} )
end

local function whereFor( tbl )
	for _, q in ipairs( QUERIES ) do
		if q.table == tbl then return q.opts and q.opts.where end
	end
end

--- The rendered text of one product section, header included: the window is
--- wide enough for a section's three items and no wider, so a figure from the
--- next section cannot satisfy an assertion about this one.
local function sectionText( html, title )
	local at = html:find( title, 1, true )
	if at == nil then return nil end
	return html:sub( at, at + 700 )
end

-- ── A manufacturer with products in two of the three classes ────────────────

resetCargo()
PRODUCTS.Roller_Coaster_Products = { status( 'in production', 17 ),
	status( 'discontinued', 7 ) }
PRODUCTS.Ride_Products = { status( 'discontinued', 3 ) }
ATTRACTIONS.Roller_Coasters = 365
ATTRACTIONS.Rides = 12

local html = run()

check( 'coaster section is titled for its class',
	html:find( 'Coaster products on Coasterpedia', 1, true ) ~= nil )
check( 'ride section renders on a discontinued-only class',
	html:find( 'Ride products on Coasterpedia', 1, true ) ~= nil )
check( 'a class with no products renders no section',
	html:find( 'Water slide products on Coasterpedia', 1, true ) == nil )

local coaster = sectionText( html, 'Coaster products on Coasterpedia' )
check( 'coaster in-production count', coaster:find( '>17<', 1, true ) ~= nil )
check( 'coaster discontinued count', coaster:find( '>7<', 1, true ) ~= nil )
check( 'all three labels render for the coaster section',
	coaster:find( 'In production', 1, true ) ~= nil
	and coaster:find( 'Discontinued', 1, true ) ~= nil
	and coaster:find( 'Installations', 1, true ) ~= nil )
check( 'coaster installation count',
	coaster:find( '/wiki/Coasters?manufacturer=Vekoma 365]', 1, true ) ~= nil,
	coaster )
check( 'the three counts share one row',
	coaster:find( 'infobox__grid--cols-3', 1, true ) ~= nil, coaster )

local ride = sectionText( html, 'Ride products on Coasterpedia' )
check( 'a zero count renders no row at all',
	ride:find( 'In production', 1, true ) == nil, ride )
check( 'the discontinued row still renders',
	ride:find( 'Discontinued', 1, true ) ~= nil )
check( 'installations are counted per class, not shared',
	ride:find( '/wiki/Rides?manufacturer=Vekoma 12]', 1, true ) ~= nil
	and ride:find( ' 365]', 1, true ) == nil, ride )

check( 'the sections sit above the map',
	html:find( 'Coaster products on Coasterpedia', 1, true )
		< html:find( 'MAP', 1, true ) )

-- The counts are display-only: a Cargo column for them would land in the
-- Manufacturers #cargo_declare and have to be filled on every page.
local stored = {}
for _, r in ipairs( _G.__CARGO_ROWS or {} ) do
	if r.table == 'Manufacturers' then stored = r.data end
end
check( 'the counts are not stored to Cargo',
	stored[ 'In_production' ] == nil and stored[ 'Discontinued' ] == nil )

-- ── Installations ───────────────────────────────────────────────────────────

check( 'installations are read off the attraction table',
	( function()
		for _, q in ipairs( QUERIES ) do
			if q.table == 'Roller_Coasters' then
				return q.fields:find( 'COUNT(DISTINCT _pageID)=N', 1, true ) ~= nil
					and q.opts.groupBy == nil
					and q.opts.where:find( 'Manufacturer', 1, true ) ~= nil
					and q.opts.where:find( '%[[Vekoma]]%', 1, true ) ~= nil
			end
		end
	end )() )

resetCargo()
PRODUCTS.Roller_Coaster_Products = { status( 'in production', 2 ) }
local noUnits = run()
check( 'a product line with no installations shows no installations row',
	sectionText( noUnits, 'Coaster products on Coasterpedia' )
		:find( 'Installations', 1, true ) == nil )

resetCargo()
ATTRACTIONS.Water_Slides = 438
local noProducts = run()
check( 'attractions with no product articles still render their section',
	noProducts:find( 'Water slide products on Coasterpedia', 1, true ) ~= nil )
check( 'and that section carries only the installation count',
	( function()
		local text = sectionText( noProducts, 'Water slide products on Coasterpedia' )
		return text:find( ' 438]', 1, true ) ~= nil
			and text:find( 'In production', 1, true ) == nil
			and text:find( 'Discontinued', 1, true ) == nil
	end )() )

resetCargo()
PRODUCTS.Roller_Coaster_Products = { status( 'in production', 17 ),
	status( 'discontinued', 7 ) }
PRODUCTS.Ride_Products = { status( 'discontinued', 3 ) }
ATTRACTIONS.Roller_Coasters = 365
ATTRACTIONS.Rides = 12
run()

-- ── The browser link ────────────────────────────────────────────────────────

resetCargo()
PRODUCTS.Roller_Coaster_Products = { status( 'in production', 17 ) }
ATTRACTIONS.Roller_Coasters = 365
ATTRACTIONS.Water_Slides = 4
local linked = run()
coaster = sectionText( linked, 'Coaster products on Coasterpedia' )
check( 'the installation count links to its class browser',
	coaster:find( 'https://coasterpedia.net/wiki/Coasters?manufacturer=Vekoma 365]',
		1, true ) ~= nil, coaster )
check( 'the link is a plainlinks external link',
	coaster:find( '<span class="plainlinks">[', 1, true ) ~= nil )
check( 'the browser page title is underscored',
	sectionText( linked, 'Water slide products on Coasterpedia' )
		:find( '/wiki/Water_slides?manufacturer=', 1, true ) ~= nil )
check( 'the product counts are not linked',
	coaster:match( 'In production.-</div></div>' ):find( 'plainlinks', 1, true ) == nil )

resetCargo()
ATTRACTIONS.Roller_Coasters = 3
REDIRECTS = { 'Vekoma', 'Vekoma Rides Manufacturing' }
local aliased = run()
check( 'every title the count matched is repeated in the link',
	sectionText( aliased, 'Coaster products on Coasterpedia' ):find(
		'?manufacturer=Vekoma&manufacturer=Vekoma+Rides+Manufacturing', 1, true )
		~= nil, sectionText( aliased, 'Coaster products on Coasterpedia' ) )

resetCargo()
PRODUCTS.Roller_Coaster_Products = { status( 'in production', 17 ),
	status( 'discontinued', 7 ) }
PRODUCTS.Ride_Products = { status( 'discontinued', 3 ) }
ATTRACTIONS.Roller_Coasters = 365
ATTRACTIONS.Rides = 12
run()

-- ── The WHERE clause ────────────────────────────────────────────────────────

local where = whereFor( 'Roller_Coaster_Products' )
check( 'matches the whole wikilink target',
	where:find( 'Manufacturer', 1, true ) ~= nil
	and where:find( '%[[Vekoma]]%', 1, true ) ~= nil, where )
check( 'matches a piped link too',
	where:find( '%[[Vekoma|%', 1, true ) ~= nil, where )
check( 'main namespace only',
	where:find( '_pageNamespace = 0', 1, true ) ~= nil, where )
check( 'counts distinct pages, grouped by status',
	( function()
		for _, q in ipairs( QUERIES ) do
			if q.table == 'Roller_Coaster_Products' then
				return q.fields:find( 'COUNT(DISTINCT _pageID)=N', 1, true ) ~= nil
					and q.opts.groupBy == 'Status'
			end
		end
	end )() )

-- ── Status folding and the statuses that are not counted ────────────────────

resetCargo()
PRODUCTS.Roller_Coaster_Products = {
	status( 'In production', 4 ), status( 'in production', 6 ),
	status( 'cancelled', 9 ), status( 'Proposed', 2 ),
}
html = run()
coaster = sectionText( html, 'Coaster products on Coasterpedia' )
check( 'status is case-folded and summed', coaster:find( '>10<', 1, true ) ~= nil,
	coaster )
check( 'cancelled and proposed are not counted',
	coaster:find( '>9<', 1, true ) == nil and coaster:find( '>11<', 1, true ) == nil,
	coaster )

-- ── Redirects ───────────────────────────────────────────────────────────────

resetCargo()
REDIRECTS = { 'Vekoma', 'Vekoma Rides Manufacturing' }
PRODUCTS.Roller_Coaster_Products = { status( 'in production', 1 ) }
run()
where = whereFor( 'Roller_Coaster_Products' )
check( 'a redirect to the manufacturer is matched as well',
	where:find( '%[[Vekoma Rides Manufacturing]]%', 1, true ) ~= nil, where )

-- ── An empty manufacturer ───────────────────────────────────────────────────

resetCargo()
html = run()
check( 'no products at all renders no product section',
	html:find( 'on Coasterpedia', 1, true ) == nil )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
