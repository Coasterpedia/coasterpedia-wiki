-- Module:Infobox/park — "N of M attractions here aren't on the map yet".
-- The line under a park's map listing the attractions standing there with no
-- coordinate. What counts is the status bundle and Module:Travelling; the
-- roster rows come from the real Module:ParkRoster over a mocked Cargo.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end
local function has( s, needle ) return s ~= nil and s:find( needle, 1, true ) ~= nil end

-- ── mocks the module reaches beyond henv ─────────────────────────────────────

mw.uri = mw.uri or {}
mw.uri.encode = function( str, enctype )
	return ( str:gsub( '[^%w%-%._~]', function( c )
		if c == ' ' then return enctype == 'QUERY' and '+' or '%20' end
		return string.format( '%%%02X', string.byte( c ) )
	end ) )
end
mw.text.nowiki = mw.text.nowiki or function( s ) return ( s:gsub( "'", '&#39;' ) ) end
mw.title.new = function( text, ns )
	return {
		text = text, namespace = ns or 0, exists = true,
		fullUrl = function( self, query )
			return '//coasterpedia.net/index.php?title=' .. self.text:gsub( ' ', '_' ) .. '&' .. query
		end,
	}
end

local MAP_HTML = 'MAP'
package.preload[ 'Module:Maps' ] = function()
	return { renderData = function() return MAP_HTML end }
end
-- The real Module:Details; env.lua's libraryUtil has no named-arg check.
local libraryUtil = require( 'libraryUtil' )
libraryUtil.checkTypeForNamedArg = libraryUtil.checkTypeForNamedArg or function() end
package.preload[ 'Module:Details' ] = function()
	return dofile( '../../Details.lua' )
end
package.preload[ 'Module:Infobox/typed' ] = function()
	return dofile( '../../Infobox/typed.lua' )
end

-- Cargo: _pageData answers with the park's own title; each attraction table
-- answers from ROWS. QUERIES records every call.
local ROWS, QUERIES = {}, {}
mw.ext.cargo.query = function( tbl, fields, opts )
	table.insert( QUERIES, { table = tbl, fields = fields, opts = opts } )
	if tbl == '_pageData' then return {} end
	return ROWS[ tbl ] or {}
end

local frame = mw.getCurrentFrame()
local Park = dofile( '../../Infobox/park.lua' )

local function row( t )
	t.present = true
	t.source = t.source or 'Rides'
	t.park = t.park or '[[Adventure Island (UK)|Adventure Island]]'
	return t
end

-- ── Which attractions are gaps ───────────────────────────────────────────────

local rows = {
	row{ page = 'Vertigo (Adventure Island)', name = 'Vertigo', status = 'operating' },
	row{ page = 'Rage', name = 'Rage', status = 'operating', source = 'Roller_Coasters',
		lat = 51.53, lon = 0.71 },
	row{ page = 'The Carousel', name = 'The Carousel', status = 'Standing but not operating' },
	row{ page = 'New Coaster', name = 'Axe', status = 'under construction', source = 'Roller_Coasters' },
	row{ page = 'Old Wheel', name = 'Old Wheel', status = 'defunct' },
	row{ page = 'Waltzer (Showman)', name = 'Waltzer', status = 'operating', location = 'Travelling' },
	row{ page = 'Stored Swing', name = 'Stored Swing', status = 'operating', location = 'In storage' },
	row{ page = 'Splash', name = 'Splash', status = 'operating', source = 'Water_Slides' },
	-- One attraction, two infobox rows: located if either row is.
	row{ page = 'Twin', name = 'Twin', status = 'operating' },
	row{ page = 'Twin', name = 'Twin', status = 'operating', lat = 51.5, lon = 0.7 },
}

