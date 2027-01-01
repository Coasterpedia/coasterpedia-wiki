-- Module:Infobox/coaster product — §3.1/§3.2 fields, the §4.3 three states, and
-- the split between the product row and the synthesised base-variant row.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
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
-- The real CargoUtils: product/common builds its unit-count WHERE clauses with
-- buildWikilinkMatchClause, which tenv's one-function stub does not have.
package.preload[ 'Module:CargoUtils' ] = function()
	return dofile( '../../CargoUtils.lua' )
end

-- Cargo reads: variant count per run, plus the unit counts.
local VARIANTS = 0
local REDIRECTS
local QUERIES = {}
mw.ext.cargo.query = function( tbl, fields, opts )
	-- The page's own redirects, resolved before anything is counted. No rows is
	-- CargoUtils' own fallback: the page answers for itself.
	if tbl == '_pageData' then
		local out = {}
		for _, t in ipairs( REDIRECTS or {} ) do table.insert( out, { PageTitle = t } ) end
		return out
	end
	table.insert( QUERIES, { table = tbl, fields = fields, where = opts and opts.where } )
	if fields:find( 'COUNT(*)', 1, true ) then return { { N = tostring( VARIANTS ) } } end
	return { { N = '0' } }
end

local PAGE = { text = 'Boomerang (Vekoma product)',
	prefixedText = 'Boomerang (Vekoma product)', namespace = 0, id = 7001 }
mw.title.getCurrentTitle = function() return PAGE end

local Coaster = dofile( '../../Infobox/coaster product.lua' )

local function run( args, variants, ns, pageID )
	VARIANTS = variants or 0
	PAGE.namespace = ns or 0
	PAGE.id = pageID == nil and 7001 or pageID
	_G.__HARNESS_NS = PAGE.namespace
	_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
	local html = Coaster.main( { args = args, callParserFunction = function() return '' end } )
	local rows = {}
	for _, r in ipairs( _G.__CARGO_ROWS ) do rows[ r.table ] = r.data end
	return html, rows
end

local ARGS = {
	name = 'Boomerang', status = 'in production', manufacturer = '[[Vekoma]]',
	class = 'roller', introduced = '1984',
	track_material1 = 'Steel', support_material1 = 'Steel',
	type1 = 'Shuttle', type2 = 'Launched',
	['lift/launch1'] = '[[Chain lift]]',
	restraints1 = 'Over-the-shoulder',
	layout = 'Boomerang',
	height = '35', track_length = '284', speed = '47', track_inversions = '3',
	rider_inversions = '6',
	['riders/train'] = '28', ['riders/hour'] = '760',
}

-- ── the two rows ────────────────────────────────────────────────────────────

local html, rows = run( ARGS, 0 )
check( 'writes a product row', rows.Roller_Coaster_Products ~= nil )
check( 'writes a base-variant row', rows.Roller_Coaster_Product_Variants ~= nil )

local P = rows.Roller_Coaster_Products or {}
local V = rows.Roller_Coaster_Product_Variants or {}

check( 'product row carries identity', P.Name == 'Boomerang' and P.Manufacturer == '[[Vekoma]]',
	P.Name )
check( 'class is stored', P.Class == 'roller', P.Class )
check( 'capability lists join on #', P.Type == 'Shuttle#Launched', P.Type )
check( 'single-slot list stores bare', P.Track_Material == 'Steel', P.Track_Material )
check( 'restraints are a list on the product', P.Restraints == 'Over-the-shoulder',
	P.Restraints )
-- Display is linked, storage stays raw (Module:Infobox/vocabulary).
check( 'layout stores raw', P.Layout == 'Boomerang', P.Layout )
check( 'layout displays wikilinked',
	html:find( '[[Boomerang (layout)|Boomerang]]', 1, true ) ~= nil )
check( 'type stores raw', P.Type == 'Shuttle#Launched', P.Type )
check( 'type pills are wikilinked',
	html:find( '[[Shuttle]]', 1, true ) ~= nil and html:find( '[[Launched]]', 1, true ) ~= nil )
check( 'materials are not linked', html:find( '[[Steel]]', 1, true ) == nil )

-- An unmapped layout displays as typed — renderItem falls back to the raw param
-- when `value` is nil. Same as the coaster attraction, whose comment says otherwise.
local htmlUnmapped, rowsUnmapped =
	run( { name = 'X', status = 'in production', layout = 'Nonesuch' }, 0 )
