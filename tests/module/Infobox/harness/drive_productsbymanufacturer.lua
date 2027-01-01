-- Module:ProductsByManufacturer — the manufacturer product card grid.
-- Sections, ordering, subtitle rule, badges, installation counting and the
-- empty state.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

package.preload[ 'Module:Infobox/product/common' ] = function()
	return dofile( '../../Infobox/product/common.lua' )
end
package.preload[ 'Module:Infobox/typed' ] = function()
	return dofile( '../../Infobox/typed.lua' )
end
package.preload[ 'Module:Maps' ] = function()
	-- renderData is the live path (Gadget:AtlasMap); render() is the Cargo map
	-- only Module:Maps/Examples still calls. Both return the same marker so a
	-- driver asserting on placement does not care which one ran.
	return { render = function() return 'MAP' end,
	         renderData = function() return 'MAP' end,
	         renderPoints = function() return 'MAP' end }
end
package.preload[ 'Module:Hatnote' ] = function()
	return { _hatnote = function( text ) return 'HATNOTE(' .. text .. ')' end }
end
-- The real CargoUtils, not tenv's one-function stub: the WHERE clauses and the
-- link/list splitting this module leans on are the integration worth exercising.
package.preload[ 'Module:CargoUtils' ] = function()
	return dofile( '../../CargoUtils.lua' )
end

-- ── Cargo mock ───────────────────────────────────────────────────────────────
-- PRODUCTS keys the three product tables; ATTRACTIONS keys the three attraction
-- tables with pre-grouped { P = <Product string>, N = <count> } rows, which is
-- what `GROUP BY Product` hands back.
local PRODUCTS, ATTRACTIONS, REDIRECTS, EXISTING, QUERIES

local function resetCargo()
	PRODUCTS, ATTRACTIONS, REDIRECTS, EXISTING, QUERIES = {}, {}, nil, {}, {}
end

mw.ext.cargo.query = function( tbl, fields, opts )
	table.insert( QUERIES, { table = tbl, fields = fields, opts = opts } )
	-- ProductRoster.unwritten's existence check. EXISTING holds titles, or
	-- { title, redirect target } pairs.
	if tbl == '_pageData' and fields == '_pageTitle=Title,_pageNameOrRedirect=Target' then
		local out = {}
		for _, t in ipairs( EXISTING ) do
			if type( t ) == 'table' then table.insert( out, { Title = t[ 1 ], Target = t[ 2 ] } )
			else table.insert( out, { Title = t, Target = t } ) end
		end
		return out
	end
	if tbl == '_pageData' then
		local out = {}
		for _, t in ipairs( REDIRECTS or {} ) do table.insert( out, { PageTitle = t } ) end
		return out
	end
	if PRODUCTS[ tbl ] ~= nil then return PRODUCTS[ tbl ] end
	local groups = ATTRACTIONS[ tbl ] or {}
	-- A per-page read: each { Value, N } group becomes N attractions.
	if fields:find( '^_pageID=Page,' ) then
		local out, id = {}, 0
		for _, g in ipairs( groups ) do
			for _ = 1, tonumber( g.N ) do
				id = id + 1
				table.insert( out, { Page = tostring( id ), Value = g.Value } )
			end
		end
		return out
	end
	-- A grouped read, case-blind as MariaDB's collation is: spellings differing
	-- only in case share one bucket, filed under the last spelling seen.
	local out, byKey = {}, {}
	for _, g in ipairs( groups ) do
		local key = g.Value:lower()
		if byKey[ key ] then
			byKey[ key ].N = tostring( tonumber( byKey[ key ].N ) + tonumber( g.N ) )
			byKey[ key ].Value = g.Value
		else
			byKey[ key ] = { Value = g.Value, N = g.N }
			table.insert( out, byKey[ key ] )
		end
	end
	return out
end

local PAGE = { text = 'Zamperla', prefixedText = 'Zamperla', namespace = 0, id = 7001 }
mw.title.getCurrentTitle = function() return PAGE end

local M = dofile( '../../ProductsByManufacturer.lua' )

