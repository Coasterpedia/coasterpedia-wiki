-- Offline checks for Module:SiteYear.
--
--   cd Modules/SiteYear-harness && lua5.4 run.lua
--   python3 ../../Tools/lua51-lint.py ../SiteYear.lua
--
-- The module and its features load straight from Modules/, so this can't drift
-- from what gets deployed. The year's figures are figures-fixture.lua's. stats-fixture.json is shared with the gadget's
-- node test (Gadgets/SiteYear-harness/test.js).

package.path = '../YearInReview-harness/?.lua;' .. package.path
require( 'env' )

-- What this module needs that the shared env doesn't have.
mw.getContentLanguage = mw.language.getContentLanguage
local DATA = {}
mw.loadData = function( name )
	if DATA[ name ] then
		return DATA[ name ]
	end
	local file = name:match( '^Module:(.+)$' )
	if file == 'SiteYear/2026' then
		file = 'SiteYear-harness/figures-fixture'
	end
	local fh = file and io.open( '../' .. file .. '.lua' )
	if not fh then
		error( 'no module ' .. name )
	end
	fh:close()
	-- As Scribunto does: a read-only proxy that # and table.concat see as empty.
	local function proxy( t )
		if type( t ) ~= 'table' then
			return t
		end
		return setmetatable( {}, {
			__index = function( _, k ) return proxy( t[ k ] ) end,
			__pairs = function() return function( _, k )
				local nk, nv = next( t, k )
				return nk, proxy( nv )
			end, nil, nil end,
			__newindex = function() error( 'table from mw.loadData is read-only' ) end,
		} )
	end
	return proxy( dofile( '../' .. file .. '.lua' ) )
end
_G.CURRENT_TITLE = 'Coasterpedia:2026'
-- Every feature screenshot is uploaded except the wizard's.
local newTitle = mw.title.new
mw.title.new = function( t, ns )
	local o = newTitle( t )
	if ns == 'File' then
		o.file = { exists = not t:find( ' wizard ', 1, true ) }
	end
	return o
end

package.preload[ 'Module:Share' ] = function() return dofile( '../Share.lua' ) end
local SiteYear = dofile( '../SiteYear.lua' )

local passed, failed = 0, 0
local function check( ok, what )
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print( 'FAIL ' .. what )
	end
end
local function has( s, needle, what )
	check( s:find( needle, 1, true ) ~= nil, ( what or 'contains' ) .. ': ' .. needle )
end
local function lacks( s, needle, what )
	check( s:find( needle, 1, true ) == nil, ( what or 'lacks' ) .. ': ' .. needle )
end

-- ── A small JSON reader, enough for the fixture ──────────────────────────
local function decode( text )
	local pos = 1
	local value
	local function ws()
		pos = text:find( '[^%s]', pos ) or #text + 1
	end
	local function str()
		local stop = text:find( '"', pos + 1, true )
		local s = text:sub( pos + 1, stop - 1 )
		pos = stop + 1
		return s
	end
	function value()
		ws()
		local c = text:sub( pos, pos )
		if c == '{' then
			local obj = {}
			pos = pos + 1
			ws()
			if text:sub( pos, pos ) == '}' then pos = pos + 1; return obj end
			while true do
				ws()
				local k = str()
				ws(); pos = pos + 1 -- the colon
				obj[ k ] = value()
				ws()
				local sep = text:sub( pos, pos ); pos = pos + 1
				if sep == '}' then return obj end
			end
		elseif c == '[' then
			local arr = { n = 0 }
			pos = pos + 1
			ws()
			if text:sub( pos, pos ) == ']' then pos = pos + 1; return arr end
			while true do
				arr.n = arr.n + 1
				arr[ arr.n ] = value()
				ws()
				local sep = text:sub( pos, pos ); pos = pos + 1
				if sep == ']' then return arr end
			end
		elseif c == '"' then
			return str()
		elseif text:sub( pos, pos + 3 ) == 'null' then
			pos = pos + 4
			return nil
		elseif text:sub( pos, pos + 3 ) == 'true' then
			pos = pos + 4
			return true
		elseif text:sub( pos, pos + 4 ) == 'false' then
			pos = pos + 5
			return false
		end
		local n = text:match( '^-?[%d.]+', pos )
		pos = pos + #n
		return tonumber( n )
	end
	return value()
