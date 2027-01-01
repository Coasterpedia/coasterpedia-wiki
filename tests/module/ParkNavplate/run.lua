-- Offline checks for Module:Navplate/Park and Module:PlaceholderTitle.
--
--   cd Modules/ParkNavplate-harness && lua5.4 run.lua

dofile( '../CompanyNavplate-harness/env.lua' )
for name, file in pairs{
	[ 'Module:Navplate/Park' ] = 'Navplate/Park.lua', [ 'Module:PlaceholderTitle' ] = 'PlaceholderTitle.lua',
	[ 'Module:FuzzyDate' ] = 'FuzzyDate.lua', [ 'Module:ParkRoster' ] = 'ParkRoster.lua',
	[ 'Module:Travelling' ] = 'Travelling.lua', [ 'Module:Infobox/values' ] = 'Infobox/values.lua',
} do package.preload[ name ] = function() return dofile( '../' .. file ) end end

local NP = require( 'Module:Navplate/Park' )
local PT = require( 'Module:PlaceholderTitle' )

local pass, fail = 0, 0
local function t( name, fn )
	local ok, err = pcall( fn )
	if ok then pass = pass + 1 else fail = fail + 1; print( 'FAIL ' .. name .. '\n  ' .. tostring( err ) ) end
end
local function has( s, needle ) return string.find( s, needle, 1, true ) ~= nil end
local function eq( a, b, what ) assert( a == b, ( what or '' ) .. ': got ' .. tostring( a ) .. ', want ' .. tostring( b ) ) end

local function row( page, name, opened )
	return { PageName = page, SortName = name or page, Opened = opened,
		Name = name and ( '[[' .. page .. '|' .. name .. ']]' ) or nil }
end

