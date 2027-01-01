-- Module:ProductImage — the photo a product borrows from its installations,
-- and the two surfaces that show it: the product infobox image slot and the
-- manufacturer card grid. Both must reach the SAME photo.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

-- The real CargoUtils: the WHERE clauses and the link splitting are the whole
-- integration worth exercising here.
package.preload[ 'Module:CargoUtils' ] = function()
	return dofile( '../../CargoUtils.lua' )
end
package.preload[ 'Module:Infobox/typed' ] = function()
	return dofile( '../../Infobox/typed.lua' )
end
package.preload[ 'Module:Infobox/product/common' ] = function()
	return dofile( '../../Infobox/product/common.lua' )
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

-- ── Cargo mock ───────────────────────────────────────────────────────────────
-- ATTRACTIONS keys each attraction table with rows already shaped as the field
-- aliases ask for them. The WHERE is honoured only for the `Image != ""` half:
-- the wikilink LIKE is deliberately NOT emulated, so every test row comes back
-- and the module's own Lua-side matching is what decides — which is where the
-- "Volare" / "Volare II" overreach is caught.
local ATTRACTIONS, PRODUCTS, QUERIES, LEADS, LEAD_CALLS, REDIRECTS

local function reset()
	ATTRACTIONS, PRODUCTS, QUERIES, LEADS, LEAD_CALLS, REDIRECTS = {}, {}, {}, {}, {}, {}
end
reset()

mw.ext.cargo.query = function( tbl, fields, opts )
	table.insert( QUERIES, { table = tbl, fields = fields, opts = opts } )
	if fields:find( 'COUNT', 1, true ) then return { { N = '0', Count = '0' } } end
	if tbl == '_pageData' then
		-- Only the batched lookup (findAllTitlesForPages) asks for Target.
		if not fields:find( '=Target', 1, true ) then return {} end
		local out = {}
		for target, titles in pairs( REDIRECTS ) do
			for _, t in ipairs( titles ) do table.insert( out, { PageTitle = t, Target = target } ) end
		end
		return out
	end
	if PRODUCTS[ tbl ] ~= nil then return PRODUCTS[ tbl ] end

	local wantsImage = opts.where:find( 'Image IS NOT NULL', 1, true ) ~= nil
	local out = {}
	for _, row in ipairs( ATTRACTIONS[ tbl ] or {} ) do
		local hasImage = row.Image ~= nil and row.Image ~= ''
		if hasImage == wantsImage or ( hasImage and not wantsImage ) then
			table.insert( out, row )
		end
	end
	return out
end

package.preload[ 'Module:ImageGallery' ] = function()
	return {
		leadFilesFor = function( names, opts )
			table.insert( LEAD_CALLS, { names = names, opts = opts } )
			local out = {}
			for _, name in ipairs( names ) do
				if LEADS[ name ] then out[ name ] = LEADS[ name ] end
			end
			return out
		end,
	}
end

local PAGE = { text = 'Boomerang (Vekoma product)',
	prefixedText = 'Boomerang (Vekoma product)', namespace = 0, id = 7001 }
mw.title.getCurrentTitle = function() return PAGE end

local ProductImage = dofile( '../../ProductImage.lua' )

local COASTERS = 'Roller_Coasters'
local function unit( t )
	t.P = t.P or '[[Boomerang (Vekoma product)|Boomerang]]'
	return t
end
local function forBoomerang()
	return ProductImage.forProduct( 'Boomerang (Vekoma product)', { COASTERS } )
end

-- ── Pass 1: the installation that sets its own image ─────────────────────────

reset()
ATTRACTIONS[ COASTERS ] = {
	unit{ Title = 'Boomerang (Elitch Gardens)', Name = 'Boomerang',
		Image = 'Elitch.jpg', Status = 'defunct', Park = '[[Elitch Gardens]]' },
	unit{ Title = 'Zzz (Fantasilandia)', Name = 'Zzz',
		Image = 'Fanta.jpg', Status = 'operating', Park = '[[Fantasilandia]]' },
}
local entry = forBoomerang()
check( 'an operating unit outranks a defunct one, whatever the title',
	entry ~= nil and entry.file == 'Fanta.jpg', entry and entry.file )
