require( 'strict' )

--[[
Module:SiteYear

The yearly look back at Coasterpedia ("2026 on Coasterpedia", at
Coasterpedia:2026). Lua draws everything that is text, so the page reads
without JavaScript and is cached once for every reader. Gadget:SiteYear draws
the tracks into the [data-sy-track] mounts, runs the ride, and builds "Your
year" for a signed-in editor from the public API.

Figures come from Module:SiteYear/<year>, written once by
scripts/site-year.py, and the feature list from Module:SiteYear/<year>/features.
Nothing here queries Cargo. Every count is fixed to the year asked for, never
the current one: the page goes live the day after that year ends.

stats() and share() (Module:Share's) are pure and exported. The gadget repeats stats() in JS,
and both harnesses check it against the same fixture.
]]

local p = {}

local MONTHS = { 'January', 'February', 'March', 'April', 'May', 'June',
	'July', 'August', 'September', 'October', 'November', 'December' }

local TYPES = {
	{ key = 'coaster', plural = 'roller coasters', singular = 'roller coaster' },
	{ key = 'ride', plural = 'rides', singular = 'ride' },
	{ key = 'slide', plural = 'water slides', singular = 'water slide' },
	{ key = 'park', plural = 'parks', singular = 'park' },
}

local Share = require( 'Module:Share' )

local lang = mw.getContentLanguage()

local function num( n )
	return lang:formatNum( n )
end

local function ucfirst( s )
	return lang:ucfirst( s )
end

--[[
Ride terms for a run of monthly figures.
  height: the busiest month (the first, on a tie), as { value, index }
  drop:   the biggest fall from one month to the next, as { value, from };
          value 0 and no from when every month was at least as busy as the last
  hills:  the months busier than both neighbours, as a list of indexes
  total:  the sum
]]
function p.stats( vals )
	local height = { value = vals[ 1 ] or 0, index = 1 }
	local total = 0
	for i, v in ipairs( vals ) do
		total = total + v
		if v > height.value then
			height = { value = v, index = i }
		end
	end
	local drop = { value = 0 }
	for i = 1, #vals - 1 do
		local fall = vals[ i ] - vals[ i + 1 ]
		if fall > drop.value then
			drop = { value = fall, from = i }
		end
	end
	local hills = {}
	for i = 2, #vals - 1 do
		if vals[ i ] > vals[ i - 1 ] and vals[ i ] > vals[ i + 1 ] then
			table.insert( hills, i )
		end
	end
	return { height = height, drop = drop, hills = hills, total = total }
end

-- part out of whole in words: "a fifth", "nearly a third". Module:Share's.
p.share = Share.words

-- How much the bots' edits would have added: "more than doubled".
local function botEffect( people, bots )
	if people <= 0 then
		return nil
	end
	local factor = ( people + bots ) / people
	if factor >= 4 then
		return 'more than quadrupled'
	elseif factor >= 3 then
		return 'more than tripled'
	elseif factor >= 2 then
		return 'more than doubled'
	end
	return 'added ' .. math.floor( ( factor - 1 ) * 100 + 0.5 ) .. '% to'
end

local function monthList( indexes )
	local names = {}
	for _, i in ipairs( indexes ) do
		table.insert( names, MONTHS[ i ] )
	end
	return mw.text.listToText( names )
end

-- "30 November 2026" from "2026-11-30".
local function longDate( iso )
	local y, m, d = tostring( iso ):match( '^(%d%d%d%d)-(%d%d)-(%d%d)' )
	if not y then
		return tostring( iso )
	end
	return tonumber( d ) .. ' ' .. MONTHS[ tonumber( m ) ] .. ' ' .. y
end

-- Blocks are <div>, never <section>: under Parsoid <section> is Labeled
-- Section Transclusion's tag, and everything inside it disappears.
local function heading( parent, level, text, class )
	return parent:tag( 'h' .. level ):addClass( class ):wikitext( text )
end

local function stat( grid, label, value, detail )
	local cell = grid:tag( 'div' ):addClass( 'sy-stat' )
	cell:tag( 'span' ):addClass( 'sy-stat__label' ):wikitext( label )
	cell:tag( 'span' ):addClass( 'sy-stat__value' ):wikitext( value )
	cell:tag( 'span' ):addClass( 'sy-stat__detail' ):wikitext( detail )
end

-- A track mount: the gadget draws into it. The sentence inside is what a
-- reader without JavaScript gets, and the gadget keeps it for screen readers.
local function trackMount( parent, kind, vals, unit, words )
	local mount = parent:tag( 'div' )
		:addClass( 'sy-track' )
		:attr( 'data-sy-track', kind )
		:attr( 'data-sy-unit', unit )
	if vals then
		mount:attr( 'data-sy-months', table.concat( vals, ',' ) )
	end
	mount:tag( 'p' ):addClass( 'sy-track__words' ):wikitext( words )
	return mount
end

local function monthWords( vals, lead )
	local parts = {}
	for i, v in ipairs( vals ) do
		table.insert( parts, MONTHS[ i ] .. ' ' .. num( v ) )
	end
	return lead .. table.concat( parts, ', ' ) .. '.'
end

-- mw.loadData hands back read-only proxies that # and table.concat can't
-- see into (both answer as if empty), so copy them into plain tables.
local function plain( t )
	if type( t ) ~= 'table' then
		return t
	end
	local out = {}
	for k, v in pairs( t ) do
		out[ k ] = plain( v )
	end
	return out
end

local function load( year )
	local ok, data = pcall( mw.loadData, 'Module:SiteYear/' .. year )
	if not ok then
		return nil
	end
	local okF, features = pcall( mw.loadData, 'Module:SiteYear/' .. year .. '/features' )
	return plain( data ), okF and plain( features ) or {}
end

local function yearArg( frame )
	local y = tonumber( frame.args.year or ( frame:getParent() and frame:getParent().args.year ) )
	return y
end

local function hero( root, d )
	local s = p.stats( d.edits )
	local last = #d.edits
	local section = root:tag( 'div' ):addClass( 'sy-section sy-hero' )
	section:tag( 'p' ):addClass( 'sy-eyebrow' ):wikitext( 'Coasterpedia' )
	-- The page's one <h1>: the gadget's styles hide Citizen's title bar.
	heading( section, 1, d.year .. ', the ride', 'sy-title' )
	section:tag( 'p' ):addClass( 'sy-lede' ):wikitext(
		'The ups and downs of ' .. d.year .. ' showing the number of edits every month.' )
	trackMount( section, 'site', d.edits, 'edits',
		monthWords( d.edits, 'Edits by people each month: ' ) )

	local sign = section:tag( 'div' ):addClass( 'sy-sign' )
	heading( sign, 3, 'Ride stats', 'sy-sign__title' )
	local grid = sign:tag( 'div' ):addClass( 'sy-sign__grid' )
	stat( grid, 'Height', num( s.height.value ), 'edits in ' .. MONTHS[ s.height.index ] .. ', the peak' )
	if s.drop.from then
		stat( grid, 'Biggest drop', num( s.drop.value ),
			'fewer edits, ' .. MONTHS[ s.drop.from ] .. ' to ' .. MONTHS[ s.drop.from + 1 ] )
	else
		stat( grid, 'Biggest drop', '0', 'every month was busier than the last' )
	end
	stat( grid, 'Airtime hills', num( #s.hills ),
		#s.hills > 0 and monthList( s.hills ) or 'none this year' )
	stat( grid, 'Track length', num( s.total ),
		'edits, ' .. MONTHS[ 1 ] .. ( last > 1 and ( ' to ' .. MONTHS[ last ] ) or '' ) )
	local photoShare = p.share( d.photos, d.filesTotal )
	stat( grid, 'Photos taken', num( d.photos ),
		'uploaded' .. ( photoShare and ( ', ' .. photoShare .. ' of our files' ) or '' ) )
	stat( grid, 'New riders', num( d.accounts ), d.accounts == 1 and 'account created' or 'accounts created' )

	local note = 'These count edits and photos by people.'
	local effect = botEffect( s.total, d.botEdits or 0 )
	if ( d.botEdits or 0 ) > 0 and effect then
		note = note .. ' We left out the ' .. num( d.botEdits ) .. ' edits our bots made, which would have ' .. effect .. ' the total.'
	end
	if d.through and d.through ~= d.year .. '-12-31' then
		note = note .. ' Counted up to ' .. longDate( d.through ) .. '.'
	end
	sign:tag( 'p' ):addClass( 'sy-note' ):wikitext( note )
end

-- A feature's screenshot, in Citizen's light and dark themes:
-- File:Coasterpedia <year> <shot> light.png and ... dark.png, made by
-- scripts/site-year-shots.mjs. The stylesheet shows the one matching the
-- reader's theme. Until a file is uploaded, the box holds a placeholder.
local function shot( card, year, stem )
	local box = card:tag( 'div' ):addClass( 'sy-feature__shot' )
	local found = 0
	for _, theme in ipairs( { 'light', 'dark' } ) do
		local name = 'Coasterpedia ' .. year .. ' ' .. tostring( stem ) .. ' ' .. theme .. '.png'
		local t = stem and mw.title.new( name, 'File' )
		if t and t.file and t.file.exists then
			box:tag( 'div' ):addClass( 'sy-feature__img sy-feature__img--' .. theme )
				:wikitext( '[[File:' .. name .. '|800px|link=|alt=]]' )
			found = found + 1
		end
	end
	if found == 2 then
		box:addClass( 'sy-feature__shot--themed' )
	elseif found == 0 then
		box:addClass( 't-photo-placeholder' )
	end
end

local function features( root, year, list )
	if #list == 0 then
		return
	end
	local section = root:tag( 'div' ):addClass( 'sy-section sy-features' )
	heading( section, 2, 'New attractions for ' .. year, 'sy-h2' )
	section:tag( 'p' ):addClass( 'sy-sub' ):wikitext( 'Everything we opened on the site in ' .. year .. '.' )
	local grid = section:tag( 'div' ):addClass( 'sy-features__grid' )
	for _, f in ipairs( list ) do
		local outer = grid:tag( 'div' ):addClass( 'sy-feature' )
		shot( outer, year, f.shot )
		local card = outer:tag( 'div' ):addClass( 'sy-feature__body' )
		card:tag( 'span' ):addClass( 'sy-feature__month' ):wikitext( 'Opened ' .. f.month )
		card:tag( 'span' ):addClass( 'sy-feature__name' ):wikitext( f.name )
		card:tag( 'span' ):addClass( 'sy-feature__text' ):wikitext( f.text )
		local link
		if f.url then
			link = '<span class="plainlinks">[' .. f.url .. ' ' .. f.link .. ']</span>'
		elseif f.target then
			link = '[[' .. f.target .. '|' .. f.link .. ']]'
		end
		if link then
			card:tag( 'span' ):addClass( 'sy-feature__link' ):wikitext( link )
		end
	end
end

local function articles( root, d )
	local a = d.articles or {}
	local totals = d.articleTotals or {}
	local sum = a.other or 0
	for _, t in ipairs( TYPES ) do
		sum = sum + ( a[ t.key ] or 0 )
	end
	local section = root:tag( 'div' ):addClass( 'sy-section sy-articles' )
	local head = section:tag( 'div' ):addClass( 'sy-articles__head' )
	local words = head:tag( 'div' )
	heading( words, 2, num( sum ) .. ' new articles', 'sy-h2' )
	words:tag( 'p' ):addClass( 'sy-sub' ):wikitext( 'Every article started in ' .. d.year .. ' that’s still here.' )
	head:tag( 'span' ):addClass( 'sy-articles__more' ):wikitext( '[[' .. d.year .. '|What opened in ' .. d.year .. ']]' )

	local grid = section:tag( 'div' ):addClass( 'sy-articles__grid' )
	for _, t in ipairs( TYPES ) do
		local n = a[ t.key ] or 0
		local tile = grid:tag( 'div' ):addClass( 'sy-tile sy-tile--' .. t.key )
		tile:tag( 'span' ):addClass( 'sy-tile__rule' )
		local body = tile:tag( 'span' ):addClass( 'sy-tile__body' )
		body:tag( 'span' ):addClass( 'sy-tile__value' ):wikitext( num( n ) )
		body:tag( 'span' ):addClass( 'sy-tile__word' ):wikitext( n == 1 and t.singular or t.plural )
		local share = p.share( n, totals[ t.key ] )
		if share and n > 0 then
			body:tag( 'span' ):addClass( 'sy-tile__detail' )
				:wikitext( ucfirst( share ) .. ' of our ' .. t.singular .. ' articles' )
		end
	end
	if ( a.other or 0 ) > 0 then
		section:tag( 'p' ):addClass( 'sy-sub' ):wikitext(
			'And ' .. num( a.other ) .. ' other pages that ' .. ( a.other == 1 and 'isn’t' or 'aren’t' ) .. ' about an attraction or park.' )
	end
end

-- "Your year" as a logged-out reader sees it. A signed-in editor's gadget
-- replaces the contents with their own ride.
local function mine( root, d, total )
	local here = mw.title.getCurrentTitle().prefixedText
	local section = root:tag( 'div' )
		:addClass( 'sy-section sy-mine' )
		:attr( 'data-sy-mine', '1' )
		:attr( 'data-sy-year', d.year )
		:attr( 'data-sy-people-edits', total )
	section:tag( 'p' ):addClass( 'sy-eyebrow' ):wikitext( 'Your year' )
	heading( section, 2, 'This could be your ride', 'sy-title sy-title--mine' )
	trackMount( section, 'ghost', nil, 'edits', 'Every edit adds a piece of track.' )
	section:tag( 'p' ):addClass( 'sy-lede' ):wikitext(
		'If you edit Coasterpedia, sign in and we’ll draw your ' .. d.year .. ' as a ride, with your own ride stats and an on-ride photo to share.' )
	section:tag( 'p' ):addClass( 'sy-sub' ):wikitext(
		'Never edited? Everything on this page was written by people who ride these attractions. Create an account, add one you’ve been on, and your '
		.. ( d.year + 1 ) .. ' starts with that first edit.' )
	local buttons = section:tag( 'div' ):addClass( 'sy-buttons plainlinks' )
	buttons:tag( 'span' ):addClass( 'sy-button sy-button--primary' ):wikitext(
		'[' .. tostring( mw.uri.fullUrl( 'Special:CreateAccount', { returnto = here } ) ) .. ' Create an account]' )
	buttons:tag( 'span' ):addClass( 'sy-button' ):wikitext(
		'[' .. tostring( mw.uri.fullUrl( 'Special:UserLogin', { returnto = here } ) ) .. ' Sign in]' )
end

-- The page's last words, under the invitation: no heading, just two lines.
local function closing( root, d )
	local section = root:tag( 'div' ):addClass( 'sy-section sy-closing' )
	if ( d.thanks or 0 ) > 0 then
		section:tag( 'p' ):addClass( 'sy-sub' ):wikitext(
			'Editors sent each other ' .. num( d.thanks ) .. ( d.thanks == 1 and ' thank' or ' thanks' )
			.. ' in ' .. d.year .. '. If an edit helps you, you can thank the person who made it from the page’s history.' )
	end
	section:tag( 'p' ):addClass( 'sy-sub plainlinks' ):wikitext(
		'Coasterpedia has no adverts. If you’d like to help pay for running it, you can [https://ko-fi.com/coasterpedia support us on Ko-fi].' )
end

function p.page( frame )
	local year = yearArg( frame )
	local d, list
	if year then
		d, list = load( year )
	end
	if not d then
		return '<strong class="error">Module:SiteYear: no figures for ' .. tostring( year ) .. '. Run scripts/site-year.py.</strong>'
	end
	local s = p.stats( d.edits )
	local root = mw.html.create( 'div' ):addClass( 'sy' ):attr( 'data-sy-year', d.year )
	hero( root, d )
	features( root, d.year, list )
	articles( root, d )
	mine( root, d, s.total )
	closing( root, d )
	return tostring( root ) .. '[[Category:Year on Coasterpedia]]'
end

-- The track file's drawing box, as scripts/site-year-banner.mjs draws it.
-- Only used to put the peak label over the peak: change both together.
local BANNER = { w = 1000, h = 260, padX = 8, flat = 40, top = 64 }

-- Where the busiest month's crest sits in the banner image, as percentages
-- from the left and from the bottom. The busiest month is always drawn at
-- BANNER.top, and the months are spaced evenly between the two stations
-- (site-year-track.js geometry()).
local function peakAt( n, index )
	local a = BANNER.padX + BANNER.flat + 60
	local b = BANNER.w - a
	local x = n > 1 and ( a + ( index - 1 ) * ( b - a ) / ( n - 1 ) ) or ( a + b ) / 2
	-- Clamped so the label never runs off a narrow card.
	local left = math.max( 14, math.min( 86, x / BANNER.w * 100 ) )
	-- Clear of the train, which rides 14px above the rail.
	local bottom = ( BANNER.h - BANNER.top + 22 ) / BANNER.h * 100
	return ( '%.1f%%' ):format( left ), ( '%.1f%%' ):format( bottom )
end

-- The main page banner, through January: the site's ride across the card,
-- with its peak labelled, and one button. The ride is
-- File:Coasterpedia <year> banner.svg (scripts/site-year-banner.mjs), an
-- image so the main page loads no gadget, and its alt gives every month, as
-- the page's track does. Until it's uploaded the card is words alone. The
-- title's link covers the whole card, so anywhere on it opens the page.
function p.card( frame )
	local year = yearArg( frame )
	local d = year and load( year )
	if not d then
		return ''
	end
	local s = p.stats( d.edits )
	local page = 'Coasterpedia:' .. d.year
	local styles = frame:extensionTag{ name = 'templatestyles', args = { src = 'Module:SiteYear/styles.css' } }
	local card = mw.html.create( 'div' ):addClass( 'sy-promo' )
	local head = card:tag( 'div' ):addClass( 'sy-promo__head' )
	local words = head:tag( 'div' ):addClass( 'sy-promo__words' )
	words:tag( 'span' ):addClass( 'sy-promo__title' ):wikitext( '[[' .. page .. '|' .. d.year .. ', the ride]]' )
	words:tag( 'span' ):addClass( 'sy-promo__line' ):wikitext(
		'Our year of ' .. num( s.total ) .. ' edits, drawn as a roller coaster.' )
	head:tag( 'span' ):addClass( 'sy-promo__go' ):wikitext( '[[' .. page .. '|Take the ride]]' )

	local name = 'Coasterpedia ' .. d.year .. ' banner.svg'
	local file = mw.title.new( name, 'File' )
	if file and file.file and file.file.exists then
		card:addClass( 'sy-promo--track' )
		local track = card:tag( 'div' ):addClass( 'sy-promo__track' )
		track:wikitext( '[[File:' .. name .. '|1000px|link=|alt='
			.. monthWords( d.edits, 'Edits by people each month: ' ) .. ']]' )
		local left, bottom = peakAt( #d.edits, s.height.index )
		track:tag( 'span' ):addClass( 'sy-promo__peak' ):attr( 'aria-hidden', 'true' )
			:css( 'left', left ):css( 'bottom', bottom )
			:wikitext( MONTHS[ s.height.index ] .. ': ' .. num( s.height.value ) .. ' edits' )
	end
	return styles .. tostring( card )
end

return p