-- Europa-Park as it stands: two under-construction rides stored as "Unknown".
local TAGGED = {
	[ 'Unknown Interactive Observation Tower (Europa-Park)' ] = true,
	[ 'Unknown Wild Swing (Europa Park)' ] = true,
	[ 'Blue Water Slide (Spreewelten)' ] = true,
}
CARGO = function( tables, fields, args )
	if tables == '_pageData' then
		assert( has( args.where, '_categories HOLDS "Articles with a placeholder title"' )
			and has( args.where, '_categories HOLDS "Articles_with_a_placeholder_title"' ), 'both spellings' )
		local out = {}
		for page in pairs( TAGGED ) do
			if has( args.where, "'" .. page .. "'" ) then out[ #out + 1 ] = { Page = page } end
		end
		return out
	end
	return {}
end

--------------------------------------------------------------------------------
-- PlaceholderTitle
--------------------------------------------------------------------------------

t( 'label drops the qualifier', function()
	eq( PT.label( 'Blue Water Slide (Spreewelten)' ), 'Blue Water Slide' )
	eq( PT.label( 'Water Slide (Cypress Water Park; opened 2017)' ), 'Water Slide' )
	eq( PT.label( 'Vannsklie' ), 'Vannsklie' )
end )

t( 'set returns only tagged pages, and no query for none', function()
	QUERIES = {}
	eq( next( PT.set( {} ) ), nil, 'empty' )
	eq( #QUERIES, 0, 'queries for empty' )
	local s = PT.set( { 'Blue Water Slide (Spreewelten)', 'Silver Star', 'Blue Water Slide (Spreewelten)' } )
	assert( s[ 'Blue Water Slide (Spreewelten)' ] and not s[ 'Silver Star' ] )
	eq( #QUERIES, 1, 'one query' )
	eq( QUERIES[ 1 ].args.limit, 2, 'limit is the deduplicated chunk' )
end )

t( 'set ignores a case-folded match from the database', function()
	local saved = CARGO
	CARGO = function() return { { Page = 'Spinosaurus' } } end
	local s = PT.set( { 'SpinOsaurus' } )
	CARGO = saved
	eq( s[ 'SpinOsaurus' ], nil )
end )

t( 'set chunks long lists', function()
	QUERIES = {}
	local names = {}
	for i = 1, 450 do names[ i ] = 'Page ' .. i end
	PT.set( names )
	eq( #QUERIES, 3, 'chunks of 200' )
end )

--------------------------------------------------------------------------------
-- Navplate/Park.processCargoData
--------------------------------------------------------------------------------

local np = NP:new()

t( 'placeholders render as their title, in italics, without the year clash', function()
	local rows = {
		row( 'Unknown Interactive Observation Tower (Europa-Park)', 'Unknown' ),
		row( 'Unknown Wild Swing (Europa Park)', 'Unknown' ),
		row( 'Silver Star', 'Silver Star', '2002' ),
	}
	local out = np:processCargoData( rows, PT.set( { rows[ 1 ].PageName, rows[ 2 ].PageName, 'Silver Star' } ) )
	assert( has( out, "[[Unknown Interactive Observation Tower (Europa-Park)|''Unknown Interactive Observation Tower'']]" ), out )
	assert( has( out, "[[Unknown Wild Swing (Europa Park)|''Unknown Wild Swing'']]" ), out )
	assert( has( out, '[[Silver Star|Silver Star]]' ), out )
	assert( not has( out, '(unknown)' ), 'no year clash: ' .. out )
end )

t( 'placeholders sort by their label', function()
	local rows = { row( 'Blue Water Slide (Spreewelten)', 'Unknown' ), row( 'Atlantica SuperSplash', 'Atlantica SuperSplash' ) }
	local out = np:processCargoData( rows, PT.set( { rows[ 1 ].PageName, rows[ 2 ].PageName } ) )
	assert( out:find( 'Atlantica', 1, true ) < out:find( 'Blue Water', 1, true ), out )
end )

t( 'untagged rows are unchanged, clashes still get years', function()
	local rows = { row( 'Wild Mouse (A)', 'Wild Mouse', '1999' ), row( 'Wild Mouse (B)', 'Wild Mouse' ) }
	local out = np:processCargoData( rows, {} )
	assert( has( out, '[[Wild Mouse (A)|Wild Mouse]]' ) and has( out, '(1999)' ) and has( out, "''(unknown)''" ), out )
	assert( not has( out, "|''Wild" ), out )
end )

t( 'a clash shows uncertain years as written (A9)', function()
	local a = row( 'Wild Mouse (A)', 'Wild Mouse' )
	a.OpenedEdtf, a.ClosedEdtf = '[..1989]', '1997-09-01'
	local b = row( 'Wild Mouse (B)', 'Wild Mouse', '2001' )
	b.OpenedEdtf, b.Closed, b.ClosedEdtf = '2001-05-04', '2001', '2001-10-31'
	local c = row( 'Wild Mouse (C)', 'Wild Mouse', '2003' )
	c.OpenedEdtf = '2003'
	local out = np:processCargoData( { a, b, c }, {} )
	assert( has( out, '(1989 or earlier – 1997)' ), out )
	assert( has( out, '(2001)' ), 'same year once: ' .. out )
	assert( has( out, '(2003)' ), 'still running: ' .. out )
	assert( not has( out, '(unknown)' ), out )
end )

t( 'a row with no stored name still links by title', function()
	local out = np:processCargoData( { { PageName = 'Nameless (Park)', SortName = 'Nameless (Park)' } }, {} )
	assert( has( out, '[[Nameless (Park)|Nameless ]]' ), out )
end )

--------------------------------------------------------------------------------
-- Navplate/Park.make: one lookup for the whole navplate
--------------------------------------------------------------------------------

t( 'make looks placeholders up once and formats every list', function()
	local saved = CARGO
	CURRENT = { text = 'Europa-Park', id = 42, namespace = 0 }
	CARGO = function( tables, fields, args )
		if tables == 'Amusement_Parks' then return { { PageTitle = 'Europa-Park' } } end
		if tables == 'Rides' and has( fields, 'Status' ) then
			return { { _pageName = 'Unknown Interactive Observation Tower (Europa-Park)', Name = 'Unknown', Status = 'under construction' },
				{ _pageName = 'Unknown Wild Swing (Europa Park)', Name = 'Unknown', Status = 'under construction' } }
		end
		if tables == 'Water_Slides' and has( fields, 'Status' ) then
			return { { _pageName = 'Blue Water Slide (Spreewelten)', Name = 'Blue Water Slide', Status = 'operating' } }
		end
		if tables == '_pageData' and has( args.where or '', '_categories' ) then return saved( tables, fields, args ) end
		return {}
	end
	QUERIES = {}
	local out = tostring( NP:new():make() )
	CARGO = saved
	local lookups = 0
	for _, q in ipairs( QUERIES ) do
		if q.tables == '_pageData' and has( q.args.where or '', '_categories' ) then lookups = lookups + 1 end
	end
	eq( lookups, 1, 'placeholder lookups' )
	assert( has( out, "|''Unknown Wild Swing'']]" ) and has( out, "|''Blue Water Slide'']]" ), out )
	assert( not has( out, '(unknown)' ), out )
end )

--------------------------------------------------------------------------------
-- Navplate/Park.getParkLists: present is what you can ride here now
--------------------------------------------------------------------------------

-- Drayton Manor, cut down: one of each case.
local function drayton( tables, fields, args )
	local where = args.where or ''
	if tables == 'Roller_Coasters' and has( fields, 'Status' ) then
		return {
			{ _pageName = 'Jormungandr', Name = 'Jormungandr', Status = 'operating', Park = '[[Drayton Manor Resort]]' },
			{ _pageName = 'G Force (Drayton Manor Park)', Name = 'G Force', Status = 'in storage', Park = '[[Drayton Manor Resort|Drayton Manor]]' },
			{ _pageName = 'Stored Coaster', Name = 'Stored Coaster', Status = 'operating', Park = '[[Drayton Manor Resort]]', Location = 'In storage at Drayton Manor' },
			{ _pageName = 'Roller Coaster (Drayton Manor Park)', Name = 'Roller Coaster', Status = 'defunct', Park = '[[Drayton Manor Theme Park]]' },
		}
	end
	if tables == 'Rides' and has( fields, 'Status' ) then
		return {
			{ _pageName = 'New Ride', Name = 'New Ride', Status = 'under construction', Park = '[[Drayton Manor Resort]]' },
			{ _pageName = 'Came Back', Name = 'Came Back', Status = 'defunct', Park = '[[Drayton Manor Resort]]' },
		}
	end
	if tables == 'Roller_Coaster_Past_Locations' then
		return {
			{ _pageName = 'Klondike', Park = '[[Drayton Manor Resort|Drayton Manor Theme Park]]', Opened = '1984-01-01', Closed = '2004-01-01' },
			{ _pageName = 'Zodiac (Thorpe Park; opened 2006)', Park = '[[Drayton Manor Theme Park]]' },
			{ _pageName = 'Came Back', Park = '[[Drayton Manor Theme Park]]' },
			{ _pageName = 'Gone Page', Park = '[[Drayton Manor Theme Park]]' },
		}
	end
	if has( where, '_pageName IN' ) then
		if tables == 'Roller_Coasters' and has( where, 'Klondike' ) then return { { _pageName = 'Klondike', Name = 'Klondike' } } end
		if tables == 'Rides' then
			return { { _pageName = 'Zodiac (Thorpe Park; opened 2006)', Name = 'Zodiac' }, { _pageName = 'Came Back', Name = 'Came Back' } }
		end
	end
	return {}
end

local function pages( list )
	local out = {}
	for _, r in ipairs( list ) do out[ #out + 1 ] = r.PageName end
	table.sort( out )
	return table.concat( out, ', ' )
end

t( 'stored and closed rows are former; moved-away rides join them', function()
	local saved = CARGO
	CARGO = drayton
	local lists = NP:new():getParkLists( 'Drayton Manor Resort', { 'Drayton Manor Resort', 'Drayton Manor Theme Park' } )
	CARGO = saved
	eq( pages( lists.presentCoasters ), 'Jormungandr', 'present coasters' )
	eq( pages( lists.formerCoasters ), 'G Force (Drayton Manor Park), Klondike, Roller Coaster (Drayton Manor Park), Stored Coaster', 'former coasters' )
	eq( pages( lists.presentRides ), 'New Ride', 'under construction stays present' )
	eq( pages( lists.formerRides ), 'Came Back, Zodiac (Thorpe Park; opened 2006)', 'former rides, once each, no orphan stint' )
	eq( #lists.presentSlides + #lists.formerSlides, 0, 'slides' )
end )

t( 'a stint keeps its own years and the current name', function()
	local saved = CARGO
	CARGO = drayton
	local lists = NP:new():getParkLists( 'Drayton Manor Resort', { 'Drayton Manor Resort' } )
	CARGO = saved
	local klondike
	for _, r in ipairs( lists.formerCoasters ) do if r.PageName == 'Klondike' then klondike = r end end
	eq( klondike.Name, '[[Klondike|Klondike]]', 'link' )
	eq( klondike.Opened, '1984-01-01', 'opened' )
	local out = np:processCargoData( { klondike, row( 'Klondike (B)', 'Klondike' ) }, {} )
	assert( has( out, '(1984–2004)' ), out )
end )

print( string.format( '%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
