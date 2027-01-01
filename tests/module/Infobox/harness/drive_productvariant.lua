-- Module:Infobox/product variant — one module, three classes, three tables.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

package.preload[ 'Module:Infobox/typed' ] = function()
	return dofile( '../../Infobox/typed.lua' )
end
package.preload[ 'Module:Infobox/product/common' ] = function()
	return dofile( '../../Infobox/product/common.lua' )
end
package.preload[ 'Module:Maps' ] = function()
	-- renderData is the live path (Gadget:AtlasMap); render() is the Cargo map
	-- only Module:Maps/Examples still calls. Both return the same marker so a
	-- driver asserting on placement does not care which one ran.
	return { render = function() return 'MAP' end,
	         renderData = function() return 'MAP' end,
	         renderPoints = function() return 'MAP' end }
end

local PRODUCT_ROWS = 1
mw.ext.cargo.query = function() return { { N = tostring( PRODUCT_ROWS ) } } end

local PAGE = { text = "Disk'O (Zamperla product)",
	prefixedText = "Disk'O (Zamperla product)", namespace = 0, id = 9001 }
mw.title.getCurrentTitle = function() return PAGE end

local V = dofile( '../../Infobox/product variant.lua' )

local function run( fn, args, ns, pageID, productRows )
	PAGE.namespace = ns or 0
	PAGE.id = pageID == nil and 9001 or pageID
	PRODUCT_ROWS = productRows == nil and 1 or productRows
	_G.__HARNESS_NS = PAGE.namespace
	_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
	local html = fn( { args = args } )
	return html, _G.__CARGO_ROWS[ 1 ]
end

-- ── uncertain dates (A9) ────────────────────────────────────────────────────

local STATE = require( 'Module:SchemaState' )._STATE
local DATED = { name = 'Dated', introduced = '1989 or earlier', discontinued = 'c. 2004' }
for _, c in ipairs( {
	{ V.coaster, 'Roller_Coaster_Product_Variants' },
	{ V.ride, 'Ride_Product_Variants' },
	{ V.waterslide, 'Water_Slide_Product_Variants' },
} ) do
	local fn, tbl = c[1], c[2]
	STATE[ tbl ] = 'old'
	local _, r = run( fn, DATED )
	check( tbl .. ' old: no EDTF stored', r.data.Introduced_EDTF == nil, r.data.Introduced_EDTF )
	run( fn, DATED, 10 )
	check( tbl .. ' old: Introduced_EDTF not declared',
		H.declaredType( 'Introduced_EDTF' ) == nil, H.declaredType( 'Introduced_EDTF' ) )

	STATE[ tbl ] = 'building'
	_, r = run( fn, DATED )
	check( tbl .. ' building: Introduced stays empty', r.data.Introduced == nil, r.data.Introduced )
	check( tbl .. ' building: Introduced_EDTF', r.data.Introduced_EDTF == '[..1989]', r.data.Introduced_EDTF )
	check( tbl .. ' building: Introduced_Latest', r.data.Introduced_Latest == '1989-12-31', r.data.Introduced_Latest )
	check( tbl .. ' building: Discontinued_EDTF', r.data.Discontinued_EDTF == '2004~', r.data.Discontinued_EDTF )
	run( fn, DATED, 10 )
	check( tbl .. ' building: Introduced_EDTF declared String',
		H.declaredType( 'Introduced_EDTF' ) == 'String', H.declaredType( 'Introduced_EDTF' ) )
	check( tbl .. ' building: Discontinued_Earliest declared Date',
		H.declaredType( 'Discontinued_Earliest' ) == 'Date', H.declaredType( 'Discontinued_Earliest' ) )
	STATE[ tbl ] = 'old'
end

-- ── discontinued before introduced ───────────────────────────────────────────