local function run( args )
	QUERIES = {}
	return M.main( {
		args = args or {},
		extensionTag = function( _, t ) return '<' .. t.name .. ' src=' .. t.args.src .. '/>' end,
	} )
end

-- Cargo hands back rows keyed by the query's ALIASES, not the column names --
-- which is why the _pageData branch above answers PageTitle. The fixtures below
-- are written as table rows, so rename the two columns Module:ProductRoster
-- aliases; Name, Image, Status and Type ask for themselves.
local function product( t )
	t.Page, t._pageTitle = t._pageTitle, nil
	t.Variants, t.Variant_Count = t.Variant_Count, nil
	return t
end
-- Module:LinkTally groups as `Product=Value, COUNT(DISTINCT _pageID)=N`.
local function group( str, n ) return { Value = str, N = tostring( n ) } end

-- ── The empty state ──────────────────────────────────────────────────────────

resetCargo()
local out = run()
check( 'nothing migrated renders nothing', out == '', '[' .. tostring( out ) .. ']' )

-- ── Sections, order, and the card ────────────────────────────────────────────

resetCargo()
PRODUCTS[ 'Ride_Products' ] = {
	product{ _pageTitle = "Disk'O (Zamperla product)", Name = "Disk'O",
		Image = 'Crazy Surfer.jpg', Status = 'in production',
		Type = 'Pendulum', Variant_Count = '6' },
	product{ _pageTitle = 'Air Race (Zamperla product)', Name = 'Air Race',
		Image = 'Air Race.jpg', Status = 'in production', Type = 'Aerial' },
	product{ _pageTitle = 'Power Surge (Zamperla product)', Name = 'Power Surge',
		Status = 'discontinued', Type = 'Rotating', Variant_Count = '2' },
}
PRODUCTS[ 'Roller_Coaster_Products' ] = {
	product{ _pageTitle = 'Volare (Zamperla product)', Name = 'Volare',
		Image = 'Volare.jpg', Status = 'in production',
		Type = 'Flying', Fallback = 'Steel' },
}
ATTRACTIONS[ 'Rides' ] = {
	group( "[[Disk'O (Zamperla product)|Disk'O]]", 88 ),
	group( "[[Disk'O (Zamperla product)]] / [[Power Surge (Zamperla product)]]", 3 ),
	group( '[[Air Race (Zamperla product)]]', 34 ),
	group( '[[Power Surge (Zamperla product)]]', 14 ),
}
ATTRACTIONS[ 'Roller_Coasters' ] = { group( '[[Volare (Zamperla product)]]', 9 ) }

out = run()

-- The cards are Module:PhotoGrid's now, so the stylesheet is its, and it is
-- emitted per grid rather than once at the top -- the first section starts with
-- its heading and the notice. What still has to hold is that the styles reach
-- the page ahead of the markup they style.
check( 'each grid pulls its stylesheet in ahead of itself',
	out:find( '<templatestyles src=Module:PhotoGrid/styles.css/><div class="cp-pgrid">', 1, true ) ~= nil )
check( 'notice sits under the first heading, not above it',
	out:find( '\n== Coaster products ==\nHATNOTE(', 1, true ) ~= nil )
check( 'notice rendered once', select( 2, out:gsub( 'HATNOTE%(', '' ) ) == 1 )

check( 'coaster section heading', out:find( '\n== Coaster products ==\n', 1, true ) ~= nil )
check( 'ride section heading', out:find( '\n== Ride products ==\n', 1, true ) ~= nil )
check( 'no empty water slide section',
	out:find( 'Water slide products', 1, true ) == nil )
check( 'coaster section precedes ride section',
	out:find( 'Coaster products', 1, true ) < out:find( 'Ride products', 1, true ) )

check( 'card links through Name',
	out:find( "[[Disk'O (Zamperla product)|Disk'O]]", 1, true ) ~= nil )
check( 'photo sized and linked',
	out:find( '[[File:Crazy Surfer.jpg|400px|alt=|link=Disk\'O (Zamperla product)]]', 1, true ) ~= nil )
