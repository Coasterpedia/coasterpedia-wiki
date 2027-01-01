-- Module:Infobox/ride product and Module:Infobox/water slide product — §3.3, §3.4
-- and the §4.2 spec sets, plus the base-row split each shares with the coaster.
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
-- The real CargoUtils: product/common builds its unit-count WHERE clauses with
-- buildWikilinkMatchClause, which tenv's one-function stub does not have.
package.preload[ 'Module:CargoUtils' ] = function()
	return dofile( '../../CargoUtils.lua' )
end

local VARIANTS = 0
local REDIRECTS
mw.ext.cargo.query = function( tbl, fields )
	-- The page's own redirects, resolved before anything is counted. No rows is
	-- CargoUtils' own fallback: the page answers for itself.
	if tbl == '_pageData' then
		local out = {}
		for _, t in ipairs( REDIRECTS or {} ) do table.insert( out, { PageTitle = t } ) end
		return out
	end
	if fields:find( 'COUNT(*)', 1, true ) and fields:find( '=N', 1, true )
		and not fields:find( 'DISTINCT', 1, true ) then
		return { { N = tostring( VARIANTS ) } }
	end
	return { { N = '0' } }
end

local PAGE = { text = 'P', prefixedText = 'P', namespace = 0, id = 5001 }
mw.title.getCurrentTitle = function() return PAGE end

local RideProduct  = dofile( '../../Infobox/ride product.lua' )
local SlideProduct = dofile( '../../Infobox/water slide product.lua' )

local function run( mod, args, variants, ns, pageID )
	VARIANTS = variants or 0
	PAGE.namespace = ns or 0
	PAGE.id = pageID == nil and 5001 or pageID
	_G.__HARNESS_NS = PAGE.namespace
	_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
	local html = mod.main( { args = args, callParserFunction = function() return '' end } )
	local rows = {}
	for _, r in ipairs( _G.__CARGO_ROWS ) do rows[ r.table ] = r.data end
	return html, rows
end

local function declareOf( mod, args )
	run( mod, args or {}, 0, 10 )
	for _, s in ipairs( _G.__PP_LOG or {} ) do
		if s:find( '#cargo_declare', 1, true ) then return s end
	end
end

-- ── ride (§3.3) ─────────────────────────────────────────────────────────────

local RIDE = {
	name = "Disk'O", status = 'in production', manufacturer = '[[Zamperla]]',
	type = 'Frisbee', restraints1 = 'Lap-bars', restraints2 = 'Over-the-shoulder',
	height = '11', diameter = '13.5', cabins = '2', sweep = '9',
	['riders/train'] = '24', ['riders/hour'] = '600',
}

local html, rows = run( RideProduct, RIDE )
local P = rows.Ride_Products or {}
local V = rows.Ride_Product_Variants or {}

check( 'ride writes to Ride_Products', rows.Ride_Products ~= nil )
check( 'ride writes a base-variant row', rows.Ride_Product_Variants ~= nil )
check( 'ride type is single-valued', P.Type == 'Frisbee', P.Type )
check( 'ride type is linked for display', html:find( '[[Frisbee]]', 1, true ) ~= nil )
check( 'ride restraints are a list', P.Restraints == 'Lap-bars#Over-the-shoulder',
	P.Restraints )
check( 'ride specs land on the variant row',
	V.Diameter == '13.5' and V.Cabins == '2' and V.Sweep == '9', V.Diameter )
check( 'ride specs stay off the product row', P.Diameter == nil and P.Sweep == nil )
check( 'ride has no coaster-only fields', P.Track_Material == nil )
check( 'ride base row is parented', V.Parent_Product == 'P', V.Parent_Product )

local d = declareOf( RideProduct, RIDE )
check( 'ride declares one table', d:find( '_table=Ride_Products', 1, true ) ~= nil )
check( 'ride Type declares as a plain string',
	d:find( 'Type=Wikitext string', 1, true ) ~= nil )
check( 'ride Restraints declares as a list',
	d:find( 'Restraints=List (#) of String', 1, true ) ~= nil )
check( 'ride declares no spec column', d:find( 'Diameter', 1, true ) == nil )

