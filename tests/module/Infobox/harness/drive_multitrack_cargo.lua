-- Module:Infobox/coaster multitrack stores ONE value per stat, the largest
-- track's, under the column the single-track infobox uses. Battlestar Galactica
-- is the case that found it: |height=42.7 with |height2= blank stored no height
-- at all, because every track's row wrote "Height" and the last one won.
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

local PAGE = { text = 'Battlestar Galactica', prefixedText = 'Battlestar Galactica', namespace = 0, id = 1438,
	-- Read by common.setCoordGap, the Add coordinates slot on a live ride with none.
	fullUrl = function( self, query ) return '//coasterpedia.net/index.php?title=' .. self.prefixedText .. '&' .. query end }
mw.title.getCurrentTitle = function() return PAGE end

local function run( args )
	_G.__HARNESS_NS = 0
	_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
	local M = dofile( '../../Infobox/coaster multitrack.lua' )
	local html = M.main( { args = args,
		callParserFunction = function() return '' end,
		preprocess = function( _, s ) return s end } )
	local main, tracks = nil, {}
	for _, r in ipairs( _G.__CARGO_ROWS ) do
		if r.table == 'Coaster_Tracks' then table.insert( tracks, r.data )
		elseif r.table ~= 'History' then main = r.data end
	end
	return html, main or {}, tracks
end
local function num( v ) return tonumber( v and tostring( v ) or nil ) end
local function M_fields() return dofile( '../../Infobox/coaster multitrack.lua' )._trackFields() end

-- Battlestar Galactica as the article has it.
local html, row, tracks = run( {
	units = 'metric', name = 'Battlestar Galactica', track1_name = 'Cylon', track2_name = 'Human',
	park = '[[Universal Studios Singapore]]', country = 'Singapore', status = 'operating',
	category1 = 'Steel', category2 = 'Launched', category3 = 'Twin',
	height = '42.7', speed = '90', length = '971', length2 = '982',
	inversions = '5', inversions2 = '0', duration = '1:30',
} )
check( 'track 1 height is stored though track 2 has none', num( row.Height ) == 42.7, row.Height )
-- The harness stubs unit conversion as '<value>->meters'; what matters is
-- which track's value reached the metric column.
check( 'and its metric column, from the same track', tostring( row.Height_Metric ):find( '^42.7' ) ~= nil, row.Height_Metric )
check( 'speed survives a blank speed2', num( row.Speed ) == 90, row.Speed )
check( 'length is the longer track', num( row.Track_Length ) == 982, row.Track_Length )
check( 'inversions are the most-inverting track', num( row.Track_Inversions ) == 5, row.Track_Inversions )
check( 'duration is track 1', row.Duration == '1:30', row.Duration )
check( 'two tracks counted', num( row.Tracks ) == 2, row.Tracks )
local suffixed = {}
for k in pairs( row ) do if k:match( '%d$' ) and not k:match( '^Category' ) and not k:match( '^Image' )
	and not k:match( '^Video' ) and not k:match( '^Dimension' ) then table.insert( suffixed, k ) end end