check( 'missing image leaves an empty photo box',
	out:find( 'cp-pgrid__photo cp-pgrid__photo--empty', 1, true ) ~= nil )

-- ── Subtitle rule: Type, then variant count ──────────────────────────────────

check( 'type and variants', out:find( 'Pendulum · 6 variants', 1, true ) ~= nil )
check( 'type alone when no variants', out:find( '>Aerial<', 1, true ) ~= nil )
check( 'never says "no variants"', out:find( 'no variants', 1, true ) == nil )
check( 'class never repeated on a card', out:find( '>Coaster ·', 1, true ) == nil )

-- ── Status ───────────────────────────────────────────────────────────────────

check( 'discontinued badge', out:find( '>Discontinued<', 1, true ) ~= nil )
-- The badge belongs to the photo, not the title: in the title it cost a second
-- title line, which is what the body's min-height would then have to reserve.
check( 'badge sits inside the photo box',
	out:find( 'class="cp-pgrid__status">Discontinued</span></div><div class="cp-pgrid__body"', 1, true ) ~= nil )
check( 'badge is not inside the title',
	out:find( 'cp%-pgrid__title[^<]*<[^>]*cp%-pgrid__status' ) == nil )
check( 'discontinued card is muted',
	out:find( 'cp-pgrid__card cp-pgrid__card--muted', 1, true ) ~= nil )
check( 'in production carries no badge',
	select( 2, out:gsub( 'cp%-pgrid__status', '' ) ) == 1 )

-- ── Installation counts ──────────────────────────────────────────────────────

check( 'counts summed across citation strings',
	out:find( "[[Disk'O (Zamperla product)#Installations|91 installations]]", 1, true ) ~= nil )
check( 'a shared citation counts for both products',
	out:find( '[[Power Surge (Zamperla product)#Installations|17 installations]]', 1, true ) ~= nil )
check( 'coaster counts come from the coaster attraction table',
	out:find( '[[Volare (Zamperla product)#Installations|9 installations]]', 1, true ) ~= nil )
-- Two per populated section, not one per product: the counts are grouped in
-- Cargo and split in Lua precisely so a 68-product manufacturer stays flat. The
-- second is the unwritten-products read, scoped by manufacturer, not product.
local attractionQueries = 0
for _, q in ipairs( QUERIES ) do
	if q.table == 'Rides' or q.table == 'Roller_Coasters' or q.table == 'Water_Slides' then
		attractionQueries = attractionQueries + 1
	end
end
check( 'two attraction queries per populated section', attractionQueries == 4,
	attractionQueries )

-- ── Singular, and nothing to link to ─────────────────────────────────────────

resetCargo()
PRODUCTS[ 'Ride_Products' ] = {
	product{ _pageTitle = 'Solo (X product)', Name = 'Solo', Status = 'in production' },
	product{ _pageTitle = 'Ghost (X product)', Name = 'Ghost', Status = 'cancelled' },
}
ATTRACTIONS[ 'Rides' ] = { group( '[[Solo (X product)]]', 1 ) }
out = run()
check( 'singular installation',
	out:find( '[[Solo (X product)#Installations|1 installation]]', 1, true ) ~= nil )
check( 'zero installations is plain text, not a link',
	out:find( 'cp-pgrid__quiet">No installations listed', 1, true ) ~= nil )
check( 'cancelled badge', out:find( '>Cancelled<', 1, true ) ~= nil )
check( 'a product with nothing to say drops its subtitle line',
	out:find( 'cp-pgrid__meta', 1, true ) == nil )
check( 'a short range never splits',
	out:find( 'Most built', 1, true ) == nil and out:find( 'wikitable', 1, true ) == nil )

-- ── Fallback subtitle, and list fields ───────────────────────────────────────

