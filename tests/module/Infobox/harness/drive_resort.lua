-- Module:Infobox/resort -- the Cargo write, the parks_list parse, and the
-- query-driven render. Run from this directory:  lua5.4 drive_resort.lua
--
-- The real Module:CargoUtils is loaded rather than the harness stub: parsing
-- [[X|Y]] into a target and a label IS what is under test here, and the stub
-- has no stripLink at all. henv brings the real Module:Infobox/typed with it,
-- so the #cargo_declare this module emits is the one typed.lua would emit.
require( 'henv' )

local CARGOUTILS = '../../CargoUtils.lua'
local SRC        = '../../Infobox/resort.lua'
local BASE       = '../../Infobox.lua'

package.preload[ 'Module:Infobox' ] = function() return dofile( BASE ) end
package.preload[ 'Module:Infobox/typed' ] =
	function() return dofile( '../../Infobox/typed.lua' ) end

-- cargo.query is scripted per case; cargo.store keeps tenv's capture.
_G.__CARGO_QUERIES = {}
_G.__QUERY_REPLIES = {}
mw.ext.cargo.query = function( tables, fields, args )
	table.insert( _G.__CARGO_QUERIES, { tables = tables, fields = fields, args = args } )
	local reply = table.remove( _G.__QUERY_REPLIES, 1 )
	return reply or {}
end

package.preload[ 'Module:CargoUtils' ] = function() return dofile( CARGOUTILS ) end

-- fullText is how the module spots the declaring page; tenv's title has none.
_G.__HARNESS_TITLE = 'Harness Test Page'
_G.__HARNESS_NS    = 0
mw.title.getCurrentTitle = function()
	local text = _G.__HARNESS_TITLE
	local ns   = _G.__HARNESS_NS
	return {
		text      = text:gsub( '^Template:', '' ),
		namespace = ns,
		fullText  = text,
	}
end

local Resort = dofile( SRC )

-- ── assertions ──────────────────────────────────────────────────────────────
local failures, checks = 0, 0

local function check( label, got, want )
	checks = checks + 1
	if got ~= want then
		failures = failures + 1
		print( string.format( 'FAIL  %s\n        got:  %s\n        want: %s',
			label, tostring( got ), tostring( want ) ) )
	else
		print( 'ok    ' .. label )
	end
end

local function contains( label, haystack, needle )
	checks = checks + 1
	if type( haystack ) == 'string' and haystack:find( needle, 1, true ) then
		print( 'ok    ' .. label )
	else
		failures = failures + 1
		print( string.format( 'FAIL  %s\n        %s\n        not found in: %s',
			label, needle, tostring( haystack ) ) )
	end
end

local function reset( title, ns, replies )
	_G.__HARNESS_TITLE  = title
	_G.__HARNESS_NS     = ns
	_G.__CARGO_ROWS     = {}
	_G.__CARGO_QUERIES  = {}
	_G.__QUERY_REPLIES  = replies or {}
	_G.__PP_LOG         = {}
end

local function render( args )
	return Resort.main( { args = args } )
end

-- ── 1. the parse ────────────────────────────────────────────────────────────
print( '\n-- parseParksList --' )

local entries = Resort._parseParksList(
	"*[[Alton Towers]]\n* [[Alton Towers Waterpark|Waterpark]]\n" ..
	"*[[Liseberg]] \n\n* [[X]] (opening 2027)\n* Not a link\n" )

