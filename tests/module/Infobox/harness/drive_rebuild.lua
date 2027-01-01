-- The 2026-10 attraction-table rebuild (migration/rebuild-2026-10.md), as it
-- stands contracted: every table live, so the infoboxes store and declare the
-- new schema with no switch, and a coaster's type slots hold types only.
local H = require( 'henv' )
package.preload[ 'Module:Common' ] = function() return dofile( '../../Common.lua' ) end

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got ~= nil and ('  got: ' .. tostring( got )) or '' ) ) end
end

package.preload[ 'Module:Infobox/typed' ]  = function() return dofile( '../../Infobox/typed.lua' ) end
package.preload[ 'Module:Infobox/common' ] = function() return dofile( '../../Infobox/common.lua' ) end
package.preload[ 'Module:Maps' ]           = function() return { render = function() return 'MAP' end,
	renderData = function() return 'MAP' end, renderPoints = function() return 'MAP' end } end
package.preload[ 'Module:Country handler' ] = function()
	return { country = function( c ) return tostring( c ) end,
		_main = function() return 'CH' end, main = function() return 'CH' end }
end
package.preload[ 'Module:ImageGallery' ] = function()
	return setmetatable( {}, { __index = function() return function() return '' end end } )
end
package.preload[ 'Module:Infobox/tiered' ] = function() return dofile( 'Module_Infobox_tiered.lua' ) end
mw.ext.cargo.query = function() return {} end

local PAGE = { text = 'Test Coaster', prefixedText = 'Test Coaster', namespace = 0, id = 1,
	-- Read by common.setCoordGap, the Add coordinates slot on a live ride with none.
	fullUrl = function( self, query ) return '//coasterpedia.net/index.php?title=' .. self.prefixedText .. '&' .. query end }
mw.title.getCurrentTitle = function() return PAGE end

--- Render one infobox; ns 0 stores, ns 10 declares.
local function run( module, args, ns )
	_G.__HARNESS_NS = ns or 0
	PAGE.namespace = ns or 0
	_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
	local M = dofile( '../../Infobox/' .. module .. '.lua' )
	local html = M.main( { args = args,
		-- Transcluded from some other page, so multitrack's own declaration stays out.
		getParent = function() return { getTitle = function() return 'Some other page' end } end,
		callParserFunction = function() return '' end,
		preprocess = function( _, s ) return s end } )
	local main
	for _, r in ipairs( _G.__CARGO_ROWS ) do
		if r.table ~= 'History' then main = r.data end
	end
	return html, main or {}
end

local COASTER = {
	units = 'metric', name = 'Test Coaster', status = 'operating',
	park = 'Travelling', owner = '[[Joe Showman]]', country = 'UK',
	category1 = 'Spinning', category2 = 'Kiddie',
	product = '[[Wild Mouse (Maurer product)|Wild Mouse]] / [[Spinning Coaster (Maurer product)|Spinner]]',
	product_variant = 'Standard',
	restraints = 'Lap-bars', restraints2 = 'Over-the-shoulder',
	track_material = 'Steel', support_material = 'Wooden',
}

-- ── coasters ────────────────────────────────────────────────────────────────
local html, row = run( 'coaster', COASTER, 0 )
check( 'travelling, from Module:Travelling', row.LocationKind == 'travelling', row.LocationKind )
check( 'not on loan', row.OnLoan == '0', row.OnLoan )
check( 'Product one member per link',
	row.Product == '[[Wild Mouse (Maurer product)|Wild Mouse]]#[[Spinning Coaster (Maurer product)|Spinner]]', row.Product )
check( 'both restraints, as a list', row.Restraints == 'Lap-bars#Over-the-shoulder', row.Restraints )
check( 'track and support materials', row.Track_Material == 'Steel' and row.Support_Material == 'Wooden',
	tostring( row.Track_Material ) .. '/' .. tostring( row.Support_Material ) )
check( 'types from category1 on', row.Category1 == 'Spinning' and row.Category2 == 'Kiddie',
	tostring( row.Category1 ) .. '/' .. tostring( row.Category2 ) )