check( 'the borrowed entry names its installation',
	entry.title == 'Zzz (Fantasilandia)' and entry.name == 'Zzz' )
check( 'one Cargo read when pass 1 answers', #QUERIES == 1, #QUERIES )

reset()
ATTRACTIONS[ COASTERS ] = {
	unit{ Title = 'Boomerang (Zoo)', Name = 'Boomerang', Image = 'Z.jpg',
		Status = 'operating' },
	unit{ Title = 'Anaconda (Luna Park)', Name = 'Anaconda', Image = 'A.jpg',
		Status = 'operating' },
}
check( 'page title breaks a tie within one status',
	forBoomerang().file == 'A.jpg' )

reset()
ATTRACTIONS[ COASTERS ] = {
	unit{ Title = 'Mystery (Somewhere)', Name = 'Mystery', Image = 'M.jpg',
		Status = '' },
}
check( 'an unrecorded status still beats no photo at all',
	forBoomerang().file == 'M.jpg' )

reset()
check( 'a product with no installations borrows nothing', forBoomerang() == nil )

-- ── Matching is on the citation, not on the LIKE ─────────────────────────────

reset()
ATTRACTIONS[ COASTERS ] = {
	unit{ Title = 'Volare II unit', Name = 'V2', Image = 'V2.jpg',
		Status = 'operating', P = '[[Volare II (Zamperla product)|Volare II]]' },
}
check( 'a row the LIKE overreached to is not credited',
	ProductImage.forProduct( 'Volare (Zamperla product)', { COASTERS } ) == nil )

reset()
ATTRACTIONS[ COASTERS ] = {
	unit{ Title = 'Double (Park)', Name = 'Double', Image = 'D.jpg',
		Status = 'operating', P = '[[Boomerang (Vekoma product)|Boomerang]] / [[Invertigo]]' },
}
local both = ProductImage.forProducts( {
	titles = { 'Boomerang (Vekoma product)', 'Invertigo' }, tables = { COASTERS } } )
check( 'one installation answers for every product it cites',
	both[ 'Boomerang (Vekoma product)' ].file == 'D.jpg'
		and both[ 'Invertigo' ].file == 'D.jpg' )

-- ── Pass 2: a documented photo ───────────────────────────────────────────────

reset()
ATTRACTIONS[ COASTERS ] = {
	unit{ Title = 'Bat (Wonderland)', Name = 'Bat', Status = 'defunct' },
	unit{ Title = 'Cobra (Walygator)', Name = 'Cobra', Status = 'operating',
		Park = '[[Walygator]]' },
}
LEADS = { [ 'Cobra (Walygator)' ] = 'File:Cobra 2019 01.jpg',
	[ 'Bat (Wonderland)' ] = 'File:Bat.jpg' }
entry = forBoomerang()
check( 'a documented photo fills in when no unit sets an image',
	entry ~= nil and entry.file == 'Cobra 2019 01.jpg', entry and entry.file )
check( 'the File: prefix is stripped for the caller', entry.file:find( 'File:' ) == nil )
check( 'candidates are asked for in status order',
	LEAD_CALLS[ 1 ].names[ 1 ] == 'Cobra (Walygator)' )
check( 'the second Cargo read only happens when pass 1 came back empty',
	#QUERIES == 2, #QUERIES )

reset()
ATTRACTIONS[ COASTERS ] = {
	unit{ Title = 'Bat (Wonderland)', Name = 'Bat', Status = 'operating' },
	unit{ Title = 'Cobra (Walygator)', Name = 'Cobra', Status = 'defunct',
		Image = 'Cobra manual.jpg' },
}
LEADS = { [ 'Bat (Wonderland)' ] = 'File:Bat.jpg' }
check( "an editor's own image= outranks a documented photo on a better unit",
	forBoomerang().file == 'Cobra manual.jpg' )
check( 'and the images pipeline is not asked at all', #LEAD_CALLS == 0 )

reset()
ATTRACTIONS[ COASTERS ] = {}
for i = 1, 9 do
	ATTRACTIONS[ COASTERS ][ i ] = unit{ Title = 'Unit ' .. i, Name = 'Unit ' .. i,
		Status = 'operating' }
end
LEADS = { [ 'Unit 9' ] = 'File:Nine.jpg' }
forBoomerang()
check( 'at most five candidates per product', #LEAD_CALLS[ 1 ].names == 5,
	#LEAD_CALLS[ 1 ].names )
check( 'a product whose best five have no photo borrows nothing',
	forBoomerang() == nil )

-- ── The caption ──────────────────────────────────────────────────────────────

check( 'the caption says which unit, and where',
	ProductImage.caption( { title = 'Boomerang (Bellewaerde)', name = 'Boomerang',
		park = '[[Bellewaerde Park]]' } )
		== '[[Boomerang (Bellewaerde)|Boomerang]] at [[Bellewaerde Park]]' )
check( 'a parkless unit is named on its own',
	ProductImage.caption( { title = 'Boomerang (Fair)', name = 'Boomerang' } )
		== '[[Boomerang (Fair)|Boomerang]]' )

-- ── The product infobox ──────────────────────────────────────────────────────

package.preload[ 'Module:ProductImage' ] = function() return ProductImage end
local Coaster = dofile( '../../Infobox/coaster product.lua' )

local ARGS = { name = 'Boomerang', status = 'in production', class = 'roller',
	manufacturer = '[[Vekoma]]' }

local function runInfobox( args, ns )
	QUERIES, LEAD_CALLS = {}, {}
	PAGE.namespace = ns or 0
	_G.__HARNESS_NS = PAGE.namespace
	_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
	local html = Coaster.main( { args = args, callParserFunction = function() return '' end } )
	local rows = {}
	for _, r in ipairs( _G.__CARGO_ROWS ) do rows[ r.table ] = r.data end
	return html, rows
end

reset()
ATTRACTIONS[ COASTERS ] = {
	unit{ Title = 'Boomerang (Bellewaerde)', Name = 'Boomerang', Image = 'Belle.jpg',
		Status = 'operating', Park = '[[Bellewaerde Park]]' },
}
local html, rows = runInfobox( ARGS )
check( 'the infobox shows the borrowed photo',
	html:find( '[[File:Belle.jpg|400px|alt=', 1, true ) ~= nil )
check( 'and credits the installation underneath it',
	html:find( '[[Boomerang (Bellewaerde)|Boomerang]] at [[Bellewaerde Park]]', 1, true ) ~= nil )
check( 'a borrowed photo is never stored as the product\'s own',
	rows[ 'Roller_Coaster_Products' ].Image == nil,
	rows[ 'Roller_Coaster_Products' ].Image )
check( 'nor is the credit stored as its caption',
	rows[ 'Roller_Coaster_Products' ].Caption == nil )

reset()
ATTRACTIONS[ COASTERS ] = {
	unit{ Title = 'Boomerang (Bellewaerde)', Name = 'Boomerang', Image = 'Belle.jpg',
		Status = 'operating' },
}
local ownArgs = {}
for k, v in pairs( ARGS ) do ownArgs[ k ] = v end
ownArgs.image = 'Official render.jpg'
html = runInfobox( ownArgs )
check( "the product's own image= wins",
	html:find( '[[File:Official render.jpg|400px|alt=', 1, true ) ~= nil
		and html:find( 'Belle.jpg', 1, true ) == nil )
local borrowQueries = 0
for _, q in ipairs( QUERIES ) do
	if q.fields:find( 'Image=Image', 1, true ) then borrowQueries = borrowQueries + 1 end
end
check( 'and costs no lookup', borrowQueries == 0, borrowQueries )

reset()
ATTRACTIONS[ COASTERS ] = {
	unit{ Title = 'Boomerang (Bellewaerde)', Name = 'Boomerang', Image = 'Belle.jpg',
		Status = 'operating' },
}
html = runInfobox( ARGS, 10 )
borrowQueries = 0
for _, q in ipairs( QUERIES ) do
	if q.fields:find( 'Image=Image', 1, true ) then borrowQueries = borrowQueries + 1 end
end
check( 'a template page borrows nothing and asks nothing', borrowQueries == 0 )

-- ── The manufacturer card grid ───────────────────────────────────────────────

PAGE.namespace = 0
local Manufacturer = dofile( '../../ProductsByManufacturer.lua' )
local function runGrid()
	QUERIES, LEAD_CALLS = {}, {}
	return Manufacturer.main( {
		args = { manufacturer = 'Vekoma' },
		extensionTag = function( _, t ) return '<' .. t.name .. '/>' end,
	} )
end

reset()
PRODUCTS[ 'Roller_Coaster_Products' ] = {
	{ Page = 'Boomerang (Vekoma product)', Name = 'Boomerang',
		Status = 'in production', Type = 'Shuttle' },
	{ Page = 'Invertigo', Name = 'Invertigo', Status = 'in production',
		Image = 'Invertigo own.jpg' },
}
ATTRACTIONS[ COASTERS ] = {
	unit{ Title = 'Boomerang (Bellewaerde)', Name = 'Boomerang', Image = 'Belle.jpg',
		Status = 'operating' },
}
local grid = runGrid()
check( 'a card with no image of its own borrows the same photo',
	grid:find( '[[File:Belle.jpg|400px|alt=|link=Boomerang (Vekoma product)]]', 1, true ) ~= nil )
check( "a product's own image is still its own",
	grid:find( '[[File:Invertigo own.jpg|400px|alt=|link=Invertigo]]', 1, true ) ~= nil )
check( 'the card links to the product, not to the installation',
	grid:find( 'link=Boomerang (Bellewaerde)', 1, true ) == nil )

reset()
PRODUCTS[ 'Roller_Coaster_Products' ] = {
	{ Page = 'Invertigo', Name = 'Invertigo', Status = 'in production',
		Image = 'Invertigo own.jpg' },
}
runGrid()
borrowQueries = 0
-- Counted on the ATTRACTION table only: Module:ProductRoster's own product
-- query also asks Image=Image -- that is the product's own photo, not a
-- borrowed one -- so the bare field test would score three section reads here.
for _, q in ipairs( QUERIES ) do
	if q.table == COASTERS and q.fields:find( 'Image=Image', 1, true ) then
		borrowQueries = borrowQueries + 1
	end
end
check( 'a section whose products all have images looks nothing up',
	borrowQueries == 0, borrowQueries )

reset()
PRODUCTS[ 'Roller_Coaster_Products' ] = {
	{ Page = 'Boomerang (Vekoma product)', Name = 'Boomerang',
		Status = 'in production' },
}
grid = runGrid()
check( 'a product with nothing to borrow keeps its empty photo box',
	grid:find( 'cp-pgrid__photo--empty', 1, true ) ~= nil )

-- A moved product: its installations still cite the title it was moved from.
reset()
PRODUCTS[ 'Roller_Coaster_Products' ] = {
	{ Page = 'Boomerang (Vekoma product)', Name = 'Boomerang',
		Status = 'in production' },
}
REDIRECTS[ 'Boomerang (Vekoma product)' ] = { 'Boomerang 35m (Vekoma product)' }
ATTRACTIONS[ COASTERS ] = {
	unit{ Title = 'Boomerang (Bellewaerde)', Name = 'Boomerang', Image = 'Belle.jpg',
		Status = 'operating', P = '[[Boomerang 35m (Vekoma product)|Boomerang]]' },
}
grid = runGrid()
check( 'a card borrows through a redirect, as the infobox does',
	grid:find( '[[File:Belle.jpg|400px|alt=|link=Boomerang (Vekoma product)]]', 1, true ) ~= nil )

print( ( '\n%d passed, %d failed' ):format( pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