check( 'ride categorises by type', ( function()
	return ( select( 1, run( RideProduct, RIDE ) ) )
		:find( '[[Category:Frisbee products]]', 1, true ) ~= nil
end )() )
check( 'ride with no type takes no type category', ( function()
	local h = run( RideProduct, { name = 'X', status = 'in production' } )
	return h:find( 'products]]', 1, true ) == nil
		or h:find( '[[Category:Products by name]]', 1, true ) ~= nil
end )() )

-- ── water slide (§3.4) ──────────────────────────────────────────────────────

local SLIDE = {
	name = 'TWISTER', status = 'in production', manufacturer = '[[ProSlide]]',
	class1 = 'Body', class2 = 'Mat',
	type1 = 'Bowl', type2 = 'Funnel',
	containment1 = 'Enclosed', containment2 = 'Open',
	slide_material = 'Plastic',
	['riders/tube1'] = '1', ['riders/tube2'] = '2',
	number_of_slides = '2', length = '160', max_weight = '150',
	diff_elevation = '17.4', height = '17.4', diameter = '24',
}

local html2, rows2 = run( SlideProduct, SLIDE )
local SP = rows2.Water_Slide_Products or {}
local SV = rows2.Water_Slide_Product_Variants or {}

check( 'slide writes to Water_Slide_Products', rows2.Water_Slide_Products ~= nil )
check( 'slide writes a base-variant row', rows2.Water_Slide_Product_Variants ~= nil )
check( 'slide class is a capability list', SP.Class == 'Body#Mat', SP.Class )
check( 'slide type is a list', SP.Type == 'Bowl#Funnel', SP.Type )
check( 'slide containment is a list', SP.Containment == 'Enclosed#Open', SP.Containment )
check( 'slide material takes the bare param name', SP.Slide_Material == 'Plastic',
	SP.Slide_Material )
check( 'riders per tube is a list', SP.Riders_Tube == '1#2', SP.Riders_Tube )
check( 'slide type is linked for display', html2:find( '[[Bowl]]', 1, true ) ~= nil )
check( 'slide class is not linked', html2:find( '[[Body]]', 1, true ) == nil )
check( 'slide specs land on the variant row',
	SV.Length == '160' and SV.Max_Weight == '150' and SV.Diff_Elevation == '17.4',
	SV.Length )
check( 'slide specs stay off the product row', SP.Length == nil and SP.Max_Weight == nil )
check( 'slide diameter lands on the variant row', SV.Diameter == '24', SV.Diameter )
check( 'slide diameter writes its metric companion', SV.Diameter_Metric ~= nil, SV.Diameter_Metric )
check( 'slide diameter stays off the product row', SP.Diameter == nil )

local ds = declareOf( SlideProduct, SLIDE )
check( 'slide declares one table',
	ds:find( '_table=Water_Slide_Products', 1, true ) ~= nil )
check( 'slide Class declares as a list',
	ds:find( 'Class=List (#) of String', 1, true ) ~= nil )
check( 'riders per tube declares as an Integer list',
	ds:find( 'Riders_Tube=List (#) of Integer', 1, true ) ~= nil )
check( 'slide declares no spec column', ds:find( 'Max_Weight', 1, true ) == nil )

check( 'an unrecognised class is flagged', ( function()
	local h = run( SlideProduct, { name = 'X', status = 'in production', class1 = 'Banana' } )
	return h:find( 'not a recognised value', 1, true ) ~= nil
end )() )
check( 'an unrecognised type is not flagged', ( function()
	local h = run( SlideProduct, { name = 'X', status = 'in production', type1 = 'Brand New' } )
	return h:find( 'not a recognised value', 1, true ) == nil
end )() )

-- ── images and the status row ───────────────────────────────────────────────
-- The product infoboxes pass explicit content to renderInfobox, so the image,
-- its caption and image2/3 only appear if their handles are placed in the
-- content column. Status is a Details row, not a header pill.

local IMAGED = {
	name = 'TWISTER', status = 'in production',
	image = 'A.jpg', caption = 'A TWISTER at Waterworld',
	image2 = 'B.jpg', image3 = 'C.jpg',
}
local hi, ri = run( SlideProduct, IMAGED )
local RI = ri.Water_Slide_Products or {}

check( 'the main image renders',
	hi:find( '<div class="infobox__image">[[File:A.jpg|400px|alt=', 1, true ) ~= nil )
