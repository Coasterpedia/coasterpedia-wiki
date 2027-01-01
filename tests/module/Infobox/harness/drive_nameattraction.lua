-- End-to-end proof of past names on the real attraction modules: that the
-- numbered name family reaches Module:Infobox/coaster, /ride, /water slide and
-- /past location, that the current name (not the oldest) still drives the
-- header and Name, and that each past location stamps its own Ordering onto
-- its spells so the History rows can be joined back to it.
local H = require( 'henv' )
package.preload[ 'Module:Common' ] = function() return dofile( '../../Common.lua' ) end

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end
local function has( h, s ) return type( h ) == 'string' and h:find( s, 1, true ) ~= nil end

package.preload[ 'Module:Infobox/typed' ]  = function() return dofile( '../../Infobox/typed.lua' ) end
package.preload[ 'Module:Infobox/common' ] = function() return dofile( '../../Infobox/common.lua' ) end
package.preload[ 'Module:Maps' ]           = function() return { render = function() return 'MAP' end,
	renderData = function() return 'MAP' end,
	renderPoints = function() return 'MAP' end } end
package.preload[ 'Module:Country handler' ] = function()
	return { country = function( c ) return tostring( c ) end,
		_main = function() return 'CH' end, main = function() return 'CH' end }
end
package.preload[ 'Module:ImageGallery' ] = function()
	return setmetatable( {}, { __index = function() return function() return '' end end } )
end
package.preload[ 'Module:Infobox/tiered' ] = function()
	return dofile( 'Module_Infobox_tiered.lua' )
end
mw.ext.cargo.query = function() return {} end

local PAGE = { text = 'Turbo Jet', prefixedText = 'Turbo Jet', namespace = 0, id = 9001 }
mw.title.getCurrentTitle = function() return PAGE end

local MODULES = {
	{ 'coaster',     '../../Infobox/coaster.lua' },
	{ 'ride',        '../../Infobox/ride.lua' },
	{ 'water slide', '../../Infobox/water slide.lua' },
	-- Multitrack is a separate module writing to Roller_Coasters with
	-- noDeclare, so its wiring has to be proven independently of /coaster.
	{ 'multitrack',  '../../Infobox/coaster multitrack.lua' },
}