check( 'an unmapped layout displays raw', htmlUnmapped:find( 'Nonesuch', 1, true ) ~= nil )
check( 'an unmapped layout is not linked',
	htmlUnmapped:find( '[[Nonesuch]]', 1, true ) == nil )
check( 'an unmapped layout is stored',
	rowsUnmapped.Roller_Coaster_Products.Layout == 'Nonesuch',
	rowsUnmapped.Roller_Coaster_Products.Layout )

local htmlPrelinked = run( { name = 'X', status = 'in production',
	['lift/launch1'] = '[[Chain lift]]' }, 0 )
check( 'an already-linked value is not double-wrapped',
	htmlPrelinked:find( '[[[[', 1, true ) == nil )

check( 'specs land on the variant row', V.Height == '35' and V.Track_Length == '284',
	V.Height )
check( 'specs stay off the product row', P.Height == nil and P.Track_Length == nil,
	P.Height )
check( 'base row is parented to the page',
	V.Parent_Product == 'Boomerang (Vekoma product)', V.Parent_Product )
check( 'base row has no Variant_Name', V.Variant_Name == nil, V.Variant_Name )
check( 'variant count is stored', P.Variant_Count == '0', P.Variant_Count )

-- ── images and the status row ───────────────────────────────────────────────

local htmlImg, rowsImg = run( { name = 'Boomerang', status = 'in production',
	image = 'Boomerang.jpg', caption = 'A Boomerang at Walibi', image2 = 'B2.jpg' }, 0 )
local PI = rowsImg.Roller_Coaster_Products or {}
check( 'the main image renders above the header',
	htmlImg:find( '<div class="infobox__image">[[File:Boomerang.jpg|400px|alt=', 1, true )
	~= nil and htmlImg:find( 'infobox__image', 1, true )
		< htmlImg:find( 'infobox__header', 1, true ) )
check( 'the caption renders under it',
	htmlImg:find( '%[%[File:Boomerang%.jpg|400px|alt=[^%]]*%]%]</div><div class="infobox__caption">'
		.. 'A Boomerang at Walibi' ) ~= nil )
check( 'image2 renders', htmlImg:find( 'File:B2.jpg', 1, true ) ~= nil )
check( 'images and caption still store',
	PI.Image == 'Boomerang.jpg' and PI.Image2 == 'B2.jpg'
	and PI.Caption == 'A Boomerang at Walibi', PI.Image )
check( 'status is a Details row, not a header pill', htmlImg:find(
	'<div class="infobox__label">Status</div><div class="infobox__data">STATUS(in production)',
	1, true ) ~= nil and htmlImg:find( 'PILL(', 1, true ) == nil )
check( 'status still stores', PI.Status == 'in production', PI.Status )

-- ── §4.3 three states ───────────────────────────────────────────────────────

check( 'no variants: specs render in the infobox', html:find( 'Specifications', 1, true ) ~= nil )

local html2, rows2 = run( ARGS, 3 )
check( 'named variants: no Specifications section',
	html2:find( 'Specifications', 1, true ) == nil )
check( 'named variants: base spec is still stored',
	rows2.Roller_Coaster_Product_Variants.Height == '35' )
check( 'named variants: count is stored',
	rows2.Roller_Coaster_Products.Variant_Count == '3',
	rows2.Roller_Coaster_Products.Variant_Count )
check( 'named variants: leftover base spec is flagged',
	html2:find( 'base spec and named variants', 1, true ) ~= nil )

local html3 = run( { name = 'Bare', status = 'in production' }, 3 )
check( 'named variants, no base params: not flagged',
	html3:find( 'base spec and named variants', 1, true ) == nil )

-- ── discontinued before introduced ───────────────────────────────────────────

do
	local args = {}
	for k, v in pairs( ARGS ) do args[ k ] = v end
	args.introduced, args.discontinued, args.status = 'c. 1990', '1984', 'discontinued'
	local h = run( args )
	check( 'product: discontinued before introduced is raised',
		h:find( 'The discontinued date (1984) is before the introduction date (c. 1990).', 1, true ) ~= nil )
	args.discontinued = '1995'
	check( 'product: in order raises nothing', not run( args ):find( 'is before the introduction date', 1, true ) )
end

-- ── unsaved page (§7 guard) ─────────────────────────────────────────────────