check( 'no per-track column the table does not declare', #suffixed == 0, table.concat( suffixed, ', ' ) )
check( 'both tracks still render their own figures', html:find( '971', 1, true ) and html:find( '982', 1, true ), nil )

-- The taller track is the second one, in feet.
html, row = run( {
	units = 'imperial', name = 'Twin Test', category1 = 'Steel',
	height = '100', height2 = '120', drop = '95', drop2 = '110',
	angle = '50', angle2 = '55', diff_elevation = '90', ['g-force'] = '3.5', ['g-force2'] = '4',
	speed = '50', speed2 = '48',
} )
check( 'the taller track supplies Height', num( row.Height ) == 120, row.Height )
check( 'and its metric column, from the same track', tostring( row.Height_Metric ):find( '^120' ) ~= nil, row.Height_Metric )
check( 'the bigger drop', num( row.Tallest_Drop ) == 110, row.Tallest_Drop )
check( 'the steeper angle, under Angle at last', num( row.Angle ) == 55, row.Angle )
check( 'elevation change under Diff_Elevation at last', num( row.Diff_Elevation ) == 90, row.Diff_Elevation )
check( 'the higher g-force', num( row.GForce ) == 4, row.GForce )
check( 'the faster track, even when it is track 1', num( row.Speed ) == 50, row.Speed )
check( 'no Elevation_Change or Steepest_Drop columns', row.Elevation_Change == nil and row.Steepest_Drop == nil, nil )

-- Coaster_Tracks: each track's own figures, beside the composite above.
html, row, tracks = run( {
	units = 'metric', name = 'Battlestar Galactica', track1_name = 'Cylon', track2_name = 'Human',
	park = '[[Universal Studios Singapore]]', country = 'Singapore', status = 'operating',
	category1 = 'Steel', height = '42.7', speed = '90', length = '971', length2 = '982',
	inversions = '5', inversions2 = '0', duration = '1:30',
} )
check( 'one Coaster_Tracks row per track', #tracks == 2, #tracks )
local t1, t2 = tracks[1] or {}, tracks[2] or {}
check( 'track 1 is numbered and named', t1.Ordering == '1' and t1.Name == 'Cylon', tostring( t1.Ordering ) .. ' ' .. tostring( t1.Name ) )
check( 'track 2 too', t2.Ordering == '2' and t2.Name == 'Human', tostring( t2.Ordering ) .. ' ' .. tostring( t2.Name ) )
check( 'each row carries the units', t1.Units == 'metric' and t2.Units == 'metric', t1.Units )
check( 'track 1 keeps its own length, though track 2 is longer', num( t1.Track_Length ) == 971, t1.Track_Length )
check( 'track 2 its own', num( t2.Track_Length ) == 982, t2.Track_Length )
check( 'with the metric column', tostring( t2.Track_Length_Metric ):find( '^982' ) ~= nil, t2.Track_Length_Metric )
check( 'inversions per track, zero kept', num( t1.Track_Inversions ) == 5 and num( t2.Track_Inversions ) == 0, t2.Track_Inversions )
check( 'track 1 height, and none invented for track 2', num( t1.Height ) == 42.7 and t2.Height == nil, t2.Height )
check( 'duration per track', t1.Duration == '1:30' and t2.Duration == nil, t2.Duration )
check( 'the parent row is unchanged: the longer track', num( row.Track_Length ) == 982, row.Track_Length )

local declared = {}
for _, f in ipairs( M_fields() ) do
	check( 'declared once: ' .. f.field, not declared[ f.field ], nil )
	declared[ f.field ] = f.type
end
local stray = {}
for _, t in ipairs( tracks ) do
	for k in pairs( t ) do if not declared[ k ] then table.insert( stray, k ) end end
end
check( 'no track column the declare leaves out', #stray == 0, table.concat( stray, ', ' ) )
check( 'figures are numbers, duration text', declared.Height == 'Float' and declared.Track_Inversions == 'Integer'
	and declared.Duration == 'Wikitext string' and declared.Ordering == 'Integer', nil )

-- A lone track is the coaster's own row: nothing in Coaster_Tracks.
html, row, tracks = run( { units = 'metric', name = 'Solo', category1 = 'Steel', height = '30', track1_name = 'Only' } )
check( 'one track stores no track rows', #tracks == 0, #tracks )
-- |tracks= claims more than the sections show: still only what is documented.
html, row, tracks = run( { units = 'metric', name = 'Six', category1 = 'Steel', height = '30', tracks = '6' } )
check( 'an explicit |tracks= adds no rows', #tracks == 0 and num( row.Tracks ) == 6, #tracks )
-- Tracks 1 and 3: the numbers the infobox shows.
html, row, tracks = run( { units = 'imperial', name = 'Gap', category1 = 'Steel', height = '100', height3 = '90' } )
check( 'a gap keeps the page numbering', #tracks == 2 and tracks[2].Ordering == '3', tracks[2] and tracks[2].Ordering )
check( 'imperial units ride along', tracks[1] and tracks[1].Units == 'imperial', tracks[1] and tracks[1].Units )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