resetCargo()
PRODUCTS[ 'Water_Slide_Products' ] = {
	product{ _pageTitle = 'TWISTER (ProSlide product)', Name = 'TWISTER',
		Status = 'in production', Type = 'Funnel#Bowl', Fallback = 'Body#Tube' },
	product{ _pageTitle = 'Plain (ProSlide product)', Name = 'Plain',
		Status = 'in production', Fallback = 'Body#Mat#Tube' },
}
out = run()
check( 'list Type joined with commas', out:find( 'Funnel, Bowl', 1, true ) ~= nil )
check( 'falls back to Class only when Type is empty',
	out:find( 'Body, Mat, Tube', 1, true ) ~= nil
		and out:find( 'Body, Tube', 1, true ) == nil )
check( 'water slide heading', out:find( '\n== Water slide products ==\n', 1, true ) ~= nil )
-- The notice belongs to the first section that renders, not to the first in
-- SECTIONS: a slide-only manufacturer skips the two headings above it.
check( 'notice follows the first section that renders',
	out:find( '\n== Water slide products ==\nHATNOTE(', 1, true ) ~= nil )

-- ── Matching ─────────────────────────────────────────────────────────────────

resetCargo()
REDIRECTS = { 'Zamperla', 'Antonio Zamperla srl' }
PRODUCTS[ 'Ride_Products' ] = {
	product{ _pageTitle = 'A (Z product)', Name = 'A', Status = 'in production' },
}
run()
local productQuery
for _, q in ipairs( QUERIES ) do
	if q.table == 'Ride_Products' then productQuery = q end
end
check( 'matches each manufacturer wikilink separately',
	productQuery.opts.where:find( 'Manufacturer,"") LIKE "%[[Zamperla]]%"', 1, true ) ~= nil )
check( 'redirects to the manufacturer count too',
	productQuery.opts.where:find( 'Antonio Zamperla srl', 1, true ) ~= nil )
check( 'mainspace only', productQuery.opts.where:find( '_pageNamespace = 0', 1, true ) ~= nil )
check( 'ordered by name', productQuery.opts.orderBy == 'Name ASC' )

resetCargo()
PRODUCTS[ 'Ride_Products' ] = {
	product{ _pageTitle = 'A (Z product)', Name = 'A', Status = 'in production' },
}
run( { manufacturer = 'Mack Rides' } )
-- Asserted on the product query rather than on a _pageData one: Module:Scope
-- resolves titles for the product pages too, so the last _pageData read is the
-- installation count's, not the manufacturer's. The clause is the override.
local override
for _, q in ipairs( QUERIES ) do
	if q.table == 'Ride_Products' then override = q end
end
check( '|manufacturer= overrides the page',
	override.opts.where:find( 'Mack Rides', 1, true ) ~= nil
		and override.opts.where:find( 'Zamperla', 1, true ) == nil )

-- ── Production years (A9) ────────────────────────────────────────────────────

resetCargo()
PRODUCTS[ 'Ride_Products' ] = {
	product{ _pageTitle = 'Ran (X product)', Name = 'Ran', Status = 'discontinued', Type = 'Spinning',
		Introduced = '1984-01-01', Discontinued = '2003-01-01', IntroducedEdtf = '1984', DiscontinuedEdtf = '2003' },
	product{ _pageTitle = 'Still (X product)', Name = 'Still', Status = 'in production', Type = 'Flat',
		Introduced = '1999-05-01', IntroducedEdtf = '1999-05' },
	product{ _pageTitle = 'Unsure (X product)', Name = 'Unsure', Status = 'discontinued', Type = 'Flat',
		IntroducedEdtf = '[..1975]', Discontinued = '1990-01-01', DiscontinuedEdtf = '1990' },
	product{ _pageTitle = 'Gone (X product)', Name = 'Gone', Status = 'discontinued', Type = 'Flat',
		DiscontinuedEdtf = '2010' },
}
out = run()
local asked
for _, q in ipairs( QUERIES ) do if q.table == 'Ride_Products' and q.fields:find( 'Variants', 1, true ) then asked = q end end
check( 'the roster asks for the product dates', asked and asked.fields:find( 'Introduced_EDTF=IntroducedEdtf', 1, true ) ~= nil,
	asked and asked.fields )