local html4, rows4 = run( ARGS, 0, 0, 0 )
check( 'unsaved page: specs still render', html4:find( 'Specifications', 1, true ) ~= nil )
check( 'unsaved page: says so', html4:find( 'Variant details appear once the page is saved.', 1, true ) ~= nil )
check( 'unsaved page: Variant_Count is left unset',
	rows4.Roller_Coaster_Products.Variant_Count == nil,
	rows4.Roller_Coaster_Products.Variant_Count )

-- ── declare (§2) ────────────────────────────────────────────────────────────

run( ARGS, 0, 10 )
local declares = {}
for _, s in ipairs( _G.__PP_LOG or {} ) do
	if s:find( '#cargo_declare', 1, true ) then table.insert( declares, s ) end
end
check( 'exactly one declare', #declares == 1, #declares )
check( 'declares the product table',
	declares[ 1 ] and declares[ 1 ]:find( '_table=Roller_Coaster_Products', 1, true ) ~= nil )
check( 'capability fields declare as lists',
	declares[ 1 ]:find( 'Type=List (#) of String', 1, true ) ~= nil )
check( 'Variant_Count declares as Integer',
	declares[ 1 ]:find( 'Variant_Count=Integer', 1, true ) ~= nil )
check( 'no spec column on the product table',
	declares[ 1 ]:find( 'Track_Length', 1, true ) == nil )

-- ── TemplateData ────────────────────────────────────────────────────────────

_G.__HARNESS_NS = 10
PAGE.namespace = 10
_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
local tdOut = Coaster.templatedata( { args = ARGS,
	extensionTag = function( _, t ) return t.content end } )
local function hasParam( p ) return tdOut:find( '"' .. p .. '"', 1, true ) ~= nil end
check( 'templatedata carries product params',
	hasParam( 'track_material1' ) and hasParam( 'type6' ) and hasParam( 'restraints3' ) )
check( 'templatedata carries base spec params',
	hasParam( 'height' ) and hasParam( 'track_length' ) and hasParam( 'g-force' ) )
check( 'rider_inversions is a base spec param', hasParam( 'rider_inversions' ) )
check( 'templatedata carries the bare-name aliases', hasParam( 'track_material' ) )
check( 'templatedata stores nothing', #_G.__CARGO_ROWS == 0, #_G.__CARGO_ROWS )
check( 'templatedata declares nothing', ( function()
	for _, s in ipairs( _G.__PP_LOG or {} ) do
		if s:find( '#cargo_declare', 1, true ) then return false end
	end
	return true
end )() )

-- ── the base row fits the variant table (§4.3) ──────────────────────────────
-- The product module writes into a table it does not declare, so every field it
-- writes has to exist in {{Infobox coaster product variant}}'s declare.

local Variant = dofile( '../../Infobox/product variant.lua' )
PAGE.namespace = 10
_G.__HARNESS_NS = 10
_G.__PP_LOG = {}
Variant.coaster( { args = {} } )
local variantDeclare
for _, s in ipairs( _G.__PP_LOG ) do
	if s:find( '_table=Roller_Coaster_Product_Variants', 1, true ) then variantDeclare = s end
end

local missing = {}
for field in pairs( V ) do
	if not variantDeclare:find( '|' .. field .. '=', 1, true ) then
		table.insert( missing, field )
	end
end
table.sort( missing )
check( 'every base-row field exists in the variant declare', #missing == 0,
	table.concat( missing, ', ' ) )

-- ── A renamed product ───────────────────────────────────────────────────────
-- Moving the page does not rewrite the coasters built to it: they still cite
-- the old title, so the unit counts have to ask under every title that reaches
-- this one or the product reads as never installed.

QUERIES = {}
REDIRECTS = { 'Boomerang (Vekoma product)', 'Boomerang' }
_G.__HARNESS_NS = 0
run( ARGS )
REDIRECTS = nil

local unitWhere
for _, q in ipairs( QUERIES ) do
	if q.table == 'Roller_Coasters' and q.where and q.where:find( 'Product', 1, true ) then
		unitWhere = q.where break
	end
end
check( 'unit counts ask under the title the coasters still cite',
	unitWhere ~= nil and unitWhere:find( '%[[Boomerang]]%', 1, true ) ~= nil, unitWhere )
check( 'and under the one the page now carries',
	unitWhere ~= nil and unitWhere:find( '%[[Boomerang (Vekoma product)]]%', 1, true ) ~= nil,
	unitWhere )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