check( 'material category from the track', html:find( '[[Category:Steel roller coasters]]', 1, true ) ~= nil )
check( 'a type category from category1', html:find( '[[Category:Spinning roller coasters]]', 1, true ) ~= nil )
check( 'every type is a pill', html:find( '[[Spinning]]', 1, true ) ~= nil and html:find( '[[Kiddie]]', 1, true ) ~= nil )
check( 'no Material row', html:find( '>Material<', 1, true ) == nil )
run( 'coaster', COASTER, 10 )
check( 'LocationKind declared', H.declaredType( 'LocationKind' ) == 'String', H.declaredType( 'LocationKind' ) )
check( 'OnLoan declared', H.declaredType( 'OnLoan' ) == 'Boolean', H.declaredType( 'OnLoan' ) )
check( 'Product a list of wikitext', H.declaredType( 'Product' ) == 'List (#) of Wikitext string', H.declaredType( 'Product' ) )
check( 'Product_Variant a list', H.declaredType( 'Product_Variant' ) == 'List (#) of String', H.declaredType( 'Product_Variant' ) )
check( 'Restraints a list', H.declaredType( 'Restraints' ) == 'List (#) of String', H.declaredType( 'Restraints' ) )
check( 'Track_Material declared', H.declaredType( 'Track_Material' ) == 'String', H.declaredType( 'Track_Material' ) )
check( 'all six type slots declared', H.declaredType( 'Category6' ) == 'Wikitext string', H.declaredType( 'Category6' ) )

-- The old shape: material in category1, a type after it. The material is left
-- out of the types and raised, and the types close up.
html, row = run( 'coaster', { units = 'metric', name = 'Old Shape', status = 'operating',
	park = '[[Some Park]]', country = 'UK', category1 = 'Steel', category2 = 'Inverted',
	track_material = 'Steel' }, 0 )
check( 'old shape: the type moves up to Category1', row.Category1 == 'Inverted', row.Category1 )
check( 'old shape: and Category2 is empty', row.Category2 == nil, row.Category2 )
check( 'old shape: raised as a data issue', html:find( 'is a material, not a type', 1, true ) ~= nil )
check( 'old shape: no category named after the material twice',
	select( 2, html:gsub( '%[%[Category:Steel roller coasters%]%]', '' ) ) == 1 )
check( 'old shape: no Steel pill', html:find( '[[Steel]]', 1, true ) == nil )

-- No track material: tracked, not guessed.
html, row = run( 'coaster', { units = 'metric', name = 'Bare', status = 'operating',
	park = '[[Some Park]]', country = 'UK' }, 0 )
check( 'no track material is tracked',
	html:find( '[[Category:roller coasters with no track material in the infobox]]', 1, true ) ~= nil )
check( 'and no type is not', html:find( 'no category in the infobox', 1, true ) == nil )
html = run( 'coaster', { units = 'metric', name = 'Alpine', status = 'operating', class = 'alpine',
	park = '[[Some Park]]', country = 'UK', track_material = 'Other' }, 0 )
check( 'Other names no category', html:find( 'Other alpine coasters', 1, true ) == nil )

-- On loan: a linked park with an owner (DR-006 rule 3).
html, row = run( 'coaster', { units = 'metric', name = 'Loaner', status = 'operating',
	park = '[[Some Park]]', owner = '[[Joe Showman]]', country = 'UK' }, 0 )
check( 'a linked park with an owner is park, on loan',
	row.LocationKind == 'park' and row.OnLoan == '1', tostring( row.LocationKind ) .. '/' .. tostring( row.OnLoan ) )

-- A value outside the allowed list is a data issue, not a silent store.
html, row = run( 'coaster', { units = 'metric', name = 'Odd', status = 'operating',
	park = '[[Some Park]]', country = 'UK', track_material = 'Bamboo' }, 0 )
check( 'an unknown material is reported', html:find( 'Bamboo', 1, true ) ~= nil and html:find( 'not a recognised value', 1, true ) ~= nil )

-- ── rides ───────────────────────────────────────────────────────────────────
local RIDE = { units = 'metric', name = 'Test Ride', status = 'operating',
	park = '[[Some Park]]', country = 'UK', category1 = 'Waltzer',
	restraints = 'Lap-bars', product = '[[Waltzer (Maxwell product)|Waltzer]]' }
html, row = run( 'ride', RIDE, 0 )
check( 'ride: LocationKind park', row.LocationKind == 'park', row.LocationKind )
check( 'ride: one product is a one-member list', row.Product == '[[Waltzer (Maxwell product)|Waltzer]]', row.Product )
check( 'ride: Category1 is its type, untouched', row.Category1 == 'Waltzer', row.Category1 )
run( 'ride', RIDE, 10 )
check( 'ride: Restraints a list', H.declaredType( 'Restraints' ) == 'List (#) of String', H.declaredType( 'Restraints' ) )

-- A4 / A8: integer count and metric diameter, rides.
local RIDE2 = { units = 'imperial', name = 'Wheel', status = 'operating',
	park = '[[Some Park]]', country = 'USA', category1 = 'Ferris Wheel',
	number_of_rides = '2', diameter = '100' }
