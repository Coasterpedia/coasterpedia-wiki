-- §10.2/§10.3 — multi-component water slides: numbered product/variant param
-- PAIRS in, two parent list fields plus one Water_Slide_Components row per
-- component out.
--
-- Lua half only. That N cargo.store calls against the SAME table from one
-- #invoke persist as N rows is the on-wiki half and cannot be answered here —
-- tenv's cargo.store is a capture stub.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

local Typed = dofile( '../../Infobox/typed.lua' )

local function invoke( args, ns )
	_G.__HARNESS_NS = ns or 0
	_G.__CARGO_ROWS = {}
	_G.__PP_LOG     = {}

	local box = Typed:new( {
		frame = { args = args }, title = 'Some Slide',
		cargo = { table = 'Water_Slides' },
	} )
	local html = box:renderInfobox( box:renderSection( { title = 'Details', content = {
		box:renderProduct( {
			product_param  = 'product',
			variant_param  = 'product_variant',
			count          = 6,
			componentTable = 'Water_Slide_Components',
			label          = 'Product',
		} ),
	} } ) )
	return html, _G.__CARGO_ROWS
end

local function parentRow( rows )
	for _, r in ipairs( rows ) do
		if r.table == 'Water_Slides' then return r.data end
	end
end
local function components( rows )
	local out = {}
	for _, r in ipairs( rows ) do
		if r.table == 'Water_Slide_Components' then table.insert( out, r.data ) end
	end
	return out
end

-- ── the common case: one product, bare params, unchanged ────────────────────

local html, rows = invoke( {
	product = '[[TurboTWISTER (ProSlide product)|TurboTWISTER]]',
} )
local parent, comps = parentRow( rows ), components( rows )
check( 'bare |product= is slot 1',
	parent.Product == '[[TurboTWISTER (ProSlide product)|TurboTWISTER]]', parent.Product )
