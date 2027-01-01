-- Module:Infobox/common setCoordGap — Add coordinates where the chip would be.
-- An attraction asks for its own pin exactly when its park's "missing
-- coordinates" line would list it: common.wantsCoordinates, which
-- Module:Infobox/park's _mapGaps now calls too. Real Module:Travelling.
--
-- Run from this directory: lua5.4 drive_coordgap.lua
require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ( '  got: ' .. tostring( got ) ) or '' ) ) end
end
local function has( s, needle ) return s ~= nil and s:find( needle, 1, true ) ~= nil end

package.preload[ 'Module:Yesno' ] = package.preload[ 'Module:Yesno' ] or function()
	return function( v )
		v = type( v ) == 'string' and v:lower() or v
		if v == 'yes' or v == 'y' or v == 'true' or v == '1' or v == true then return true end
		if v == 'no' or v == 'n' or v == 'false' or v == '0' or v == false then return false end
		return nil
	end
end

local PAGE = { text = 'Babele', prefixedText = 'Babele', namespace = 0,
	fullUrl = function( self, query )
		return '//coasterpedia.net/index.php?title=' .. self.prefixedText .. '&' .. query
	end }
mw.title.getCurrentTitle = function() return PAGE end

local common = dofile( '../../Infobox/common.lua' )

-- The infobox, as far as setCoordGap reaches into it.
local function slot( args, gap )
	local got = nil
	local box = { renderIndicator = function( _, data ) got = data end }
	common.setCoordGap( args, gap or { mark = 'ride', word = 'Ride', name = 'Babele' }, box )
	return got
end
local function base( extra )
	local t = { status = 'operating', park = '[[Etnaland]]', location = 'Belpasso', country = 'Italy' }
	for k, v in pairs( extra or {} ) do t[ k ] = v end
	return t
end

-- ── who is asked ─────────────────────────────────────────────────────────────

local s = slot( base() )
check( 'a live ride at a linked park with no coordinate is asked', s ~= nil )
check( 'hidden until the gadget shows it', s and has( s.class, 'infobox__indicator--pending' ), s and s.class )
check( 'and marked as the coordinate gap', s and has( s.class, 'infobox__indicator--coordgap' ) )
check( 'the no-JS target is the editor', s and has( s.data,
	'[//coasterpedia.net/index.php?title=Babele&action=edit Add coordinates]' ), s and s.data )
check( 'it carries the page, name, type and word', s and has( s.data, 'data-page="Babele"' )
	and has( s.data, 'data-name="Babele"' ) and has( s.data, 'data-kind="ride"' )
	and has( s.data, 'data-word="Ride"' ), s and s.data )
check( 'the park as linked', s and has( s.data, 'data-park="Etnaland"' ), s and s.data )
check( 'and a search for when the park page gives no centre', s and has( s.data,
	'data-query="Etnaland, Belpasso, Italy"' ), s and s.data )

s = slot( base( { park = '[[Adventure Island (UK)|Adventure Island]]', location = 'Southend' } ) )
check( 'a piped park: linked by its page, named by its text', s and has( s.data, 'data-park="Adventure Island (UK)"' )
	and has( s.data, 'data-park-name="Adventure Island"' ), s and s.data )

check( 'every live status counts', slot( base( { status = 'Standing but not operating' } ) ) ~= nil
	and slot( base( { status = 'under construction' } ) ) ~= nil
	and slot( base( { status = 'under refurbishment' } ) ) ~= nil )
check( 'defunct is not asked', slot( base( { status = 'defunct' } ) ) == nil )
local noStatus = base(); noStatus.status = nil
check( 'no status is not asked', slot( noStatus ) == nil )
check( 'travelling is not asked', slot( base( { park = nil, location = 'Travelling', owner = '[[Mellors Group]]' } ) ) == nil )
check( 'a linked showman beside a travel marker is not a park',
	slot( base( { park = '[[Mellors Group]]', location = 'Travelling' } ) ) == nil )
check( 'in storage is not asked, even at a park', slot( base( { location = 'In storage' } ) ) == nil )
check( 'standalone is not asked', slot( base( { park = 'Standalone' } ) ) == nil )
check( 'an unlinked park is not asked', slot( base( { park = 'Etnaland' } ) ) == nil )
check( 'on loan still stands at the park', slot( base( { owner = '[[Somebody Else]]' } ) ) ~= nil )
check( 'on a ship is not asked', slot( base( { country = 'Ship' } ) ) == nil )

-- Indoors, each type its own way, as Module:ParkRoster reads the columns.
check( 'a ride with indoor=yes is not asked', slot( base( { indoor = 'yes' } ) ) == nil )
check( 'indoor=no still is', slot( base( { indoor = 'no' } ) ) ~= nil )
check( 'a coaster with an Indoor category is not asked', slot( base( { category4 = 'Indoor' } ),
	{ mark = 'coaster', word = 'Coaster', name = 'Babele' } ) == nil )
check( 'a linked Indoor category too', slot( base( { category2 = '[[Indoor]]' } ),
	{ mark = 'coaster', word = 'Coaster', name = 'Babele' } ) == nil )
check( 'Enclosed is not Indoor', slot( base( { category2 = 'Enclosed' } ),
	{ mark = 'coaster', word = 'Coaster', name = 'Babele' } ) ~= nil )
check( 'a water slide Indoors is not asked', slot( base( { environment = 'Indoors' } ),
	{ mark = 'slide', word = 'Water slide', name = 'Babele' } ) == nil )
check( 'a water slide Mixed is', slot( base( { environment = 'Mixed' } ),
	{ mark = 'slide', word = 'Water slide', name = 'Babele' } ) ~= nil )
check( 'a coaster reads its categories, not a ride\'s indoor flag', slot( base( { indoor = 'yes' } ),
	{ mark = 'coaster', word = 'Coaster', name = 'Babele' } ) ~= nil )

PAGE.namespace = 10
check( 'not off an article (a template\'s doc page)', slot( base() ) == nil )
PAGE.namespace = 0

-- ── one rule with the park's list ────────────────────────────────────────────

local function row( t )
	return { status = t.status or 'operating', park = t.park or '[[Etnaland]]', owner = t.owner,
		location = t.location, country = t.country, indoor = t.indoor }
end
local agree = true
for _, t in ipairs( {
	{}, { status = 'defunct' }, { location = 'Travelling' }, { location = 'In storage' },
	{ country = 'ship' }, { indoor = true }, { park = 'Standalone' }, { owner = '[[X]]' },
} ) do
	local args = base( { status = t.status or 'operating', park = t.park, location = t.location,
		country = t.country, owner = t.owner, indoor = t.indoor and 'yes' or nil } )
	if t.park == nil then args.park = '[[Etnaland]]' end
	local asked = slot( args ) ~= nil
	local listed = common.wantsCoordinates( row( t ) ) == true
	if asked ~= listed then agree = false; print( '      disagree on ' .. ( next( t ) or '{}' ) ) end
end
check( 'the slot and the park\'s list give the same answer', agree )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
