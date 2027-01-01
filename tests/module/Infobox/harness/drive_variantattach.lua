-- §10.7 — the #cargo_attach that keeps the synthesised base-variant row alive
-- across a Recreate data.
--
-- The row is written from the PRODUCT template but the variant table is declared
-- by the VARIANT template, so without an attach Cargo never walks product pages
-- for that table, and the 558 of 911 products with no explicit variant block
-- lose their only row on a rebuild.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

package.preload[ 'Module:Infobox/typed' ] = function() return dofile( '../../Infobox/typed.lua' ) end
package.preload[ 'Module:Maps' ] = function() return { render = function() return 'MAP' end,
	renderData = function() return 'MAP' end,
	renderPoints = function() return 'MAP' end } end
package.preload[ 'Module:CargoUtils' ] = function() return dofile( '../../CargoUtils.lua' ) end
mw.ext.cargo.query = function() return {} end

local common = dofile( '../../Infobox/product/common.lua' )

local CLASSES = {
	{ 'coaster',     'Roller_Coaster_Products',  'Roller_Coaster_Product_Variants' },
	{ 'ride',        'Ride_Products',            'Ride_Product_Variants' },
	{ 'water slide', 'Water_Slide_Products',     'Water_Slide_Product_Variants' },
}

local function declaresFor( class, ns )
	_G.__HARNESS_NS = ns or 10
	_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
	local box = common.makeProduct( { args = {} }, class, true, 'D' )
	box:renderInfobox( '' )
	return table.concat( _G.__PP_LOG or {}, '\n' )
end

for _, c in ipairs( CLASSES ) do
	local class, productTable, variantTable = c[1], c[2], c[3]
	local decl = declaresFor( class )

	check( class .. ': attaches to its variant table',
		decl:find( '{{#cargo_attach:_table=' .. variantTable .. '}}', 1, true ) ~= nil, decl )
	check( class .. ': still declares its own product table',
		decl:find( '_table=' .. productTable, 1, true ) ~= nil )
	check( class .. ': exactly one #cargo_declare on the template page',
		select( 2, decl:gsub( '#cargo_declare', '' ) ) == 1,
		select( 2, decl:gsub( '#cargo_declare', '' ) ) )
	check( class .. ': attaches exactly once',
		select( 2, decl:gsub( '#cargo_attach', '' ) ) == 1,
		select( 2, decl:gsub( '#cargo_attach', '' ) ) )
end

-- An article emits neither: declares and attaches are template-page business.
local art = declaresFor( 'coaster', 0 )
check( 'no attach in article namespace', art:find( 'cargo_attach', 1, true ) == nil, art )
check( 'no declare in article namespace', art:find( 'cargo_declare', 1, true ) == nil, art )

-- templatedata builds the same infobox with cargo off; nothing may leak from it.
_G.__HARNESS_NS = 10
_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
local noCargo = common.makeProduct( { args = {} }, 'ride', false, 'D' )
noCargo:renderInfobox( '' )
check( 'no attach when the instance carries no cargo config',
	table.concat( _G.__PP_LOG or {}, '\n' ):find( 'cargo_attach', 1, true ) == nil )

print( '' )
print( '=== variant-table attach: ' .. pass .. ' passed, ' .. fail .. ' failed ===' )
os.exit( fail == 0 and 0 or 1 )