do
	local h = run( V.coaster, { name = 'Order', introduced = '2005', discontinued = '2001' } )
	check( 'variant: discontinued before introduced is raised',
		h:find( 'The discontinued date (2001) is before the introduction date (2005).', 1, true ) ~= nil )
	check( 'variant: and categorised', h:find( 'Pages with infobox dates out of order', 1, true ) ~= nil )
	h = run( V.ride, { name = 'Fine', introduced = '1990s', discontinued = '1995' } )
	check( 'variant: a range that may be in order is left alone',
		h:find( 'is before the introduction date', 1, true ) == nil )
end

-- ── coaster ─────────────────────────────────────────────────────────────────

local html, row = run( V.coaster, {
	name = 'Boomerang', group = 'Standard', height = '35', track_length = '284',
	speed = '47', track_inversions = '3', rider_inversions = '6',
	['riders/train'] = '28', ['riders/hour'] = '760',
	['g-force'] = '5.2',
} )
check( 'coaster writes to its own variant table',
	row and row.table == 'Roller_Coaster_Product_Variants', row and row.table )
check( 'name stores as Variant_Name', row.data.Variant_Name == 'Boomerang',
	row.data.Variant_Name )
check( 'group stores as Variant_Group (Group is an SQL keyword)',
	row.data.Variant_Group == 'Standard', row.data.Variant_Group )
check( 'no field is named Group', row.data.Group == nil )
check( 'shared spec fields land', row.data.Height == '35' and row.data.Riders_Hour == '760',
	row.data.Height )
check( 'class-specific spec fields land',
	row.data.Track_Length == '284' and row.data.GForce == '5.2', row.data.Track_Length )
check( 'Parent_Product is derived',
	row.data.Parent_Product == "Disk'O (Zamperla product)", row.data.Parent_Product )
check( 'metric companions are written', row.data.Height_Metric ~= nil )

-- ── ride and water slide ────────────────────────────────────────────────────

local _, rideRow = run( V.ride, { name = "Mega Disk'O (40)",
	['riders/train'] = '40', diameter = '13.5', cabins = '2', sweep = '9' } )
check( 'ride writes to its own table', rideRow.table == 'Ride_Product_Variants',
	rideRow.table )
check( 'ride keeps its own fields',
	rideRow.data.Cabins == '2' and rideRow.data.Sweep == '9' and rideRow.data.Diameter == '13.5' )
check( 'ride has no coaster fields', rideRow.data.Track_Length == nil )

local _, slideRow = run( V.waterslide, { name = 'TWISTER 17.4',
	number_of_slides = '2', length = '160', max_weight = '150', diff_elevation = '17.4' } )
check( 'water slide writes to its own table',
	slideRow.table == 'Water_Slide_Product_Variants', slideRow.table )
check( 'water slide keeps its own fields',
	slideRow.data.Number_Of_Slides == '2' and slideRow.data.Max_Weight == '150'
		and slideRow.data.Diff_Elevation == '17.4' )
check( 'water slide has no ride fields', slideRow.data.Cabins == nil )

local _, bowlRow = run( V.waterslide, { name = '60', diameter = '60', units = 'imperial' } )
check( 'water slide stores a diameter', bowlRow.data.Diameter == '60', bowlRow.data.Diameter )
-- The harness's UnitConverter is a stub, so only that the companion is written.
check( 'and its metric companion', bowlRow.data.Diameter_Metric ~= nil, bowlRow.data.Diameter_Metric )

-- ── the collapsed title (§6.1) ──────────────────────────────────────────────

--- The collapsed card's title, not the expanded body.
local function titleOf( h ) return h:match( 'infobox__data">(.-)</div>' ) or '' end

html = run( V.coaster, { name = 'Mega', height = '35', speed = '47' } )
check( 'the card title is the name', titleOf( html ) == 'Mega', titleOf( html ) )
check( 'the title carries no spec summary',
	titleOf( html ):find( '35', 1, true ) == nil )
check( 'the specs still render inside the card',
	html:find( '35', 1, true ) ~= nil )

html = run( V.coaster, { height = '35' } )
check( 'unnamed variant titles as the base configuration',
	titleOf( html ) == 'Base configuration', titleOf( html ) )

-- ── §6.3 orphan tracking ────────────────────────────────────────────────────