check( 'one component row', #comps == 1, #comps )
-- Product means the same thing on every table in the system: the editor's own
-- wikitext, matched with CargoUtils.buildWikilinkMatchClause.
check( 'component carries the editor\'s wikitext',
	comps[1] and comps[1].Product == '[[TurboTWISTER (ProSlide product)|TurboTWISTER]]',
	comps[1].Product )
check( 'the parent list holds the same value',
	parent.Product == comps[1].Product, parent.Product )
check( 'and it renders as the label',
	html:find( '|TurboTWISTER]]', 1, true ) ~= nil )
check( 'component with no variant stores nil', comps[1] and comps[1].Product_Variant == nil )
check( 'display is the product alone',
	html:find( 'TurboTWISTER', 1, true ) ~= nil and html:find( ' / ', 1, true ) == nil )

-- ── two components, each with its own variant ───────────────────────────────

local html2, rows2 = invoke( {
	product           = '[[TORNADO (ProSlide product)|TORNADO]]',
	product_variant   = '45',
	product2          = '[[TornadoWAVE (ProSlide product)|TornadoWAVE]]',
	product_variant2  = '60',
} )
local parent2, comps2 = parentRow( rows2 ), components( rows2 )
check( 'two component rows', #comps2 == 2, #comps2 )
check( 'ordering is 1 then 2',
	comps2[1].Ordering == 1 and comps2[2].Ordering == 2 )
check( 'each component keeps its own variant',
	comps2[1].Product_Variant == '45' and comps2[2].Product_Variant == '60' )
check( 'each component carries its own product link',
	comps2[1].Product == '[[TORNADO (ProSlide product)|TORNADO]]'
		and comps2[2].Product == '[[TornadoWAVE (ProSlide product)|TornadoWAVE]]',
	comps2[1].Product .. ' / ' .. comps2[2].Product )
check( 'parent Product is a # list of both',
	parent2.Product:find( '#', 1, true ) ~= nil, parent2.Product )
check( 'parent Product_Variant is a # list of both',
	parent2.Product_Variant == '45#60', parent2.Product_Variant )
-- one hlist item per component: the "·" between items is common's business,
-- but each variant has to stay inside the item holding its own product, in
-- slot order, which is what a positional join could not guarantee
check( 'components render as an hlist', html2:find( 'class="hlist"', 1, true ) ~= nil )
check( 'one list item per component', select( 2, html2:gsub( '<li>', '' ) ) == 2 )
check( 'display pairs each variant to its own product',
	html2:find( 'TORNADO]] 45</li>', 1, true ) ~= nil
		and html2:find( 'TornadoWAVE]] 60</li>', 1, true ) ~= nil )

-- ── a variant with no product in its slot is an error, not a silent drop ────

local html3, rows3 = invoke( {
	product          = '[[A]]',
	product_variant2 = '60',
} )
check( 'orphan variant errors',
	html3:find( 'has no product in slot 2', 1, true ) ~= nil )
check( 'orphan variant writes no component row', #components( rows3 ) == 1 )
check( 'orphan variant stays out of the parent list',
	parentRow( rows3 ).Product_Variant == nil, parentRow( rows3 ).Product_Variant )

-- ── gaps collapse, ordering stays contiguous ────────────────────────────────

local _, rows4 = invoke( { product2 = '[[B]]', product4 = '[[C]]' } )
local comps4 = components( rows4 )
check( 'gaps collapse to two rows', #comps4 == 2, #comps4 )
check( 'ordering renumbers contiguously',
	comps4[1].Ordering == 1 and comps4[2].Ordering == 2,
	comps4[1].Ordering .. ',' .. comps4[2].Ordering )

-- ── the same product twice ──────────────────────────────────────────────────

local html5, rows5 = invoke( {
	product = '[[TORNADO]]', product_variant = '45',
	product2 = '[[TORNADO]]', product_variant2 = '60',
} )
check( 'a dual install of one product keeps both components',
	#components( rows5 ) == 2, #components( rows5 ) )
check( 'parent Product deduplicates it',
	parentRow( rows5 ).Product == '[[TORNADO]]', parentRow( rows5 ).Product )
check( 'both variants reach the parent set',
	parentRow( rows5 ).Product_Variant == '45#60', parentRow( rows5 ).Product_Variant )
check( 'differing variants are not a duplicate',
	html5:find( 'duplicate infobox values', 1, true ) == nil )

local html6, rows6 = invoke( {
	product = '[[TORNADO]]', product_variant = '45',
	product2 = '[[TORNADO]]', product_variant2 = '45',
} )
check( 'the same pair twice flags a duplicate',
	html6:find( 'duplicate infobox values', 1, true ) ~= nil )
check( 'and stores it once', #components( rows6 ) == 1, #components( rows6 ) )

-- ── an unlinked product is stored as typed, exactly as the parent field does ─
-- Not an error class of its own: the parent Product column has always accepted
-- plain text, and inventing one here would be the inconsistency again.

local html9, rows9 = invoke( { product = 'TurboTWISTER' } )
check( 'an unlinked product still writes its component row',
	#components( rows9 ) == 1, #components( rows9 ) )
check( 'stored verbatim on both tables',
	components( rows9 )[1].Product == 'TurboTWISTER'
		and parentRow( rows9 ).Product == 'TurboTWISTER' )
check( 'and raises no data issue', html9:find( 'Data issues', 1, true ) == nil )

-- ── the list separator cannot appear in a value ─────────────────────────────

local html7 = invoke( { product = '[[A#B]]' } )
check( 'a product containing the delimiter errors',
	html7:find( 'separates the items in a list', 1, true ) ~= nil )

-- ── an empty infobox still declares both fields as lists ────────────────────

local _, rows8 = invoke( {} )
check( 'no components, no child rows', #components( rows8 ) == 0 )
_G.__HARNESS_NS = 10
_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
local htmlT = invoke( {}, 10 )
local decl = table.concat( _G.__PP_LOG or {}, '\n' )
check( 'Product declares as a # list of wikitext',
	decl:find( 'Product=List (#) of Wikitext string', 1, true ) ~= nil )
check( 'Product_Variant declares as a # list of string',
	decl:find( 'Product_Variant=List (#) of String', 1, true ) ~= nil )
-- Cargo takes one #cargo_declare per template page and this one spends it on
-- the parent, so the child is ATTACHED here and declared by a template of its
-- own. The attach is also what makes Recreate data walk these pages.
check( 'the child table is attached, not declared',
	decl:find( '{{#cargo_attach:_table=Water_Slide_Components}}', 1, true ) ~= nil, decl )
check( 'exactly one #cargo_declare on the page',
	select( 2, decl:gsub( '#cargo_declare', '' ) ) == 1,
	select( 2, decl:gsub( '#cargo_declare', '' ) ) )
check( 'and it is the parent table',
	decl:find( '_table=Water_Slides', 1, true ) ~= nil )
check( 'nothing stores in template namespace', #_G.__CARGO_ROWS == 0, #_G.__CARGO_ROWS )

print( '' )
print( pass .. ' passed, ' .. fail .. ' failed' )
os.exit( fail == 0 and 0 or 1 )
