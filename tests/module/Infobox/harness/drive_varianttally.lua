-- Module:VariantTally — the variant pairing and the units per variant.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

package.preload[ 'Module:CargoUtils' ] = function()
	return dofile( '../../CargoUtils.lua' )
end

-- Rows keyed by the query's aliases, as Cargo answers.
local ROWS, QUERIES = {}, {}
mw.ext.cargo.query = function( tbl, fields, opts )
	table.insert( QUERIES, { table = tbl, fields = fields, opts = opts } )
	return ROWS[ tbl ] or {}
end

local scope = { filter = function( _, tbl ) return 'SCOPE(' .. tbl .. ')' end }
local TITLES = { 'TORNADO (ProSlide product)', 'TORNADO 60 (ProSlide product)' }

local VT = dofile( '../../VariantTally.lua' )

local function slide( id, status, opened )
	return { _pageID = id, Products = '', Variants = '', Status = status, Opened = opened or '' }
end

-- ── water slides pair through the component table ──────────────────────────

ROWS = {
	Water_Slides = {
		slide( 1, 'Operating', '2004-06-01' ),
		slide( 2, 'operating', '2010-05-01' ),
		slide( 3, 'Defunct', '' ),
		slide( 4, 'Operating', '2001-07-01' ),
		slide( 5, ' Operating ', '' ),
	},
	Water_Slide_Components = {
		{ Id = 1, Variant = '60' }, { Id = 2, Variant = '60' }, { Id = 3, Variant = '45' },
		-- The same product twice on one slide, two sizes.
		{ Id = 4, Variant = '24' }, { Id = 4, Variant = '60' },
		-- Built to the product, no size recorded.
		{ Id = 5, Variant = '' },
	},
}
QUERIES = {}
local t = VT.forProduct( 'Water_Slides', scope, TITLES )
check( 'slides read the component table', QUERIES[ 1 ].table == 'Water_Slide_Components', QUERIES[ 1 ].table )
check( 'components match every title the product answers to',
	QUERIES[ 1 ].opts.where:find( 'TORNADO 60 (ProSlide product)', 1, true ) ~= nil )
check( 'the attraction query takes the scope', QUERIES[ 2 ].opts.where == 'SCOPE(Water_Slides)', QUERIES[ 2 ].opts.where )
check( 'and asks for status and opening', QUERIES[ 2 ].fields:find( 'Status=Status,Opened=Opened', 1, true ) ~= nil )
check( '60 counts three slides', t[ '60' ] and t[ '60' ].total == 3, t[ '60' ] and t[ '60' ].total )
check( 'statuses are lower-cased and trimmed', t[ '60' ].byStatus[ 'operating' ] == 3, t[ '60' ].byStatus[ 'operating' ] )
check( 'first opened is the earliest date', t[ '60' ].firstOpened == '2001-07-01', t[ '60' ].firstOpened )
check( 'a slide built twice counts under both sizes', t[ '24' ] and t[ '24' ].total == 1 )
check( 'a closed slide keeps its status', t[ '45' ].byStatus[ 'defunct' ] == 1 )
check( 'no date leaves first opened unset', t[ '45' ].firstOpened == nil )
check( 'no recorded size counts under the blank key', t[ '' ] and t[ '' ].total == 1 )

-- ── coasters and rides: one product, one variant, or none ──────────────────

ROWS = { Roller_Coasters = {
	{ _pageID = 1, Products = '[[Boomerang (Vekoma product)]]', Variants = 'Standard', Status = 'Operating', Opened = '1984-01-01' },
	{ _pageID = 2, Products = '[[Boomerang (Vekoma product)]]#[[Other]]', Variants = 'Standard', Status = 'Operating', Opened = '' },
	{ _pageID = 3, Products = '[[Boomerang (Vekoma product)]]', Variants = 'A#B', Status = 'Operating', Opened = '' },
	{ _pageID = 4, Products = '[[Boomerang (Vekoma product)]]', Variants = '', Status = 'Defunct', Opened = '' },
} }
QUERIES = {}
t = VT.forProduct( 'Roller_Coasters', scope, { 'Boomerang (Vekoma product)' } )
check( 'coasters never read the component table', #QUERIES == 1 and QUERIES[ 1 ].table == 'Roller_Coasters' )
check( 'one product and one variant pairs', t[ 'Standard' ] and t[ 'Standard' ].total == 1,
	t[ 'Standard' ] and t[ 'Standard' ].total )
check( 'a variant beside two products reads blank, as do two variants and none',
	t[ '' ] and t[ '' ].total == 3, t[ '' ] and t[ '' ].total )
check( 'two variants on one coaster are not split up', t[ 'A' ] == nil )

-- ── byPage keeps AttractionsByProduct's shape ──────────────────────────────

ROWS = {
	Water_Slides = { slide( 1, 'Operating' ), slide( 9, 'Operating' ) },
	Water_Slide_Components = { { Id = 1, Variant = '60' } },
}
local byPage = VT.byPage( 'Water_Slides', scope, TITLES )
check( 'byPage keys every installation in scope', byPage[ '9' ] ~= nil and #byPage[ '9' ] == 0 )
check( 'byPage lists the paired variants', byPage[ '1' ][ 1 ] == '60' )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