check( 'the caption renders under it',
	hi:find( '%[%[File:A%.jpg|400px|alt=[^%]]*%]%]</div><div class="infobox__caption">A TWISTER at Waterworld' ) ~= nil )
check( 'image2 and image3 render', hi:find( 'File:B.jpg', 1, true ) ~= nil
	and hi:find( 'File:C.jpg', 1, true ) ~= nil )
check( 'images sit above the header',
	hi:find( 'infobox__image', 1, true ) < hi:find( 'infobox__header', 1, true ) )
check( 'the images still store',
	RI.Image == 'A.jpg' and RI.Image2 == 'B.jpg' and RI.Image3 == 'C.jpg', RI.Image )
check( 'the caption still stores', RI.Caption == 'A TWISTER at Waterworld', RI.Caption )
check( 'a caption without an image renders nothing', ( function()
	local h = run( SlideProduct, { name = 'X', status = 'in production', caption = 'Orphan' } )
	return h:find( 'infobox__caption', 1, true ) == nil
end )() )

check( 'status is a Details row', hi:find(
	'<div class="infobox__label">Status</div><div class="infobox__data">STATUS(in production)',
	1, true ) ~= nil )
check( 'status is no longer a header pill', hi:find( 'PILL(', 1, true ) == nil )
check( 'status still stores', RI.Status == 'in production', RI.Status )
check( 'status is still strict', ( function()
	local h = run( SlideProduct, { name = 'X', status = 'retired' } )
	return h:find( 'not a recognised value', 1, true ) ~= nil
end )() )
check( 'status is still required', ( function()
	local h = run( SlideProduct, { name = 'X' } )
	return h:find( '|status= is required', 1, true ) ~= nil
end )() )

-- ── §4.3 three states, both classes ─────────────────────────────────────────

for _, case in ipairs( { { 'ride', RideProduct, RIDE, 'Ride_Products' },
		{ 'water slide', SlideProduct, SLIDE, 'Water_Slide_Products' } } ) do
	local label, mod, args, tbl = case[ 1 ], case[ 2 ], case[ 3 ], case[ 4 ]
	local h0, r0 = run( mod, args, 0 )
	check( label .. ': no variants renders the spec section',
		h0:find( 'Specifications', 1, true ) ~= nil )
	check( label .. ': variant count is stored', r0[ tbl ].Variant_Count == '0',
		r0[ tbl ].Variant_Count )

	local h3, r3 = run( mod, args, 3 )
	check( label .. ': named variants hide the spec section',
		h3:find( 'Specifications', 1, true ) == nil )
	check( label .. ': named variants still store the base spec',
		r3[ tbl:gsub( 'Products', 'Product_Variants' ) ] ~= nil )
	check( label .. ': leftover base spec is flagged',
		h3:find( 'base spec and named variants', 1, true ) ~= nil )

	local hU = run( mod, args, 0, 0, 0 )
	check( label .. ': unsaved page says so',
		hU:find( 'Variant details appear once the page is saved.', 1, true ) ~= nil )
end

-- ── the base rows fit the variant tables ────────────────────────────────────