html = run( V.coaster, { name = 'Stray' }, 0, 9001, 0 )
check( 'variant on a page with no product row is flagged',
	html:find( 'no product infobox', 1, true ) ~= nil )
html = run( V.coaster, { name = 'Fine' }, 0, 9001, 1 )
check( 'variant on a product page is not flagged',
	html:find( 'no product infobox', 1, true ) == nil )
html = run( V.coaster, { name = 'Preview' }, 0, 0, 0 )
check( 'unsaved page is never flagged',
	html:find( 'no product infobox', 1, true ) == nil )

-- ── declares (§2) ───────────────────────────────────────────────────────────

local function declareOf( fn )
	run( fn, {}, 10 )
	for _, s in ipairs( _G.__PP_LOG or {} ) do
		if s:find( '#cargo_declare', 1, true ) then return s end
	end
end

local d = declareOf( V.coaster )
check( 'coaster declares its table',
	d and d:find( '_table=Roller_Coaster_Product_Variants', 1, true ) ~= nil )
check( 'declare carries Variant_Name', d:find( 'Variant_Name=', 1, true ) ~= nil )
check( 'declare carries Parent_Product as a Page',
	d:find( 'Parent_Product=Page', 1, true ) ~= nil )
check( 'declare has no Ordering column', d:find( 'Ordering', 1, true ) == nil )
check( 'ride declares its own table',
	declareOf( V.ride ):find( '_table=Ride_Product_Variants', 1, true ) ~= nil )
check( 'water slide declares its own table',
	declareOf( V.waterslide ):find( '_table=Water_Slide_Product_Variants', 1, true ) ~= nil )

-- Cargo rejects the WHOLE declaration if any field name is an SQL keyword, and
-- the table then silently never registers. Group cost a debugging round.
local SQL_KEYWORDS = {
	group = true, order = true, table = true, key = true, index = true,
	['when'] = true, ['where'] = true, ['select'] = true, ['from'] = true,
	['default'] = true, ['range'] = true, ['rank'] = true, ['system'] = true,
	['int'] = true, ['float'] = true, ['double'] = true, ['add'] = true,
	['to'] = true, ['by'] = true, ['as'] = true, ['is'] = true, ['in'] = true,
}
local function keywordFields( declare )
	local bad = {}
	for field in declare:gmatch( '|([%w_]+)=' ) do
		if SQL_KEYWORDS[ field:lower() ] then table.insert( bad, field ) end
	end
	return table.concat( bad, ', ' )
end
for _, case in ipairs( { { 'coaster', V.coaster }, { 'ride', V.ride },
		{ 'water slide', V.waterslide } } ) do
	local bad = keywordFields( declareOf( case[ 2 ] ) )
	check( case[ 1 ] .. ' declares no SQL keyword as a field', bad == '', bad )
end

-- The declare's own output has to reach the page, or a rejected declaration is
-- invisible: no table, no error, nothing to act on.
run( V.coaster, {}, 10 )
check( 'declare output is surfaced on the template page',
	( select( 1, run( V.coaster, {}, 10 ) ) ):find( 'PP:{{#cargo_declare', 1, true ) ~= nil )

-- ── TemplateData ────────────────────────────────────────────────────────────

_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
local td = V.coaster_templatedata( { args = {},
	extensionTag = function( _, t ) return t.content end } )
local function hasParam( p ) return td:find( '"' .. p .. '"', 1, true ) ~= nil end
check( 'templatedata carries the shared params',
	hasParam( 'name' ) and hasParam( 'group' ) and hasParam( 'dimension2' ) )
check( 'templatedata carries the coaster params',
	hasParam( 'g-force' ) and hasParam( 'riders/train' )
	and hasParam( 'track_length' ) and hasParam( 'track_inversions' )
	and hasParam( 'rider_inversions' ) )
check( 'templatedata stores nothing', #_G.__CARGO_ROWS == 0 )
check( 'templatedata declares nothing', ( function()
	for _, s in ipairs( _G.__PP_LOG or {} ) do
		if s:find( '#cargo_declare', 1, true ) then return false end
	end
	return true
end )() )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