local gaps, total = Park._mapGaps( rows )
check( 'total counts live, fixed-site attractions once each', total == 6, total )
check( 'gaps are the ones with no coordinate', #gaps == 4, #gaps )
local names = {}
for _, g in ipairs( gaps ) do table.insert( names, g.name ) end
check( 'A–Z, a leading "The" ignored', table.concat( names, ',' ) == 'Axe,The Carousel,Splash,Vertigo',
	table.concat( names, ',' ) )
check( 'defunct is not a gap', not has( table.concat( names, ',' ), 'Old Wheel' ) )
check( 'travelling is not a gap, and not counted', not has( table.concat( names, ',' ), 'Waltzer' ) )
check( 'storage is not a gap', not has( table.concat( names, ',' ), 'Stored Swing' ) )
check( 'type words follow the table', gaps[ 1 ].word == 'Coaster' and gaps[ 3 ].word == 'Water slide'
	and gaps[ 4 ].word == 'Ride', gaps[ 3 ].word )
check( 'and the fills', gaps[ 1 ].mark == 'coaster' and gaps[ 3 ].mark == 'slide', gaps[ 3 ].mark )

-- Indoor attractions are out entirely: neither a gap nor counted.
local indoorGaps, indoorTotal = Park._mapGaps( {
	row{ page = 'Dark Ride', name = 'Dark Ride', status = 'operating', indoor = true },
	row{ page = 'Outside', name = 'Outside', status = 'operating' },
} )
check( 'an indoor attraction is not a gap', #indoorGaps == 1 and indoorGaps[ 1 ].page == 'Outside',
	#indoorGaps )
check( 'and not counted either', indoorTotal == 1, indoorTotal )

-- A ride on a ship has no place to pin, whatever its Park says.
local shipGaps, shipTotal = Park._mapGaps( {
	row{ page = 'Aqua Duck', name = 'Aqua Duck', status = 'operating', country = 'Ship' },
	row{ page = 'Outside', name = 'Outside', status = 'operating' },
} )
check( 'a ship attraction is not a gap', #shipGaps == 1 and shipGaps[ 1 ].page == 'Outside', #shipGaps )
check( 'and not counted either', shipTotal == 1, shipTotal )

-- ── The line under a map ─────────────────────────────────────────────────────

local park = {
	page = 'Adventure Island (UK)', name = 'Adventure Island', live = true,
	query = 'Adventure Island, Southend On Sea, Essex, England',
}
local line = Park._mapGapLine( { frame = frame, rows = rows, hasMap = true, park = park } )
check( 'summary counts gaps of total', has( line, "'''4 of 6''' attractions are missing coordinates" ), line )
check( 'closed by default', has( line, 'open="no"' ), line )
check( 'a details disclosure with its own class', has( line, 'class="infobox__mapgaps"' ), line )
check( 'the name links to the article', has( line, '[[Vertigo (Adventure Island)|Vertigo]]' ), line )
check( 'Edit goes to the regular editor',
	has( line, '[//coasterpedia.net/index.php?title=Vertigo_(Adventure_Island)&action=edit Edit]' ), line )
check( 'the park is not asked for while a map is showing', not has( line, 'infobox__mapgaps-swatch--park' ) )
check( 'no park coordinate: Google Maps opens at the middle of the placed rides',
	has( line, 'center=51.515000,0.705000' ) and has( line, 'basemap=satellite' ), line )
check( 'the link names the park', has( line, ' Find Adventure Island in Google Maps]' ), line )
check( 'a type word beside every fill', has( line, 'infobox__mapgaps-swatch--ride"></span>Ride' ), line )
check( "the summary is the collapsible sections' snippet",
	has( line, 'class="infobox__mapgaps-summary infobox__snippet"' ), line )
check( 'with their chevron ahead of the sentence',
	has( line, '<span class="citizen-ui-icon mw-ui-icon-wikimedia-collapse"></span><span class="infobox__mapgaps-label">' ),
	line )

-- Gadget:CoordPicker's hooks: which page a row writes, and the hidden payload.
check( 'each row names its page for the picker',
	has( line, 'data-page="Vertigo (Adventure Island)"' ) and has( line, 'data-kind="ride"' ), line )
check( 'the payload is hidden and kept out of search',
	has( line, 'class="infobox__mapgaps-data navigation-not-searchable" style="display:none"' ), line )
check( 'it names the park and the centre the picker opens on',
	has( line, '"park":"Adventure Island (UK)"' ) and has( line, '"center":[51.515,0.705]' ), line )
check( 'and carries the placed attractions, each page once',
	has( line, '["Rage",51.53,0.71]' ) and has( line, '["Twin",51.5,0.7]' )
	and not has( line, '["Vertigo"' ), line )
local _, twins = line:gsub( '%["Twin"', '' )
check( 'a page with two rows is placed once', twins == 1, twins )

local one = Park._mapGapLine( { frame = frame, hasMap = true, park = park,
	rows = { row{ page = 'A', name = 'A', status = 'operating' },
		row{ page = 'B', name = 'B', status = 'operating', lat = 1, lon = 1 } } } )
check( 'one gap reads "is"', has( one, "'''1 of 2''' attractions is missing coordinates" ), one )
local solo = Park._mapGapLine( { frame = frame, hasMap = true, park = park,
	rows = { row{ page = 'A', name = 'A', status = 'operating' } } } )
check( 'one attraction reads singular', has( solo, "'''1 of 1''' attraction is missing" ), solo )

check( 'nothing missing: no line', Park._mapGapLine( { frame = frame, hasMap = true, park = park,
	rows = { row{ page = 'B', name = 'B', status = 'operating', lat = 1, lon = 1 } } } ) == '' )

-- ── No map at all ────────────────────────────────────────────────────────────

local empty = Park._mapGapLine( { frame = frame, hasMap = false, park = park,
	rows = { row{ page = 'A', name = 'A', status = 'operating' } } } )
check( 'no map: says none has coordinates', has( empty, '>No attractions have coordinates<' ), empty )
check( 'the park heads the list when it has no coordinate',
	empty:find( 'swatch--park', 1, true ) ~= nil
	and empty:find( 'swatch--park', 1, true ) < empty:find( '[[A|A]]', 1, true ), empty )
check( 'with its own word', has( empty, 'swatch--park"></span>Park' ), empty )
check( 'nothing placed: Google Maps searches the name and place',
	has( empty, 'maps/search/?api=1&query=Adventure+Island%2C+Southend+On+Sea%2C+Essex%2C+England' ), empty )

local placedPark = { page = park.page, name = park.name, live = true, query = park.query,
	lat = 51.5329, lon = 0.7158 }
local withCoord = Park._mapGapLine( { frame = frame, hasMap = false, park = placedPark,
	rows = { row{ page = 'A', name = 'A', status = 'operating' } } } )
check( 'a park with a coordinate is not asked for', not has( withCoord, 'swatch--park' ), withCoord )
check( 'and Google Maps opens on it', has( withCoord, 'center=51.532900,0.715800' ), withCoord )
check( 'no gaps and a placed park: no line',
	Park._mapGapLine( { frame = frame, hasMap = false, park = placedPark, rows = {} } ) == '' )

local gonePark = { page = park.page, name = park.name, live = false, query = park.query }
check( 'a defunct park with nothing standing: no line',
	Park._mapGapLine( { frame = frame, hasMap = false, park = gonePark, rows = {} } ) == '' )
check( 'a live park with nothing yet: the park alone',
	has( Park._mapGapLine( { frame = frame, hasMap = false, park = park, rows = {} } ), 'swatch--park' ) )

-- ── ParkRoster: what the line reads ──────────────────────────────────────────

local ParkRoster = require( 'Module:ParkRoster' )
QUERIES = {}
ParkRoster.getRoster( 'Adventure Island (UK)', { titles = { 'Adventure Island (UK)' }, formerly = false } )
local fieldsOf = {}
for _, q in ipairs( QUERIES ) do fieldsOf[ q.table ] = q.fields end
check( 'coasters carry Park, Location and Owner for the travelling rule',
	has( fieldsOf.Roller_Coasters, ',Park,Location,Country,Owner' ), fieldsOf.Roller_Coasters )
check( 'water slides never name Owner -- the column does not exist',
	fieldsOf.Water_Slides ~= nil and not has( fieldsOf.Water_Slides, 'Owner' ), fieldsOf.Water_Slides )
check( 'every table carries Country, for the ship test',
	has( fieldsOf.Roller_Coasters, ',Location,Country' ) and has( fieldsOf.Rides, ',Location,Country' )
	and has( fieldsOf.Water_Slides, ',Location,Country' ), fieldsOf.Water_Slides )
check( 'each table reads its own indoor column',
	has( fieldsOf.Roller_Coasters, ',Category6' ) and has( fieldsOf.Rides, ',Indoor' )
	and has( fieldsOf.Water_Slides, ',Environment' ), fieldsOf.Rides )
check( 'a coaster is indoor by its Indoor category, not Enclosed',
	ParkRoster._isIndoor( { Category2 = 'Enclosed', Category3 = 'Indoor' } )
	and not ParkRoster._isIndoor( { Category2 = 'Enclosed' } ) )
check( 'a ride by Indoor = 1', ParkRoster._isIndoor( { Indoor = '1' } )
	and not ParkRoster._isIndoor( { Indoor = '0' } ) )
check( 'a water slide by Environment "Indoors", not "Mixed"',
	ParkRoster._isIndoor( { Environment = 'Indoors' } )
	and not ParkRoster._isIndoor( { Environment = 'Mixed' } ) )
check( 'formerly = false skips the stint table', fieldsOf.Roller_Coaster_Past_Locations == nil )
QUERIES = {}
ParkRoster.getRoster( 'Adventure Island (UK)', { titles = { 'Adventure Island (UK)' } } )
fieldsOf = {}
for _, q in ipairs( QUERIES ) do fieldsOf[ q.table ] = q.fields end
check( 'by default the stints are still read', fieldsOf.Roller_Coaster_Past_Locations ~= nil )

-- ── The glue in populateInfobox ──────────────────────────────────────────────
-- A stand-in infobox: every render method is a no-op, renderMap is captured.

local function populate( args, ns, mapHtml )
	MAP_HTML = mapHtml
	QUERIES = {}
	local captured
	local infobox = setmetatable( {}, { __index = function( _, key )
		if key == 'renderMap' then
			return function( _, data ) captured = data.content; return '' end
		end
		return function() return '' end
	end } )
	mw.title.getCurrentTitle = function()
		return { text = 'Adventure Island (UK)', prefixedText = 'Adventure Island (UK)', namespace = ns }
	end
	local self = Park:new()
	self.currentFrame = frame
	self.frameArgs = args
	self.nameHistory = { { name = 'Adventure Island' } }
	self.ownerHistory, self.operatorHistory = {}, {}
	self:populateInfobox( infobox )
	return captured
end

ROWS = { Rides = {
	{ _pageName = 'Vertigo (Adventure Island)', Name = 'Vertigo', Status = 'operating',
		Park = '[[Adventure Island (UK)|Adventure Island]]' },
	{ _pageName = 'Big Wheel', Name = 'Big Wheel', Status = 'operating',
		Park = '[[Adventure Island (UK)|Adventure Island]]', Lat = '51.5325', Lon = '0.7149' },
} }
local args = { status = 'operating', location = 'Southend On Sea', country = 'England' }

local content = populate( args, 0, 'MAP' )
check( 'the line follows the map in the same block', content ~= nil and content:sub( 1, 3 ) == 'MAP'
	and has( content, "'''1 of 2''' attractions is missing" ), content )
local stintReads = 0
for _, q in ipairs( QUERIES ) do
	if q.table == 'Roller_Coaster_Past_Locations' then stintReads = stintReads + 1 end
end
check( 'the page reads no stints for it', stintReads == 0, stintReads )

table.insert( ROWS.Rides, { _pageName = 'Pirates Plunge', Name = 'Pirates Plunge', Status = 'operating',
	Park = '[[Adventure Island (UK)|Adventure Island]]', Indoor = '1' } )
content = populate( args, 0, 'MAP' )
check( 'an indoor ride from Cargo stays out of the count', has( content, "'''1 of 2'''" )
	and not has( content, 'Pirates Plunge' ), content )
table.remove( ROWS.Rides )

content = populate( args, 0, '' )
check( 'no map: the line stands alone', has( content, 'No attractions have coordinates' )
	and content:sub( 1, 3 ) ~= 'MAP', content )

content = populate( args, 10, 'MAP' )
check( 'not on a template page', content == 'MAP', content )

content = populate( { status = 'operating', location = 'ship' }, 0, 'MAP' )
check( 'not on a ship', content == 'MAP', content )
content = populate( { status = 'operating', country = 'Ship' }, 0, 'MAP' )
check( 'not on a ship whatever its case', content == 'MAP', content )

-- No coordinate anywhere: Google Maps searches by name and place, and a
-- hyphenated state is folded into the place once, not repeated.
local placed = ROWS
ROWS = { Rides = { { _pageName = 'Vertigo (Adventure Island)', Name = 'Vertigo', Status = 'operating',
	Park = '[[Adventure Island (UK)|Adventure Island]]' } } }
content = populate( { status = 'operating', location = 'Rust, Baden-Württemberg',
	state = 'Baden-Württemberg', country = 'Germany' }, 0, '' )
local search = ( content or '' ):match( 'maps/search/[^ ]*' ) or ''
local _, times = search:gsub( 'Baden%-W', '' )
check( 'a hyphenated state is in the search once', times == 1, search )
check( 'and in the picker payload once', has( content, '"query":"Adventure Island, Rust, Baden-Württemberg, Germany"' ),
	content )
ROWS = placed

-- ── The History tabs ─────────────────────────────────────────────────────────
-- Built with the <tabber> tag. mw.ext.tabber.render loses every link in a panel
-- under Parsoid, so a linked operator rendered as a blank row (WaveX Scarborough).
do
	local history, tag
	local tagFrame = setmetatable( { extensionTag = function( _, t )
		if t.name == 'tabber' then tag = t end
		return '<' .. t.name .. '>' .. ( t.content or '' ) .. '</' .. t.name .. '>'
	end }, { __index = frame } )
	local real = require( 'Module:Infobox/typed' ):new( { frame = tagFrame } )
	local infobox = setmetatable( {}, { __index = function( _, key )
		if key == 'renderHistory' then
			return function( _, opts ) return real:renderHistory( opts ) end
		elseif key == 'renderSection' then
			return function( _, data )
				if data.title == 'History' then history = data.content end
				return ''
			end
		end
		return function() return '' end
	end } )
	mw.title.getCurrentTitle = function()
		return { text = 'WaveX Scarborough', prefixedText = 'WaveX Scarborough', namespace = 10 }
	end
	mw.ext.tabber = nil
	local self = Park:new()
	self.currentFrame = tagFrame
	self.frameArgs = {
		name1 = 'Alpamare Scarborough', name1From = '2016', name1To = '2026',
		name2 = 'WaveX Scarborough', name2From = '2026', name2To = 'present',
		operator1 = 'Benchmark Leisure', operator1From = '2016', operator1To = '2023',
		operator2 = '[[Flamingo Land]]', operator2From = '2024', operator2To = '2026',
		owner = 'Benchmark Leisure',
	}
	package.preload[ 'Module:Common' ] = package.preload[ 'Module:Common' ]
		or function() return dofile( '../../Common.lua' ) end
	-- The live collector; the harness's Infobox/common is an older snapshot.
	local collect = dofile( '../../Infobox/common.lua' ).getHistoryData
	for _, base in ipairs( { 'name', 'owner', 'operator' } ) do
		self[ base .. 'History' ] = collect( self.frameArgs, base )
	end
	self:populateInfobox( infobox )
	check( 'history tabs go through the tabber tag', tag ~= nil and has( history, '<tabber>' ), history )
	check( 'a linked operator reaches the tab as a link', has( history, '[[Flamingo Land]]' ), history )
	check( 'each tab opens on its own line', has( history, '\n|-|Names=' ) and has( history, '\n|-|Operators=' ), history )
	check( 'a single owner gets no tab', not has( history, 'Owners=' ), history )
	if os.getenv( 'DUMP_TABS' ) then
		local f = io.open( os.getenv( 'DUMP_TABS' ), 'w' ); f:write( history ); f:close()
	end
end

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
