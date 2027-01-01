-- §7 (verify), offline half: two Module:Infobox/typed instances in one module,
-- storing to two tables from a single #invoke — the product infobox writing its
-- own synthesised base-variant row.
--
-- This proves the LUA half only: that both instances construct, keep their field
-- registries separate, and each reach mw.ext.cargo.store with the right table and
-- payload. Whether Cargo PERSISTS both rows is the on-wiki half of the spike
-- (project2-products/spike/) and cannot be answered here — tenv's cargo.store is
-- a capture stub.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

local Typed = dofile( '../../Infobox/typed.lua' )

--- One #invoke of a product template: the product row, plus the synthesised
--- base-variant row written through a second instance with noDeclare.
local function invoke( args, ns )
	_G.__HARNESS_NS = ns or 0
	_G.__CARGO_ROWS = {}
	_G.__PP_LOG     = {}

	local product = Typed:new( {
		frame = { args = args }, title = 'Spike Product',
		cargo = { table = 'Spike_Parent' },
	} )
	local html = product:renderInfobox( product:renderSection( { title = 'Details', content = {
		product:renderItem( { param = 'name', label = 'Name', cargoField = 'Name' } ),
		product:renderCategories( { label = 'Class', paramBase = 'class', count = 4,
			cargoField = 'Class', suggestedvalues = { 'Body', 'Mat', 'Tube', 'Sled' },
			strictValues = true, suggested = true } ),
	} } ) )

	local variant = Typed:new( {
		frame = { args = args }, title = 'Spike Product',
		cargo = { table = 'Spike_Child', noDeclare = true },
	} )
	-- No render: the synthesised row is stored, never shown. renderInfobox is
	-- still the only thing that flushes, so its output is discarded.
	variant:renderInfobox( variant:renderSection( { title = 'Specifications', content = {
		variant:renderItem( { param = 'height', label = 'Height', cargoField = 'Height' } ),
	} } ) )

	return html, _G.__CARGO_ROWS
end

local ARGS = { name = 'TWISTER', class1 = 'Body', class2 = 'Mat', height = '17.4' }

-- ── both stores land ────────────────────────────────────────────────────────

local html, rows = invoke( ARGS )
check( 'two store calls from one invoke', #rows == 2, #rows )
check( 'first targets the parent table', rows[ 1 ] and rows[ 1 ].table == 'Spike_Parent',
	rows[ 1 ] and rows[ 1 ].table )
check( 'second targets the child table', rows[ 2 ] and rows[ 2 ].table == 'Spike_Child',
	rows[ 2 ] and rows[ 2 ].table )

-- ── the registries stay separate ────────────────────────────────────────────

check( 'product fields stay on the product row',
	rows[ 1 ].data.Name == 'TWISTER' and rows[ 1 ].data.Class == 'Body#Mat',
	rows[ 1 ].data.Class )
check( 'spec fields stay on the variant row', rows[ 2 ].data.Height == '17.4',
	rows[ 2 ].data.Height )
check( 'variant row carries no product field', rows[ 2 ].data.Name == nil )
check( 'product row carries no spec field', rows[ 1 ].data.Height == nil )

-- ── only the parent declares ────────────────────────────────────────────────

_G.__HARNESS_NS = 10
html, rows = invoke( ARGS, 10 )
local declares = 0
for _, s in ipairs( _G.__PP_LOG or {} ) do
	if s:find( '#cargo_declare', 1, true ) then declares = declares + 1 end
end
check( 'exactly one #cargo_declare on the template page', declares == 1, declares )
check( 'the declare is the parent table',
	( _G.__PP_LOG[ 1 ] or '' ):find( '_table=Spike_Parent', 1, true ) ~= nil )
check( 'nothing stores in template namespace', #rows == 0, #rows )

-- ── an empty product still writes its base row ──────────────────────────────

html, rows = invoke( { name = 'Empty Product' } )
check( 'base row is written even with no specs', #rows == 2, #rows )
check( 'empty base row is an empty row, not a missing one',
	rows[ 2 ].table == 'Spike_Child' and rows[ 2 ].data.Height == nil )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