check( 'a full run reads as a span', out:find( 'Spinning · 1984–2003', 1, true ) ~= nil, out )
check( 'only a start reads as introduced', out:find( 'Flat · Introduced 1999', 1, true ) ~= nil )
check( 'never a bare open span', out:find( '1999–', 1, true ) == nil )
check( 'an uncertain start as written', out:find( '1975 or earlier – 1990', 1, true ) ~= nil )
check( 'only an end reads as discontinued', out:find( 'Flat · Discontinued 2010', 1, true ) ~= nil )

-- ── A long range: most built as cards, everything in a table ─────────────────

resetCargo()
PRODUCTS[ 'Water_Slide_Products' ] = {}
ATTRACTIONS[ 'Water_Slides' ] = {}
for i = 1, 17 do
	local name = ( 'Slide %02d' ):format( i )
	table.insert( PRODUCTS[ 'Water_Slide_Products' ], product{
		_pageTitle = name .. ' (W product)', Name = name, Image = name .. '.jpg',
		Status = i == 17 and 'discontinued' or 'in production',
		Type = i == 1 and 'Funnel#Bowl' or '', Fallback = 'Tube' } )
	-- Slide 17 the most built, then 16, 15 …: the reverse of name order.
	table.insert( ATTRACTIONS[ 'Water_Slides' ], group( '[[' .. name .. ' (W product)]]', i ) )
end
-- Linked and unwritten; a bare name; a misspelt link to a written product;
-- another firm's page that exists.
table.insert( ATTRACTIONS[ 'Water_Slides' ], group( '[[Train (W product)|Train]]', 28 ) )
table.insert( ATTRACTIONS[ 'Water_Slides' ], group( 'Bare Name', 9 ) )
table.insert( ATTRACTIONS[ 'Water_Slides' ], group( '[[Slide 03 (W prodcut)|Slide 03]]', 2 ) )
table.insert( ATTRACTIONS[ 'Water_Slides' ], group( '[[Slide 04]]', 1 ) )
table.insert( ATTRACTIONS[ 'Water_Slides' ], group( '[[Elsewhere (Y product)]]', 3 ) )
EXISTING = { 'Elsewhere (Y product)' }
out = run()

check( 'long range splits', out:find( '\n=== Most built ===\n', 1, true ) ~= nil
	and out:find( '\n=== Full range ===\n', 1, true ) ~= nil )
check( 'notice under the class heading, above the split',
	out:find( '\n== Water slide products ==\nHATNOTE(', 1, true ) ~= nil
		and out:find( 'HATNOTE(', 1, true ) < out:find( 'Most built', 1, true ) )
local grid = out:sub( out:find( 'Most built', 1, true ), out:find( 'Full range', 1, true ) )
check( 'eight cards above the table', select( 2, grid:gsub( 'cp%-pgrid__card"', '' ) )
	+ select( 2, grid:gsub( 'cp%-pgrid__card cp%-pgrid__card%-%-muted', '' ) ) == 8 )
check( 'cards ordered by installations',
	grid:find( 'Slide 17', 1, true ) < grid:find( 'Slide 16', 1, true )
		and grid:find( 'Slide 16', 1, true ) < grid:find( 'Slide 10', 1, true ) )
check( 'the least built is not a card', grid:find( 'Slide 09', 1, true ) == nil )

local tbl = out:sub( out:find( '<table', 1, true ), out:find( '</table>', 1, true ) )
check( 'sortable wikitable', tbl:find( 'class="wikitable sortable"', 1, true ) ~= nil )
check( 'every product is a row', select( 2, tbl:gsub( '<tr>', '' ) ) == 18 )
check( 'table in name order',
	tbl:find( 'Slide 01', 1, true ) < tbl:find( 'Slide 02', 1, true )
		and tbl:find( 'Slide 16', 1, true ) < tbl:find( 'Slide 17', 1, true ) )
check( 'fallback column headed as the infobox does', tbl:find( '<th>Class</th>', 1, true ) ~= nil )
check( 'list Type joined in the table', tbl:find( '<td>Funnel, Bowl</td>', 1, true ) ~= nil )
check( 'untyped product leaves Type empty, not the fallback',
	tbl:find( '<td></td><td>Tube</td>', 1, true ) ~= nil )
