-- Module:Infobox/park company — the aggregate counts, the map and the browser
-- links on an operator page, all of which are keyed on the company's page
-- title. The case that matters is a rename: the parks still link the old
-- title, so every figure reads zero unless the page asks under every title
-- that reaches it.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

-- env.lua carries no mw.uri; the module builds its browser links with it.
mw.uri = mw.uri or {}
mw.uri.encode = mw.uri.encode or function( str, enctype )
	if enctype == 'WIKI' then return ( str:gsub( ' ', '_' ) ) end
	return ( str:gsub( '[^%w%-%._~]', function( c )
		if c == ' ' then return '+' end
		return string.format( '%%%02X', string.byte( c ) )
	end ) )
end

package.preload[ 'Module:Infobox/typed' ] = function()
	return dofile( '../../Infobox/typed.lua' )
end
-- renderData is the live path (Gadget:AtlasMap). The spec it was handed is
-- captured rather than rendered: the map's match values are the thing under
-- test, and they never reach the HTML.
local MAP_SPEC
package.preload[ 'Module:Maps' ] = function()
	return { renderData = function( _, spec ) MAP_SPEC = spec; return 'MAP' end }
end
-- The real CargoUtils: the module builds its WHERE clauses with
-- buildWikilinkMatchClause and resolves redirects with findAllTitlesForPage.
package.preload[ 'Module:CargoUtils' ] = function()
	return dofile( '../../CargoUtils.lua' )
end

-- ── Cargo mock ───────────────────────────────────────────────────────────────
-- COUNTS keys a table name to the Count it answers with; REDIRECTS is what
-- _pageData returns, and nil there means no rows, which is CargoUtils' own
-- fallback to the page's own title.
local COUNTS, REDIRECTS, QUERIES

local function resetCargo()
	COUNTS, REDIRECTS, QUERIES = {}, nil, {}
end

mw.ext.cargo.query = function( tbl, fields, opts )
	table.insert( QUERIES, { table = tbl, fields = fields, opts = opts } )
	if tbl == '_pageData' then
		local out = {}
		for _, t in ipairs( REDIRECTS or {} ) do table.insert( out, { PageTitle = t } ) end
		return out
	end
	-- The History page-title probe, which the module feeds into an IN list.
	if fields == '_pageTitle' then return {} end
	return { { Count = tostring( COUNTS[ tbl ] or 0 ) } }
end

local PAGE = { text = 'Looping Experiences', prefixedText = 'Looping Experiences',
	namespace = 0, id = 8001 }
mw.title.getCurrentTitle = function() return PAGE end

local M = dofile( '../../Infobox/park company.lua' )

local function run( args )
	QUERIES, MAP_SPEC = {}, nil
	_G.__HARNESS_NS = PAGE.namespace
	_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
	return M.main( {
		args = args or { name = 'Looping Experiences', status = 'active',
			country = 'France' },
		callParserFunction = function() return '' end,
	} )
end

local function whereFor( tbl )
	for _, q in ipairs( QUERIES ) do
		if q.table == tbl then return q.opts and q.opts.where end
	end
end

-- ── A company that has never been renamed ────────────────────────────────────

resetCargo()
COUNTS.Amusement_Parks = 21
local html = run()

check( 'the properties section renders', html:find( 'Properties on Coasterpedia', 1, true ) ~= nil )
check( 'the current count is the one Cargo answered with',
	html:find( ' 21]', 1, true ) ~= nil, html )

local where = whereFor( 'Amusement_Parks' )
check( 'both owner columns are matched',
	where:find( 'Owner', 1, true ) ~= nil and where:find( 'Operator', 1, true ) ~= nil, where )
check( 'a bare company name still counts',
	where:find( 'Owner = "Looping Experiences"', 1, true ) ~= nil, where )
check( 'so does the plain wikilink',
	where:find( '%[[Looping Experiences]]%', 1, true ) ~= nil, where )
check( 'and the piped one',
	where:find( '%[[Looping Experiences|%', 1, true ) ~= nil, where )
check( 'the whole target, not a prefix of it -- "Looping Experiences Holdings" is another company',
	where:find( '"%[[Looping Experiences%"', 1, true ) == nil, where )