check( 'entry count',            #entries,            5 )
check( 'bare link target',       entries[1].target,   'Alton Towers' )
check( 'bare link has no label', entries[1].display,  nil )
check( 'piped target',           entries[2].target,   'Alton Towers Waterpark' )
check( 'piped label kept',       entries[2].display,  'Waterpark' )
check( 'trailing space trimmed', entries[3].target,   'Liseberg' )
check( 'trailing text target',   entries[4].target,   'X' )
check( 'trailing text label',    entries[4].display,  'X (opening 2027)' )
check( 'plain text no target',   entries[5].target,   nil )
check( 'plain text keeps text',  entries[5].display,  'Not a link' )

-- ── 2. the write, from a wrapper template page ──────────────────────────────
print( '\n-- store: wrapper template page (ns 10) --' )

-- reply 1 is resolvePageTitles' single _pageData read.
reset( 'Template:Alton Towers Resort', 10, { {
	{ Title = 'Alton Towers', PageName = 'Alton Towers' },
	{ Title = 'Alton Towers Waterpark', PageName = 'Alton Towers Waterpark' },
} } )

render( {
	resort_name = 'Alton Towers Resort',
	parks_list  = '*[[Alton Towers]]\n*[[Alton Towers Waterpark|Waterpark]]',
} )

check( 'two rows stored',  #_G.__CARGO_ROWS,                    2 )
check( 'table',            _G.__CARGO_ROWS[1].table,            'Resorts' )
check( 'resort named once',_G.__CARGO_ROWS[1].data.Resort,      'Alton Towers Resort' )
check( 'park is bare',     _G.__CARGO_ROWS[1].data.Park,        'Alton Towers' )
check( 'ordering 1',       _G.__CARGO_ROWS[1].data.Ordering,    1 )
check( 'ordering 2',       _G.__CARGO_ROWS[2].data.Ordering,    2 )
check( 'label stored',     _G.__CARGO_ROWS[2].data.Display,     'Waterpark' )
check( 'one resolve read', #_G.__CARGO_QUERIES,                 1 )

print( '\n-- store: redirect resolved at write time --' )
reset( 'Template:Cedar Point resort', 10, { {
	{ Title = 'Cedar Point Shores Waterpark', PageName = 'Cedar Point Shores' },
} } )
render( {
	resort_name = 'Cedar Point Resort',
	parks_list  = '*[[Cedar Point Shores Waterpark]]',
} )
check( 'stored as target', _G.__CARGO_ROWS[1].data.Park, 'Cedar Point Shores' )

print( '\n-- store: a redirect listed beside its own target --' )
reset( 'Template:Yomiuriland', 10, { {
	{ Title = 'Yomiuriland',    PageName = 'Yomiuriland' },
	{ Title = 'PokéPark Kanto', PageName = 'Yomiuriland' },
} } )
render( {
	resort_name = 'Yomiuriland',
	parks_list  = '*[[Yomiuriland]]\n*[[PokéPark Kanto]]',
} )
check( 'collapsed to one row', #_G.__CARGO_ROWS,             1 )
check( 'the resolved park',    _G.__CARGO_ROWS[1].data.Park, 'Yomiuriland' )

print( '\n-- store: two unlinked entries both survive --' )
reset( 'Template:Nowhere', 10, { {} } )
render( { resort_name = 'Nowhere', parks_list = '* One\n* Two' } )
check( 'both stored',   #_G.__CARGO_ROWS,                 2 )
check( 'ordering runs', _G.__CARGO_ROWS[2].data.Ordering, 2 )

-- ── 3. the article stores nothing ───────────────────────────────────────────
print( '\n-- article page (ns 0) --' )

reset( 'Alton Towers', 0 )
local out = render( {
	resort_name = 'Alton Towers Resort',
	parks_list  = '*[[Alton Towers]]\n*[[Alton Towers Waterpark|Waterpark]]',
} )

check( 'no rows from an article', #_G.__CARGO_ROWS,   0 )
check( 'no queries either',       #_G.__CARGO_QUERIES, 0 )
contains( 'header unchanged', out, 'Part of Alton Towers Resort' )
contains( 'list rendered as today', out, '*[[Alton Towers]]' )

-- ── 4. the declaring page ───────────────────────────────────────────────────
print( '\n-- Template:Resort side box --' )

reset( 'Template:Resort side box', 10 )
local declared = render( {} )

check( 'no box rendered',  declared:find( 'Part of' ), nil )
check( 'no rows stored',   #_G.__CARGO_ROWS,           0 )
contains( 'declares Resorts', table.concat( _G.__PP_LOG, '\n' ),
	'{{#cargo_declare:_table=Resorts' )
contains( 'Park is a Page', table.concat( _G.__PP_LOG, '\n' ), '|Park=Page' )
contains( 'Ordering is an Integer', table.concat( _G.__PP_LOG, '\n' ), '|Ordering=Integer' )

-- ── 5. the query path: no parks_list, member park ───────────────────────────
print( '\n-- query-driven render --' )

reset( 'Alton Towers Waterpark', 0, {
	-- findAllTitlesForPage
	{ { PageTitle = 'Alton Towers Waterpark' } },
	-- the wrapper that named it
	{ { Source = 'Template:Alton Towers Resort' } },
	-- its rows
	{
		{ Resort = 'Alton Towers Resort', Park = 'Alton Towers',          Display = '',          Ordering = '1' },
		{ Resort = 'Alton Towers Resort', Park = 'Alton Towers Waterpark', Display = 'Waterpark', Ordering = '2' },
	},
} )

out = render( {} )

contains( 'resort name from the row', out, 'Part of Alton Towers Resort' )
contains( 'bare sibling linked',      out, '* [[Alton Towers]]' )
contains( 'label reapplied',          out, '* [[Alton Towers Waterpark|Waterpark]]' )
check( 'grouped by wrapper page', _G.__CARGO_QUERIES[3].args.where,
	'_pageName = "Template:Alton Towers Resort"' )
check( 'ordered by Ordering', _G.__CARGO_QUERIES[3].args.orderBy, 'Ordering' )

-- ── 6. the query path: page is in no resort ─────────────────────────────────
print( '\n-- non-member page --' )

reset( 'Blackpool Pleasure Beach', 0, {
	{ { PageTitle = 'Blackpool Pleasure Beach' } },
	{},
} )
out = render( {} )
contains( 'falls back to unknown', out, 'Part of unknown' )
check( 'no third query', #_G.__CARGO_QUERIES, 2 )

-- ── 7. an entry with no link survives the round trip ────────────────────────
print( '\n-- unlinked member --' )
check( 'renders as plain text',
	Resort._renderParksList( { { Park = '', Display = 'Some Waterpark' } } ),
	'* Some Waterpark' )

print( string.format( '\n%d checks, %d failures', checks, failures ) )
os.exit( failures == 0 and 0 or 1 )