check( 'installations sort as numbers and link',
	tbl:find( '<td data-sort-value="17">[[Slide 17 (W product)#Installations|17]]</td>', 1, true ) ~= nil )
check( 'a retired product with no dates says so', tbl:find( '<td>Discontinued</td>', 1, true ) ~= nil )

local note = out:sub( ( out:find( '</table>', 1, true ) ) )
check( 'unwritten note follows the table', note:find( '\n\nNo article yet:\n', 1, true ) ~= nil )
check( 'unwritten link drops the disambiguator', note:find( '[[Train (W product)|Train]] ([[Special:WhatLinksHere/Train (W product)|28 water slides]])', 1, true ) ~= nil )
check( 'wrong links come before missing articles',
	note:find( 'Links to fix:\n', 1, true ) < note:find( 'No article yet:', 1, true ) )
check( 'unwritten products are a list in a columned box, styled once',
	note:find( 'No article yet:\n<templatestyles src=Module:ProductsByManufacturer/styles.css/><div class="cp-products__unwritten">\n* [[Train (W product)|Train]]', 1, true ) ~= nil
		and note:find( '\n</div>', 1, true ) ~= nil, note )
check( 'a bare name is not listed', note:find( 'Bare Name', 1, true ) == nil )
check( 'an existing page is not listed', note:find( 'Elsewhere', 1, true ) == nil )
check( 'a written product is not listed', note:find( 'Slide 05', 1, true ) == nil )
check( 'a misspelt link points at the product it means, not at a new article',
	note:find( '\n* [[Special:WhatLinksHere/Slide 03 (W prodcut)|2 water slides]] link to Slide 03 (W prodcut) instead of [[Slide 03 (W product)]]', 1, true ) ~= nil
		and note:find( '[[Slide 03 (W prodcut)|', 1, true ) == nil, note )
check( 'a bare title matching a product is a wrong link',
	note:find( '\n* [[Special:WhatLinksHere/Slide 04|1 water slide]] links to Slide 04 instead of [[Slide 04 (W product)]]', 1, true ) ~= nil )
check( 'a wrong link is not offered as an article',
	note:find( '[[Slide 04|', 1, true ) == nil )

-- A short range ends with the note too.
resetCargo()
PRODUCTS[ 'Ride_Products' ] = {
	product{ _pageTitle = 'Solo (X product)', Name = 'Solo', Status = 'in production' },
}
ATTRACTIONS[ 'Rides' ] = { group( '[[Solo (X product)]]', 4 ), group( '[[Mini Jets (X product)|Mini Jets]]', 26 ) }
out = run()
check( 'short range carries the note under its grid',
	out:find( '</div>', 1, true ) < out:find( 'No article yet:', 1, true )
		and out:find( '[[Mini Jets (X product)|Mini Jets]] ([[Special:WhatLinksHere/Mini Jets (X product)|26 rides]])', 1, true ) ~= nil )

-- ── Case, and another firm's product on a joint attraction ───────────────────

resetCargo()
PRODUCTS[ 'Water_Slide_Products' ] = {
	product{ _pageTitle = 'Bowl (Zamperla product)', Name = 'Bowl', Status = 'in production' },
}
ATTRACTIONS[ 'Water_Slides' ] = {
	group( '[[Bowl (Zamperla product)]]', 4 ),
	-- First letter lowercase: MediaWiki's page Bowl, so it counts and is written.
	group( '[[bowl (Zamperla product)|Bowl]]', 1 ),
	-- Lowercase, and another firm's article that exists.
	group( '[[infinity Jump (Klarer product)|Infinity Jump]]', 1 ),
	-- Another firm's product with no article, on a joint slide.
	group( '[[Cone Slide (Klarer product)|Cone Slide]]', 2 ),
	-- A disambiguator naming a former title of this firm.
	group( '[[Old Bowl (Zamperla Old product)|Old Bowl]]', 3 ),
	-- A disambiguator naming no page is a label only.
	group( '[[Train (Zamperla Group product)|Train]]', 5 ),
}
REDIRECTS = { 'Zamperla', 'Zamperla Old' }
EXISTING = { 'Bowl (Zamperla product)', 'Infinity Jump (Klarer product)', 'Klarer',
	{ 'Zamperla Old', 'Zamperla' } }