check( 'main namespace only', where:find( '_pageNamespace = 0', 1, true ) ~= nil, where )

check( 'the browser link carries the company as an owner filter',
	html:find( 'owner=Looping+Experiences', 1, true ) ~= nil, html )
check( 'the link is a plainlinks external link',
	html:find( '<span class="plainlinks">[https://coasterpedia.net/wiki/Parks?', 1, true ) ~= nil, html )

check( 'the map matches attractions on Owner', MAP_SPEC ~= nil
	and MAP_SPEC.match[ 1 ].columns[ 1 ] == 'Owner', MAP_SPEC )
-- The toggle has to divide the pins the way the counts above it divide the
-- parks. "Current" here is a park the company runs that is not defunct --
-- which is not what "Operating" means on any other infobox map.
check( "the map's lifecycle axis is the counts' Current, not Operating",
	MAP_SPEC.lifecycle == 'current', MAP_SPEC.lifecycle )
-- A park with no coordinate of its own is drawn at the middle of its rides;
-- three in five park articles record none, and an operator of those had no map.
check( 'and coordinate-less parks are placed from their attractions',
	MAP_SPEC.attractionFallback == true, MAP_SPEC.attractionFallback )
check( 'the map asks for the page title',
	MAP_SPEC.match[ 1 ].values[ 1 ] == 'Looping Experiences',
	MAP_SPEC.match[ 1 ].values[ 1 ] )

-- ── The same company after a rename ──────────────────────────────────────────
-- Looping Group -> Looping Experiences. Nothing else moved: the parks still
-- carry [[Looping Group]], and that is the whole point.

resetCargo()
COUNTS.Amusement_Parks = 21
REDIRECTS = { 'Looping Experiences', 'Looping Group' }
local renamed = run()

where = whereFor( 'Amusement_Parks' )
check( 'the count matches the title the parks still link',
	where:find( '%[[Looping Group]]%', 1, true ) ~= nil, where )
check( 'and the title the page now carries',
	where:find( '%[[Looping Experiences]]%', 1, true ) ~= nil, where )
check( 'the bare-name alternative is offered for both',
	where:find( 'Owner = "Looping Group"', 1, true ) ~= nil
	and where:find( 'Operator = "Looping Group"', 1, true ) ~= nil, where )

local histWhere
for _, q in ipairs( QUERIES ) do
	if q.table == 'History,Amusement_Parks' then histWhere = q.opts.where break end
end
check( 'the former-properties count reaches the History rows under both titles',
	histWhere ~= nil and histWhere:find( '%[[Looping Group]]%', 1, true ) ~= nil
	and histWhere:find( '%[[Looping Experiences]]%', 1, true ) ~= nil, histWhere )
check( 'and qualifies them to the History table',
	histWhere:find( 'History.Name', 1, true ) ~= nil, histWhere )

check( 'the map plots the attractions under both titles too',
	MAP_SPEC ~= nil and #MAP_SPEC.match[ 1 ].values == 2, MAP_SPEC )
check( 'the History join layer follows the same titles',
	MAP_SPEC.layers[ 1 ].join.match[ 1 ].columns[ 1 ] == 'Name'
	and #MAP_SPEC.layers[ 1 ].join.match[ 1 ].values == 2,
	MAP_SPEC.layers[ 1 ].join.match[ 1 ].values )

-- The browser has no idea the page was renamed: its Owner facet is built from
-- what the parks actually say. Repeating the key is how one filter reads
-- several values, and it is what keeps the facet ticked while the old link
-- stands.
check( 'every title is repeated as its own owner key',
	renamed:find( 'owner=Looping+Experiences&owner=Looping+Group', 1, true ) ~= nil,
	renamed )
check( 'the other filter params still ride along',
	renamed:find( 'owner_history=current', 1, true ) ~= nil
	and renamed:find( 'status=operating', 1, true ) ~= nil, renamed )

-- ── One read, not one per count ──────────────────────────────────────────────

local pageDataReads = 0
for _, q in ipairs( QUERIES ) do
	if q.table == '_pageData' then pageDataReads = pageDataReads + 1 end
end
check( 'the redirect set is resolved once for the whole page',
	pageDataReads == 1, pageDataReads )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
