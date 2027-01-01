-- The HOLDS boundary: Product / Product_Variant are Cargo *list* fields on all
-- three attraction tables since the 2026-10 rebuild (A3), and Water_Slides.Class
-- is one too (design §10.4, §10.6). A list field is virtual, so '=', LIKE,
-- IS NULL and any function wrapping it are not merely fruitless — Cargo rejects
-- the whole query. Every consumer that matches installations against a product
-- must therefore pick its operator from the TABLE, not from the column name.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

package.preload[ 'Module:VariantTally' ] = function()
	return dofile( '../../VariantTally.lua' )
end
package.preload[ 'Module:CargoUtils' ] = function()
	return dofile( '../../CargoUtils.lua' )
end
package.preload[ 'Module:Infobox/typed' ] = function()
	return dofile( '../../Infobox/typed.lua' )
end
package.preload[ 'Module:Infobox/product/common' ] = function()
	return dofile( '../../Infobox/product/common.lua' )
end
package.preload[ 'Module:Hatnote' ] = function()
	return { _hatnote = function( t ) return 'HATNOTE(' .. t .. ')' end }
end
package.preload[ 'Module:Tables' ] = function() return dofile( '../../Tables.lua' ) end
-- The real Module:Maps, so the list-aware match clause is exercised through the
-- caller that builds it rather than only through buildSegments directly.
package.preload[ 'Module:Maps' ] = function() return dofile( '../../Maps.lua' ) end
package.preload[ 'Module:TableUtils' ] = function() return {} end
package.preload[ 'Module:Yesno' ] = function()
	return function( v, default ) if v == nil then return default end return v == 'yes' end
end

local cargoUtils = require( 'Module:CargoUtils' )
local schema     = require( 'Module:ProductSchema' )

-- ── Module:ProductSchema ─────────────────────────────────────────────────────
-- The table-keyed view is DERIVED from CLASSES, so the two cannot drift. These
-- assert that derivation, not the literal answers.

check( 'schema: every class names a product, variant and attraction table',
	( function()
		for class, entry in pairs( schema.CLASSES ) do
			if type( entry.product ) ~= 'string' or type( entry.variant ) ~= 'string'
				or type( entry.attraction ) ~= 'string' then return false, class end
		end
		return true
	end )() )
check( 'schema: productIsList agrees with the class entry, for every class',
	( function()
		for _, entry in pairs( schema.CLASSES ) do
			if schema.productIsList( entry.attraction ) ~= ( entry.productIsList == true ) then
				return false
			end
		end
		return true
	end )() )
check( 'schema: every attraction table is a list since the rebuild',
	schema.productIsList( 'Water_Slides' ) and schema.productIsList( 'Roller_Coasters' )
		and schema.productIsList( 'Rides' ) )
check( 'schema: an unknown table is not a list rather than an error',
	schema.productIsList( 'Amusement_Parks' ) == false )

-- ── The clause builder ───────────────────────────────────────────────────────

local coasterClause = schema.productMatchClause( 'Roller_Coasters', { 'Boomerang (Vekoma product)' } )
local slideClause   = schema.productMatchClause( 'Water_Slides',    { 'Aquatube (Polin Waterparks product)' } )

check( 'coaster Product uses HOLDS LIKE',
	coasterClause:find( 'HOLDS LIKE', 1, true ) ~= nil, coasterClause )
check( 'coaster Product drops COALESCE',
	coasterClause:find( 'COALESCE', 1, true ) == nil, coasterClause )
check( 'water slide Product uses HOLDS LIKE',
	slideClause:find( 'HOLDS LIKE', 1, true ) ~= nil, slideClause )
check( 'water slide Product drops COALESCE — a function cannot wrap a virtual field',
	slideClause:find( 'COALESCE', 1, true ) == nil, slideClause )
check( 'no bare LIKE survives on the list side',
	slideClause:find( '[^S] LIKE' ) == nil, slideClause )
check( 'both link spellings are still asked for',
	slideClause:find( '%[%[Aquatube %(Polin Waterparks product%)%]%]' )
		and slideClause:find( '%[%[Aquatube %(Polin Waterparks product%)|' ), slideClause )
check( 'rides use HOLDS LIKE too',
	schema.productMatchClause( 'Rides', { 'Disk\'O' } ):find( 'HOLDS LIKE', 1, true ) ~= nil )
check( 'empty title list still returns nil',
	schema.productMatchClause( 'Water_Slides', {} ) == nil )