local function run( modPath, args, ns )
	PAGE.namespace = ns or 0
	_G.__HARNESS_NS = PAGE.namespace
	_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
	local M = dofile( modPath )
	local html = M.main( { args = args,
		callParserFunction = function() return '' end,
		preprocess = function( _, s ) return s end } )
	local history, main = {}, nil
	for _, r in ipairs( _G.__CARGO_ROWS ) do
		if r.table == 'History' then history[ #history + 1 ] = r.data
		else main = r.data end
	end
	return html, history, main
end

-- The real Turbo Jet shape, with the |name-former= this feature replaces
-- turned into a proper dated spell at the current location.
local NAMED = {
	name1 = 'Music Explosion', name1From = '2003', name1To = '2020',
	name2 = 'Turbo Jet',       name2From = '2021', name2To = 'present',
	park = 'Reece Wheatley (UK)', country = 'UK', status = 'operating', opened = '2021',
	class = 'roller',
}

for _, m in ipairs( MODULES ) do
	local kind, path = m[1], m[2]
	local html, hist, main = run( path, NAMED )

	check( kind .. ': header shows the current name, not the oldest', has( html, 'Turbo Jet' ) )
	check( kind .. ': Name stores the current name',
		main and main.Name == 'Turbo Jet', main and main.Name )
	check( kind .. ': Name_sortKey follows the current name',
		main and main.Name_sortKey == 'Turbo Jet', main and main.Name_sortKey )
	check( kind .. ': a Past names section appears once renamed',
		has( html, '>Past names<' ) )
	-- The section has to carry the same wrapper classes as the Video section it
	-- sits above, or the two do not stack flush.
	check( kind .. ': Past names is styled like the Video section',
		has( html, 'infobox__collapsible' ) and has( html, 'infobox__section--hasBackground' ) )
	check( kind .. ': but keeps its row padding, unlike Video',
		not has( html, 'infobox__section--actions infobox__section--hasBackground infobox__section--hasBackground' ) )
	check( kind .. ': the former name is on the page', has( html, 'Music Explosion' ) )
	check( kind .. ': one History row per spell', #hist == 2, #hist )
	check( kind .. ': Position 1 is the current name',
		hist[1] and hist[1].Position == 1 and hist[1].Name == 'Turbo Jet' )
	check( kind .. ': every spell is stamped location 0',
		hist[1] and hist[1].LocationOrdering == 0
			and hist[2] and hist[2].LocationOrdering == 0 )
	check( kind .. ': spells carry their dates',
		hist[2] and hist[2].Start == '2003' and hist[2]['End'] == '2020' )

	-- The unrenamed majority: |name= alone must behave exactly as before, with
	-- no section added, but still write the row the picker searches on.
	local html1, hist1, main1 = run( path,
		{ name = 'Snow Jet', park = 'Adventure Coast Southport', country = 'UK',
		  status = 'operating', opened = '2016', class = 'roller' } )
	check( kind .. ': |name= alone still names the infobox',
		has( html1, 'Snow Jet' ) and main1.Name == 'Snow Jet' )
	check( kind .. ': |name= alone adds no Past names section',
		not has( html1, '>Past names<' ) )
	check( kind .. ': |name= alone still stores one History row',
		#hist1 == 1 and hist1[1].Name == 'Snow Jet' and hist1[1].LocationOrdering == 0, #hist1 )

	-- The required check has to survive the move to the title path.
	local html0 = run( path, { park = 'Somewhere', country = 'UK', class = 'roller' } )
	check( kind .. ': a nameless article still flags the missing name', has( html0, 'is required' ) )
end

-- ── Past locations ─────────────────────────────────────────────────────────
local Past = dofile( '../../Infobox/past location.lua' )
local function past( args, ns )
	PAGE.namespace = ns or 0
	_G.__HARNESS_NS = PAGE.namespace
	_G.__CARGO_ROWS = {}
	local html = Past.main( { args = args,
		callParserFunction = function() return '' end,
		preprocess = function( _, s ) return s end } )
	local hist, loc = {}, nil
	for _, r in ipairs( _G.__CARGO_ROWS ) do
		if r.table == 'History' then hist[ #hist + 1 ] = r.data
		else loc = r.data end
	end
	return html, hist, loc
end

-- Ordering is injected by Template:Infobox past's {{#vardefineecho}} counter,
-- so the third past-location block on a page arrives as Ordering=3.
local html, hist, loc = past( {
	Ordering = '3', park = '[[Pleasureland Southport]]', country = 'UK',
	opened = '1984', closed = '2002',
	name1 = 'Himalaya', name1From = '1984', name1To = '1995',
	name2 = 'Alpine Rallye', name2From = '1996', name2To = '2002',
} )
check( 'past: Name stores the name it LEFT with, not the one it arrived with',
	loc and loc.Name == 'Alpine Rallye', loc and loc.Name )
check( 'past: Ordering still stores on the location row',
	loc and tostring( loc.Ordering ) == '3', loc and loc.Ordering )
check( 'past: one History row per spell', #hist == 2, #hist )
check( "past: spells are stamped with THIS location's ordering",
	hist[1] and hist[1].LocationOrdering == 3
		and hist[2] and hist[2].LocationOrdering == 3,
	hist[1] and hist[1].LocationOrdering )
check( 'past: both names are on the page',
	has( html, 'Himalaya' ) and has( html, 'Alpine Rallye' ) )

-- Inline, not nested: the past infobox is already a collapsible, so the name
-- rows must not bring a second collapsible wrapper of their own.
local collapsibles = select( 2, html:gsub( 'infobox__collapsible_content', '' ) )
check( 'past: name rows add no nested collapsible', collapsibles <= 1, collapsibles )

-- The unmigrated majority — every past location on the wiki today.
local html1, hist1, loc1 = past( {
	Ordering = '1', park = 'Baron Hart (UK)', country = 'UK',
	opened = '2003', closed = '2014', name = 'Music Explosion',
} )
check( 'past: bare |name= stores unchanged',
	loc1 and loc1.Name == 'Music Explosion', loc1 and loc1.Name )
check( 'past: bare |name= still displays', has( html1, 'Music Explosion' ) )
check( 'past: bare |name= stores its History row against location 1',
	#hist1 == 1 and hist1[1].LocationOrdering == 1, #hist1 )

-- A past location with no name at all must not invent one or crash.
local html2, hist2, loc2 = past( { Ordering = '2', park = 'Somewhere', country = 'UK' } )
check( 'past: a nameless location stores no name', loc2 and loc2.Name == nil, loc2 and loc2.Name )
check( 'past: a nameless location writes no History row', #hist2 == 0, #hist2 )

-- Template namespace: declare, never store.
local _, histNS = past( { Ordering = '1', name1 = 'A', name2 = 'B' }, 10 )
check( 'past: no rows written outside main namespace', #histNS == 0, #histNS )

print( string.format( '\n=== name history (attractions): %d passed, %d failed ===', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