local Variant = dofile( '../../Infobox/product variant.lua' )
for _, case in ipairs( {
		{ 'ride', Variant.ride, 'Ride_Product_Variants', V },
		{ 'water slide', Variant.waterslide, 'Water_Slide_Product_Variants', SV } } ) do
	local label, fn, tbl, baseRow = case[ 1 ], case[ 2 ], case[ 3 ], case[ 4 ]
	PAGE.namespace = 10
	_G.__HARNESS_NS = 10
	_G.__PP_LOG = {}
	fn( { args = {} } )
	local declare
	for _, s in ipairs( _G.__PP_LOG ) do
		if s:find( '_table=' .. tbl, 1, true ) then declare = s end
	end
	local missing = {}
	for field in pairs( baseRow ) do
		if not declare:find( '|' .. field .. '=', 1, true ) then
			table.insert( missing, field )
		end
	end
	table.sort( missing )
	check( label .. ': every base-row field exists in the variant declare',
		#missing == 0, table.concat( missing, ', ' ) )
end

-- ── TemplateData ────────────────────────────────────────────────────────────

PAGE.namespace = 10
_G.__HARNESS_NS = 10
local td = RideProduct.templatedata( { args = {},
	extensionTag = function( _, t ) return t.content end } )
check( 'ride templatedata carries product and spec params',
	td:find( '"type"', 1, true ) and td:find( '"restraints3"', 1, true )
	and td:find( '"sweep"', 1, true ) and td:find( '"cabins"', 1, true ) )
check( 'ride templatedata has no type slots', td:find( '"type1"', 1, true ) == nil )

td = SlideProduct.templatedata( { args = {},
	extensionTag = function( _, t ) return t.content end } )
check( 'slide templatedata carries the slot params',
	td:find( '"class4"', 1, true ) and td:find( '"type6"', 1, true )
	and td:find( '"riders/tube3"', 1, true ) )
check( 'slide templatedata carries the bare-name aliases',
	td:find( '"class"', 1, true ) and td:find( '"riders/tube"', 1, true ) )
check( 'slide templatedata carries its spec params',
	td:find( '"max_weight_per_tube"', 1, true ) and td:find( '"diff_elevation"', 1, true ) )

-- ── uncertain dates (A9) on the product tables ──────────────────────────────

local STATE = require( 'Module:SchemaState' )._STATE
local CoasterProduct = dofile( '../../Infobox/coaster product.lua' )
local DATED = { name = 'Dated', status = 'discontinued', manufacturer = '[[Zamperla]]',
	introduced = '1989 or earlier', discontinued = 'c. 2004' }
for _, c in ipairs( {
	{ CoasterProduct, 'Roller_Coaster_Products', 'Roller_Coaster_Product_Variants' },
	{ RideProduct, 'Ride_Products', 'Ride_Product_Variants' },
	{ SlideProduct, 'Water_Slide_Products', 'Water_Slide_Product_Variants' },
} ) do
	local mod, tbl, vtbl = c[1], c[2], c[3]
	local saved = STATE[ tbl ]
	STATE[ tbl ] = 'old'
	local _, rows = run( mod, DATED )
	check( tbl .. ' old: no EDTF stored', rows[ tbl ].Introduced_EDTF == nil, rows[ tbl ].Introduced_EDTF )
	check( tbl .. ' old: Introduced_EDTF not declared',
		not declareOf( mod, DATED ):find( 'Introduced_EDTF', 1, true ) )

	STATE[ tbl ] = 'building'
	_, rows = run( mod, DATED )
	local r = rows[ tbl ]
	check( tbl .. ' building: Introduced stays empty', r.Introduced == nil, r.Introduced )
	check( tbl .. ' building: Introduced_EDTF', r.Introduced_EDTF == '[..1989]', r.Introduced_EDTF )
	check( tbl .. ' building: Introduced_Earliest open', r.Introduced_Earliest == nil, r.Introduced_Earliest )
	check( tbl .. ' building: Introduced_Latest', r.Introduced_Latest == '1989-12-31', r.Introduced_Latest )
	check( tbl .. ' building: Discontinued_EDTF', r.Discontinued_EDTF == '2004~', r.Discontinued_EDTF )
	check( tbl .. ' building: Discontinued bounds',
		r.Discontinued_Earliest == '2004-01-01' and r.Discontinued_Latest == '2004-12-31', r.Discontinued_Latest )
	check( tbl .. ' building: base variant row gains nothing',
		rows[ vtbl ] == nil or rows[ vtbl ].Introduced_EDTF == nil )
	local decl = declareOf( mod, DATED )
	check( tbl .. ' building: Introduced_EDTF declared String',
		decl:find( 'Introduced_EDTF=String', 1, true ) ~= nil, decl )
	check( tbl .. ' building: Discontinued_Earliest declared Date',
		decl:find( 'Discontinued_Earliest=Date', 1, true ) ~= nil )

	STATE[ tbl ] = 'live'
	_, rows = run( mod, { name = 'Exact', introduced = '4 May 1996' } )
	r = rows[ tbl ]
	check( tbl .. ' live: exact date in both', r.Introduced == '1996-05-04'
		and r.Introduced_EDTF == '1996-05-04' and r.Introduced_Earliest == '1996-05-04', r.Introduced_EDTF )
	STATE[ tbl ] = saved
end

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