check( 'escaping survives the list path',
	schema.productMatchClause( 'Water_Slides', { '100% Wooden' } ):find( '\\%', 1, true ) ~= nil,
	schema.productMatchClause( 'Water_Slides', { '100% Wooden' } ) )
check( 'an explicit column name is honoured, for a joined query',
	schema.productMatchClause( 'Water_Slides', { 'X' }, 'Water_Slides.Product' )
		:find( 'Water_Slides.Product HOLDS LIKE', 1, true ) ~= nil )

-- ── Module:Maps ──────────────────────────────────────────────────────────────

local maps = dofile( '../../Maps.lua' )

local function segment( isList )
	return maps.buildSegments( {
		match  = { { columns = { 'Product' }, values = { 'TORNADO' }, list = isList } },
		layers = { { tables = { { name = 'Water_Slides' } }, icon = 'Map icon green.png' } },
	} )[ 1 ]
end

check( 'Maps: plain match keeps = and LIKE',
	segment( nil ):find( 'Product = "TORNADO"', 1, true ) ~= nil, segment( nil ) )
check( 'Maps: list match uses HOLDS for the equality alternative',
	segment( true ):find( 'Product HOLDS "TORNADO"', 1, true ) ~= nil, segment( true ) )
check( 'Maps: list match uses HOLDS LIKE for both link alternatives',
	select( 2, segment( true ):gsub( 'HOLDS LIKE', '' ) ) == 2, segment( true ) )
check( 'Maps: no operator Cargo would reject survives a list match',
	segment( true ):find( 'Product =' ) == nil and segment( true ):find( 'Product LIKE' ) == nil,
	segment( true ) )

local okNull = pcall( maps.buildSegments, {
	match  = { { columns = { 'Product' }, isNull = true, list = true } },
	layers = { { tables = { { name = 'Water_Slides' } }, icon = 'i.png' } },
} )
check( 'Maps: isNull + list is refused — a list field has no IS NULL spelling', not okNull )

-- ── The consumers ────────────────────────────────────────────────────────────
-- Each is driven through its real entry point with a recording Cargo mock, so
-- what is asserted is the SQL the live module would send.

local QUERIES
mw.ext.cargo.query = function( tbl, fields, opts )
	table.insert( QUERIES, { table = tbl, where = opts and opts.where or '' } )
	if fields:find( 'COUNT', 1, true ) then return { { N = '3', Count = '3' } } end
	return {}
end

local function whereFor( tbl )
	for _, q in ipairs( QUERIES ) do
		if q.table == tbl and q.where:find( 'Product', 1, true ) then return q.where end
	end
end

-- Module:ProductImage — one clause per table, because a caller may span classes.
QUERIES = {}
local productImage = dofile( '../../ProductImage.lua' )
productImage.forProducts( {
	titles = { 'TORNADO (ProSlide product)' },
	tables = { 'Roller_Coasters', 'Water_Slides' },
} )
check( 'ProductImage: the coaster table is asked with HOLDS LIKE',
	(whereFor( 'Roller_Coasters' ) or ''):find( 'HOLDS LIKE', 1, true ) ~= nil,
	whereFor( 'Roller_Coasters' ) )
check( 'ProductImage: the water slide table is asked with HOLDS LIKE',
	(whereFor( 'Water_Slides' ) or ''):find( 'HOLDS LIKE', 1, true ) ~= nil,
	whereFor( 'Water_Slides' ) )

-- Module:AttractionsByProduct — the installations table on a product page.
mw.title.getCurrentTitle = function()
	return { text = 'TORNADO (ProSlide product)', namespace = 0, id = 4001 }
end
local abp = dofile( '../../AttractionsByProduct.lua' )
for _, case in ipairs( { { 'Coaster', 'Roller_Coasters', true }, { 'Water Slide', 'Water_Slides', true } } ) do
	QUERIES = {}
	_G.__HARNESS_NS = 0
	pcall( abp.render_table, {
		args = { Type = case[ 1 ] },
		extensionTag = function( _, t ) return '<' .. t.name .. '/>' end,
	} )
	local where = whereFor( case[ 2 ] ) or ''
	check( 'AttractionsByProduct: ' .. case[ 2 ] .. ' asks with ' .. ( case[ 3 ] and 'HOLDS LIKE' or 'LIKE' ),
		( where:find( 'HOLDS LIKE', 1, true ) ~= nil ) == case[ 3 ], where )
end