end

local fh = assert( io.open( 'stats-fixture.json' ) )
local fixture = decode( fh:read( '*a' ) )
fh:close()

-- ── stats() against the shared fixture ───────────────────────────────────
for i = 1, fixture.stats.n do
	local case = fixture.stats[ i ]
	local vals = {}
	for j = 1, case.vals.n do vals[ j ] = case.vals[ j ] end
	local s = SiteYear.stats( vals )
	check( s.height.value == case.height[ 1 ] and s.height.index == case.height[ 2 ], case.name .. ': height' )
	check( s.drop.value == case.drop[ 1 ] and s.drop.from == case.drop[ 2 ], case.name .. ': drop' )
	local want = {}
	for j = 1, case.hills.n do want[ j ] = tostring( case.hills[ j ] ) end
	local got = {}
	for j, h in ipairs( s.hills ) do got[ j ] = tostring( h ) end
	check( table.concat( got, ',' ) == table.concat( want, ',' ), case.name .. ': hills ' .. table.concat( got, ',' ) )
	check( s.total == case.total, case.name .. ': total ' .. s.total )
end

-- ── share() in words ─────────────────────────────────────────────────────
for _, c in ipairs{
	{ 849, 4010, 'more than a fifth' }, { 820, 4010, 'a fifth' }, { 2444, 14292, 'one in six' }, { 1223, 3474, 'more than a third' },
	{ 721, 2397, 'nearly a third' }, { 13273, 36446, 'more than a third' }, { 1, 2, 'half' },
	{ 3, 4, 'three quarters' }, { 1, 40, 'one in 40' }, { 99, 100, 'nearly all' }, { 5, 5, 'all' },
	-- The band near nine in ten (2026-12-06): 318 of 344 was "more than three quarters".
	{ 318, 344, 'nine in ten' }, { 4, 5, 'four in five' }, { 95, 100, 'more than nine in ten' },
} do
	check( SiteYear.share( c[ 1 ], c[ 2 ] ) == c[ 3 ],
		('share(%d, %d) = %s, got %s'):format( c[ 1 ], c[ 2 ], c[ 3 ], tostring( SiteYear.share( c[ 1 ], c[ 2 ] ) ) ) )
end
check( SiteYear.share( 0, 10 ) == nil, 'share of nothing is nil' )
check( SiteYear.share( 5, 0 ) == nil, 'share of an empty whole is nil' )

-- ── The page, from the January to November figures ───────────────────────
_G.FRAME.args = { year = '2026' }
local page = SiteYear.page( _G.FRAME )
has( page, '2026, the ride' )
has( page, 'data-sy-months="2749,2732,2552,5497,4069,6384,8710,8287,11372,9983,9862"' )
has( page, 'data-sy-track="site"' )
has( page, 'Edits by people each month: January 2,749, February 2,732' )
has( page, '>11,372<' )
has( page, 'edits in September, the peak' )
has( page, '>1,428<' )
has( page, 'fewer edits, April to May' )
has( page, 'April, July and September' )
has( page, '>72,197<' )
has( page, 'edits, January to November' )
has( page, 'uploaded, more than a third of our files' )
has( page, '739' )
has( page, 'We left out the 130,218 edits our bots made, which would have more than doubled the total.' )
has( page, 'Counted up to 30 November 2026.' )
has( page, 'New attractions for 2026' )
has( page, '[[Coasterpedia:Guide to ride types|Open the guide]]' )
has( page, '[https://developer.coasterpedia.net Developer portal]' )
has( page, '6,471 new articles' )
has( page, '[[2026|What opened in 2026]]' )
has( page, 'More than a fifth of our roller coaster articles' )
has( page, 'One in six of our ride articles' )
has( page, 'More than a third of our water slide articles' )
has( page, 'Nearly a third of our park articles' )
has( page, 'sy-tile--park' )
has( page, 'And 1,234 other pages that aren’t about an attraction or park.' )
has( page, 'data-sy-mine="1"' )
has( page, 'data-sy-people-edits="72197"' )
has( page, 'This could be your ride' )
has( page, 'returnto=Coasterpedia:2026 Create an account]' )
has( page, 'returnto=Coasterpedia:2026 Sign in]' )
has( page, 'your 2027 starts with that first edit' )
lacks( page, 'Thanks for riding', 'no closing thanks heading' )
has( page, 'Editors sent each other 255 thanks in 2026.' )
has( page, '[https://ko-fi.com/coasterpedia support us on Ko-fi]' )
lacks( page, 'this year', 'the page is read the year after' )
has( page, 'The ups and downs of 2026 showing' )
has( page, '[[Coasterpedia:Countries#Map|Open the map]]' )
has( page, '[[Category:Year on Coasterpedia]]' )
lacks( page, '<table', 'no tables' )
lacks( page, '<svg', 'no SVG: the Sanitizer would strip it' )
lacks( page, '<section', 'no <section>: Parsoid reads it as an extension tag' )
local cards = select( 2, page:gsub( 'class="sy%-feature"', '' ) )
check( cards == 16, 'sixteen feature cards, got ' .. cards )
has( page, '[[File:Coasterpedia 2026 units light.png|800px|link=|alt=]]' )
has( page, '[[File:Coasterpedia 2026 units dark.png|800px|link=|alt=]]' )
check( select( 2, page:gsub( 'sy%-feature__shot%-%-themed', '' ) ) == 15, 'fifteen cards with both themes' )
check( select( 2, page:gsub( 'sy%-feature__shot t%-photo%-placeholder', '' ) ) == 1, 'the wizard card holds a placeholder' )
lacks( page, 'Coasterpedia 2026 wizard', 'no link to a missing screenshot' )