html, row = run( 'ride', RIDE2, 0 )
check( 'ride: Number_Of_Rides an integer', row.Number_Of_Rides == '2', row.Number_Of_Rides )
-- The harness stubs conversion as '<value>-><target>'; what matters is that
-- the entered value reached the metric column through the converter.
check( 'ride: Diameter_Metric through the converter', row.Diameter_Metric == '100->meters', row.Diameter_Metric )
run( 'ride', RIDE2, 10 )
check( 'ride: Number_Of_Rides declared Integer', H.declaredType( 'Number_Of_Rides' ) == 'Integer', H.declaredType( 'Number_Of_Rides' ) )
check( 'ride: Diameter_Metric declared Float', H.declaredType( 'Diameter_Metric' ) == 'Float', H.declaredType( 'Diameter_Metric' ) )
html, row = run( 'ride', { units = 'metric', name = 'Odd', status = 'operating',
	park = '[[Some Park]]', country = 'UK', number_of_rides = '1.5' }, 0 )
check( 'ride: a fractional count is a data issue', html:find( 'whole number', 1, true ) ~= nil )

-- A4: water slides.
local SLIDE = { units = 'metric', name = 'Twin', status = 'operating',
	park = '[[Some Park]]', country = 'UK', number_of_slides = '2' }
html, row = run( 'water slide', SLIDE, 0 )
check( 'slide: Number_Of_Slides an integer', row.Number_Of_Slides == '2', row.Number_Of_Slides )
check( 'slide: LocationKind park', row.LocationKind == 'park', row.LocationKind )
run( 'water slide', SLIDE, 10 )
check( 'slide: Number_Of_Slides declared Integer', H.declaredType( 'Number_Of_Slides' ) == 'Integer', H.declaredType( 'Number_Of_Slides' ) )

-- ── multitrack: the same table, so the same stored shape ────────────────────
local MULTI = { units = 'metric', name = 'Twin Test', track1_name = 'Red', track2_name = 'Blue',
	park = '[[Some Park]]', country = 'UK', status = 'operating', category1 = 'Steel', category2 = 'Racing',
	restraints = 'Lap-bars', restraints2 = 'Vest harness', track_material = 'Steel' }
html, row = run( 'coaster multitrack', MULTI, 0 )
check( 'multitrack: LocationKind', row.LocationKind == 'park', row.LocationKind )
check( 'multitrack: restraints list', row.Restraints == 'Lap-bars#Vest harness', row.Restraints )
check( 'multitrack: track material', row.Track_Material == 'Steel', row.Track_Material )
check( 'multitrack: the old shape closes up too', row.Category1 == 'Racing', row.Category1 )
check( 'multitrack: material category from the track', html:find( '[[Category:Steel roller coasters]]', 1, true ) ~= nil )
-- Multitrack attaches to Roller_Coasters (#cargo_attach) and never declares
-- it: the one declaration is Infobox roller coaster's, so what multitrack must
-- match is the stored shape, checked above.
run( 'coaster multitrack', MULTI, 10 )
check( 'multitrack declares nothing of its own', H.declaredType( 'Name' ) == nil, H.declaredType( 'Name' ) )

-- ── a value too long for its column ─────────────────────────────────────────
-- Cargo's String is VARCHAR(300): longer fails the INSERT and loses the row.
local function oneField( args, opts )
	_G.__HARNESS_NS = 0; PAGE.namespace = 0
	local ib = H.instance( args )
	local item = ib:renderItem( opts )
	local html = ib:renderInfobox( ib:renderSection( { title = 'Details', content = { item, ib:renderItem( { param = 'name', cargoField = 'Name' } ) } } ) )
	return html, H.row() or {}
end
local long = string.rep( 'x', 301 )
html, row = oneField( { website = long, name = 'Kept' }, { param = 'website', cargoField = 'Website' } )
check( 'too long: the value is left out', row.Website == nil, row.Website and #row.Website )
check( 'too long: the rest of the row still stores', row.Name == 'Kept', row.Name )
check( 'too long: reported as a data issue', html:find( 'Shorten this to 300 characters or fewer', 1, true ) ~= nil )
html, row = oneField( { website = string.rep( 'x', 300 ), name = 'Kept' }, { param = 'website', cargoField = 'Website' } )
check( 'exactly 300 is stored', row.Website ~= nil and #row.Website == 300 )
html, row = oneField( { website = long, name = 'Kept' }, { param = 'website', cargoField = 'Website', cargoType = 'Text' } )
check( 'a Text column has no such limit', row.Website ~= nil )
html, row = oneField( { kinds = 'short#' .. long, name = 'Kept' }, { param = 'kinds', cargoField = 'Kinds', cargoType = 'List (#) of String' } )
check( 'a list member too long is caught too', row.Kinds == nil, row.Kinds )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