out = run()
check( 'a lowercase link counts toward the product',
	out:find( '[[Bowl (Zamperla product)#Installations|5 installations]]', 1, true ) ~= nil, out )
check( 'a lowercase link to an existing page is not listed',
	out:find( 'nfinity Jump', 1, true ) == nil and out:find( '[[bowl', 1, true ) == nil )
check( "another firm's unwritten product is not listed", out:find( 'Cone Slide', 1, true ) == nil )
check( "a product under this firm's former name is listed",
	out:find( '[[Old Bowl (Zamperla Old product)|Old Bowl]] ([[Special:WhatLinksHere/Old Bowl (Zamperla Old product)|3 water slides]])', 1, true ) ~= nil )
check( 'a disambiguator naming no page keeps the product',
	out:find( '[[Train (Zamperla Group product)|Train]] ([[Special:WhatLinksHere/Train (Zamperla Group product)|5 water slides]])', 1, true ) ~= nil )

-- ── Names that shorten to the same text ──────────────────────────────────────

resetCargo()
PRODUCTS[ 'Ride_Products' ] = {
	product{ _pageTitle = 'Solo (X product)', Name = 'Solo', Status = 'in production' },
}
ATTRACTIONS[ 'Rides' ] = {
	group( '[[Solo (X product)]]', 4 ),
	group( '[[Top Dancer]]', 5 ),
	group( '[[Top Dancer (X product)|Top Dancer]]', 2 ),
	group( '[[Top Dancer (X Group product)|Top Dancer]]', 1 ),
	group( '[[Train (X product)|Train]]', 6 ),
}
out = run()
check( 'titles sharing a name are one product with their counts summed',
	out:find( '* Top Dancer (8 rides)\n', 1, true ) ~= nil, out )
check( 'a line per title, most cited first, each a red link',
	out:find( '* Top Dancer (8 rides)\n'
		.. '** [[Special:WhatLinksHere/Top Dancer|5 rides]] link to [[Top Dancer]]\n'
		.. '** [[Special:WhatLinksHere/Top Dancer (X product)|2 rides]] link to [[Top Dancer (X product)]]\n'
		.. '** [[Special:WhatLinksHere/Top Dancer (X Group product)|1 ride]] links to [[Top Dancer (X Group product)]]', 1, true ) ~= nil )
check( 'the merged product ranks on its sum',
	out:find( 'Top Dancer (8 rides)', 1, true ) < out:find( 'Train', 1, true ) )
check( 'a name used once still drops its disambiguator',
	out:find( '* [[Train (X product)|Train]] (', 1, true ) ~= nil )

-- ── Case: Cargo groups case-blind, MediaWiki titles are not ──────────────────

resetCargo()
PRODUCTS[ 'Water_Slide_Products' ] = {
	product{ _pageTitle = 'AquaLoop (W product)', Name = 'AquaLoop', Status = 'in production' },
}
ATTRACTIONS[ 'Water_Slides' ] = {
	group( '[[AquaLoop (W product)|AquaLoop]]', 19 ),
	group( '[[AquaLoop (W Product)|AquaLoop]]', 1 ),
}
out = run()
check( 'the product counts only links to its own title',
	out:find( '[[AquaLoop (W product)#Installations|19 installations]]', 1, true ) ~= nil, out )
check( 'a link differing in case is one link to fix, not twenty',
	out:find( '* [[Special:WhatLinksHere/AquaLoop (W Product)|1 water slide]] links to AquaLoop (W Product) instead of [[AquaLoop (W product)]]', 1, true ) ~= nil )

print( ( '\n%d passed, %d failed' ):format( pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