-- Module:Infobox/product/common — "Units on Coasterpedia" on a product page.
local pcommon = require( 'Module:Infobox/product/common' )
for _, case in ipairs( { { 'coaster', 'Roller_Coasters', true }, { 'water slide', 'Water_Slides', true } } ) do
	QUERIES = {}
	local box = require( 'Module:Infobox/typed' ):new( { frame = H.frame and H.frame() or nil } )
	pcall( pcommon.unitsSection, box, case[ 1 ], { 'TORNADO (ProSlide product)' } )
	local where = whereFor( case[ 2 ] )
	check( 'unitCount: ' .. case[ 2 ] .. ' is queried at all', where ~= nil )
	check( 'unitCount: ' .. case[ 2 ] .. ' asks with ' .. ( case[ 3 ] and 'HOLDS LIKE' or 'LIKE' ),
		( ( where or '' ):find( 'HOLDS LIKE', 1, true ) ~= nil ) == case[ 3 ], where )
end

-- Module:ProductsByManufacturer — the manufacturer card grid, per section.
QUERIES = {}
local PBM = dofile( '../../ProductsByManufacturer.lua' )
mw.ext.cargo.query = function( tbl, fields, opts )
	table.insert( QUERIES, { table = tbl, where = opts and opts.where or '' } )
	if tbl:find( 'Products$' ) then
		return { { Page = 'TORNADO (ProSlide product)', Name = 'TORNADO' } }
	end
	return {}
end
local okPBM, errPBM = pcall( PBM.main, {
	args = { manufacturer = 'ProSlide Technology' },
	extensionTag = function( _, t ) return '<' .. t.name .. '/>' end,
} )
check( 'ProductsByManufacturer.main runs', okPBM, errPBM )
for _, case in ipairs( { { 'Roller_Coasters', true }, { 'Water_Slides', true } } ) do
	local where = whereFor( case[ 1 ] )
	check( 'installationCounts: ' .. case[ 1 ] .. ' is queried at all', where ~= nil, where )
	check( 'installationCounts: ' .. case[ 1 ] .. ' asks with ' .. ( case[ 2 ] and 'HOLDS LIKE' or 'LIKE' ),
		( ( where or '' ):find( 'HOLDS LIKE', 1, true ) ~= nil ) == case[ 2 ], where )
end

-- Module:ValueTally — slide classes, as Coasterpedia:Statistics asks for them.
-- Counting members means the helper table, not a guard the virtual field
-- cannot carry.
QUERIES = {}
local LAST_OPTS
mw.ext.cargo.query = function( tbl, fields, opts )
	LAST_OPTS = opts
	table.insert( QUERIES, { table = tbl, where = opts and opts.where or '' } )
	return {}
end
local ValueTally = dofile( '../../ValueTally.lua' )
local wiki = require( 'Module:Scope' ).new()
ValueTally.forScope( wiki, 'Class', { tables = { 'Water_Slides' }, list = true } )
check( 'list column: joins the Class helper table',
	QUERIES[ 1 ] ~= nil and QUERIES[ 1 ].table == 'Water_Slides,Water_Slides__Class',
	QUERIES[ 1 ] and QUERIES[ 1 ].table )
check( 'list column: drops the IS NULL guard the virtual field would reject',
	QUERIES[ 1 ] ~= nil and QUERIES[ 1 ].where:find( 'IS NULL', 1, true ) == nil,
	QUERIES[ 1 ] and QUERIES[ 1 ].where )
check( 'list column: still excludes the empty member',
	QUERIES[ 1 ] ~= nil and QUERIES[ 1 ].where:find( '_value != \'\'', 1, true ) ~= nil,
	QUERIES[ 1 ] and QUERIES[ 1 ].where )
check( 'list column: groups on the member, not the joined string',
	LAST_OPTS ~= nil and LAST_OPTS.groupBy == 'Water_Slides__Class._value',
	LAST_OPTS and LAST_OPTS.groupBy )

-- The counterpart: the same call with `list` unset.
QUERIES = {}
ValueTally.forScope( wiki, 'Category1', { tables = { 'Rides' } } )
check( 'a plain String field keeps the single-table shape',
	QUERIES[ 1 ] ~= nil and QUERIES[ 1 ].table == 'Rides'
		and QUERIES[ 1 ].where:find( 'IS NOT NULL', 1, true ) ~= nil,
	QUERIES[ 1 ] and ( QUERIES[ 1 ].table .. ' / ' .. QUERIES[ 1 ].where ) )

print( '' )
print( ( fail == 0 and '=== ' or '*** ' ) .. 'HOLDS boundary: ' .. pass .. ' passed, ' .. fail .. ' failed ' .. ( fail == 0 and '===' or '***' ) )
os.exit( fail == 0 and 0 or 1 )