-- ── A full year, and an edge or two ──────────────────────────────────────
local full = dofile( 'figures-fixture.lua' )
full.through = '2026-12-31'
full.edits = { 2749, 2732, 2552, 5497, 4069, 6384, 8710, 8287, 11372, 9983, 9862, 7000 }
full.botEdits = 20000
DATA[ 'Module:SiteYear/2026' ] = full
page = SiteYear.page( _G.FRAME )
lacks( page, 'Counted up to', 'a full year says nothing about when it was counted' )
has( page, 'edits, January to December' )
has( page, 'which would have added 25% to the total.' )

-- The real figures render, whatever they are.
DATA[ 'Module:SiteYear/2026' ] = dofile( '../SiteYear/2026.lua' )
page = SiteYear.page( _G.FRAME )
lacks( page, 'Counted up to', 'the real count covers the whole year' )
has( page, 'edits, January to December' )
DATA[ 'Module:SiteYear/2026' ] = nil

_G.FRAME.args = { year = '2031' }
has( SiteYear.page( _G.FRAME ), 'no figures for 2031', 'a year with no figures says so' )

-- ── The main page card ───────────────────────────────────────────────────
_G.FRAME.args = { year = '2026' }
local card = SiteYear.card( _G.FRAME )
has( card, '<!--ts:Module:SiteYear/styles.css-->' )
has( card, '[[Coasterpedia:2026|2026, the ride]]' )
has( card, 'Our year of 72,197 edits, drawn as a roller coaster.' )
has( card, '[[Coasterpedia:2026|Take the ride]]' )
has( card, 'sy-promo sy-promo--track', 'the uploaded track marks the card' )
has( card, '[[File:Coasterpedia 2026 banner.svg|1000px|link=|alt=Edits by people each month: January 2,749, February 2,732,' )
has( card, 'November 9,862.]]', 'the alt gives every month' )
-- September is month 9 of 11: 108 + 8 × 784 / 10 = 735.2 of 1000, as the script prints.
has( card, 'left:73.5%', 'the peak label sits over September' )
has( card, 'September: 11,372 edits</span>' )

-- Before the banner file is uploaded, the card is words alone.
local withFiles = mw.title.new
mw.title.new = function( t, ns )
	local o = withFiles( t, ns )
	if ns == 'File' and t:find( 'banner', 1, true ) then
		o.file = { exists = false }
	end
	return o
end
card = SiteYear.card( _G.FRAME )
mw.title.new = withFiles
has( card, 'class="sy-promo"', 'no track class without the file' )
lacks( card, 'banner.svg', 'no link to a missing banner' )
lacks( card, 'sy-promo__peak', 'no peak label without the track' )
has( card, '[[Coasterpedia:2026|Take the ride]]' )

print( ( '%d passed, %d failed' ):format( passed, failed ) )
os.exit( failed == 0 and 0 or 1 )
