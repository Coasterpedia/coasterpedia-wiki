-- Module:AttractionsByProduct — the §5.3 offered vs as-built strip and the §4.4
-- Base/Unknown label on an empty Product_Variant.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

-- The real Module:Tables, so the row-level attr support is genuinely exercised.
package.preload[ 'Module:Tables' ] = function()
	return dofile( '../../Tables.lua' )
end
package.preload[ 'Module:Hatnote' ] = function()
	return { _hatnote = function( t ) return 'HATNOTE(' .. t .. ')' end }
end
package.preload[ 'Module:TableUtils' ] = function() return {} end
-- The real CargoUtils: Module:AttractionsByProduct builds its WHERE clauses with
-- buildWikilinkMatchClause, which tenv's one-function stub does not have.
package.preload[ 'Module:VariantTally' ] = function()
	return dofile( '../../VariantTally.lua' )
end
package.preload[ 'Module:CargoUtils' ] = function()
	return dofile( '../../CargoUtils.lua' )
end

-- Cargo doubles: PRODUCT is this page's product row, OFFERED_BY its capability
-- lists and BUILT_BY the grouped attraction counts — both keyed by Cargo column,
-- because a type now has several axes and each queries its own. An unmapped
-- column counts nothing, so a test opts into exactly the axes it is about.
local PRODUCT, PRODUCT_TABLE, OFFERED_BY, BUILT_BY, VARIANT_FACETS, NAMED, INSTALLS
local PROBES = 0
local REDIRECTS
-- The variant counts come from one row per installation, paired in Lua. Unless
-- a test sets COMPONENTS, each VARIANT_FACETS entry becomes that many
-- single-product installations (and, for slides, single components) and each
-- INSTALLS row one more, so the older tests read as before. An INSTALLS row may
-- set Products to give the page more than one product.
local COMPONENTS, COMPONENT_WHERE
local function installPages()
	local pages, comps = {}, {}
	for i, e in ipairs( VARIANT_FACETS or {} ) do
		for j = 1, e[ 2 ] do
			local id = 'F' .. i .. '.' .. j
			table.insert( pages, { _pageID = id, Products = '[[P]]', Variants = e[ 1 ] } )
			table.insert( comps, { Id = id, Variant = e[ 1 ] } )
		end
	end
	for i, row in ipairs( INSTALLS or {} ) do
		row._pageID = row._pageID or ( 'I' .. i )
		table.insert( pages, { _pageID = row._pageID, Products = row.Products or '[[P]]',
			Variants = row.Product_Variant } )
		table.insert( comps, { Id = row._pageID, Variant = row.Product_Variant } )
	end
	return pages, COMPONENTS or comps
end
mw.ext.cargo.query = function( tbl, fields, opts )
	if tbl == 'Water_Slide_Components' then
		COMPONENT_WHERE = opts.where
		return select( 2, installPages() )
	end
	if fields == '_pageID,Product=Products,Product_Variant=Variants' then
		return ( installPages() )
	end
	-- The page's own redirects, resolved before anything is counted. No rows is
	-- CargoUtils' own fallback: the page answers for itself.
	if tbl == '_pageData' then
		local out = {}
		for _, t in ipairs( REDIRECTS or {} ) do table.insert( out, { PageTitle = t } ) end
		return out
	end
	if fields == 'Name' then
		PROBES = PROBES + 1
		if PRODUCT == nil then return {} end
		if PRODUCT_TABLE ~= nil and tbl ~= PRODUCT_TABLE then return {} end
		return { { Name = PRODUCT } }
	end
	if fields:find( 'COUNT(*)=N', 1, true ) and not fields:find( '=Value', 1, true ) then
		return { { N = tostring( NAMED ) } }
	end
	-- The per-value counts come through Module:ValueTally now, which aliases
	-- `<column>=Value, COUNT(DISTINCT _pageID)=N`. countBy asks it with
	-- `blank = true`, so there is no IS NOT NULL guard to honour here either.
	if fields:find( '=Value,', 1, true ) then
		local column = fields:match( '^(.-)=Value' )
		local source = column == 'Product_Variant' and VARIANT_FACETS
			or ( BUILT_BY or {} )[ column ] or {}
		local rows = {}
		for _, e in ipairs( source ) do
			table.insert( rows, { Value = e[ 1 ], N = tostring( e[ 2 ] ) } )
		end
		return rows
	end
	-- The capability lists: one query, one alias per axis, in axis order.
	if fields:find( '=Offered%d' ) then
		local row, i = {}, 0
		for column in fields:gmatch( '([%w_]+)=Offered%d' ) do
			i = i + 1
			row[ 'Offered' .. i ] = ( OFFERED_BY or {} )[ column ] or ''
		end
		return { row }
	end
	if tbl == 'Roller_Coaster_Past_Locations' then return {} end
	return INSTALLS or {}
end

local PAGE = { text = 'TWISTER (ProSlide product)', namespace = 0, id = 4001 }
mw.title.getCurrentTitle = function() return PAGE end

local ABP = dofile( '../../AttractionsByProduct.lua' )

local function run( args, pageID )
	PAGE.id = pageID == nil and 4001 or pageID
	PROBES = 0
	_G.__HARNESS_NS = 0
	return tostring( ABP.render_table( {
		args = args,
		extensionTag = function( _, t ) return '<' .. t.name .. '/>' end,
	} ) )
end

-- ── water slide: offered Body, built Body and Mat (§5.3's own example) ──────

PRODUCT, PRODUCT_TABLE, NAMED = 'TWISTER', 'Water_Slide_Products', 0
OFFERED_BY = { Class = 'Body' }
BUILT_BY = { Class = { { 'Body', 37 }, { 'Mat', 3 } } }
VARIANT_FACETS = { { '', 36 }, { 'Custom', 4 } }
INSTALLS = { { _pageTitle = 'A', Name = 'A', Park = 'P', Country = 'USA',
	Status = 'operating', Product_Variant = '' } }

local html = run( { Type = 'Water Slide', Variant = 'yes' } )
check( 'the strip renders', html:find( 'productFacets', 1, true ) ~= nil )
-- The offered values are the infobox's capability pills; the strip does not
-- repeat them, but still uses them to decide which as-built pills are dashed.
check( 'no offered row is rendered', html:find( 'Class offered', 1, true ) == nil )
-- One class row, labelled with the axis alone: with the offered values gone the
-- "as built" qualifier had nothing left to contrast against.
check( 'the class row lists both built values',
	html:find( 'productFacets__rowLabel">Class<', 1, true ) ~= nil
	and html:find( '>Body<', 1, true ) ~= nil and html:find( '>Mat<', 1, true ) ~= nil )
check( 'as-built counts are shown', html:find( '>37<', 1, true ) ~= nil
	and html:find( '>3<', 1, true ) ~= nil )
check( 'a value built but not advertised is dashed', ( function()
	local mat = html:match( '<span class="productFacets__pill[^>]-data%-value="Mat"' )
	return mat ~= nil or html:find( 'productFacets__pill--unadvertised', 1, true ) ~= nil
end )() )
check( 'exactly one pill is marked unadvertised',
	select( 2, html:gsub( 'productFacets__pill%-%-unadvertised', '' ) ) == 1 )
check( 'the advertised value is not dashed', ( function()
	local body = html:match( '(<span class="productFacets__pill[^>]-)>[^<]*<span[^>]*>Body' )
	return body == nil or body:find( 'unadvertised', 1, true ) == nil
end )() )
check( 'pills carry the raw value for filtering',
	html:find( 'data%-value="Mat"' ) ~= nil )
check( 'the styles are loaded', html:find( 'templatestyles', 1, true ) ~= nil
	and html:find( 'AttractionsByProduct/styles.css', 1, true ) ~= nil )

-- ── §4.4 the blank facet ────────────────────────────────────────────────────

check( 'no declared variants: blank reads Base', html:find( '>Base<', 1, true ) ~= nil )
check( 'blank facet keeps the empty string as its value',
	html:find( 'data%-value=""' ) ~= nil )
check( 'a real variant value is listed verbatim',
	html:find( '>Custom<', 1, true ) ~= nil )

NAMED = 9
html = run( { Type = 'Water Slide', Variant = 'yes' } )
check( 'declared variants: blank reads Unknown', html:find( '>Unknown<', 1, true ) ~= nil )
check( 'declared variants: blank no longer reads Base',
	html:find( '>Base<', 1, true ) == nil )

-- ── the Variant cell (§5.3) ─────────────────────────────────────────────────

NAMED = 0
INSTALLS = { { _pageTitle = 'A', Name = 'A', Park = 'P', Country = 'USA',
	Status = 'operating', Product_Variant = '' } }
html = run( { Type = 'Water Slide', Variant = 'yes' } )
check( 'an empty variant cell reads Base when no variants are declared',
	select( 2, html:gsub( '>Base<', '' ) ) >= 2 )

INSTALLS = { { _pageTitle = 'A', Name = 'A', Park = 'P', Country = 'USA',
	Status = 'operating', Product_Variant = "Disk'O Coaster (24)" } }
html = run( { Type = 'Water Slide', Variant = 'yes' } )
check( 'a variant matching no row is still printed verbatim',
	html:find( "Disk'O Coaster (24)", 1, true ) ~= nil )

-- ── pages with no product row, and coaster pages ───────────────────────────

PRODUCT = nil
html = run( { Type = 'Water Slide', Variant = 'yes' } )
check( 'a page with no product row renders no strip',
	html:find( 'productFacets', 1, true ) == nil )
check( 'and still renders its table', html:find( '<table', 1, true ) ~= nil )

PRODUCT, PRODUCT_TABLE, NAMED = 'Boomerang', 'Roller_Coaster_Products', 0
VARIANT_FACETS = { { '', 50 }, { 'Custom', 2 } }
html = run( { Type = 'Coaster', Variant = 'yes' } )
check( 'coasters get the variant facets', html:find( 'productFacets', 1, true ) ~= nil )
check( 'a coaster with no axis data recorded gets the variant row only',
	select( 2, html:gsub( 'productFacets__rowLabel', '' ) ) == 1
	and html:find( 'productFacets__rowLabel">Variant<', 1, true ) ~= nil )

PRODUCT = 'TWISTER'
html = run( { Type = 'Water Slide', Variant = 'yes' }, 0 )
check( 'an unsaved page renders no strip',
	html:find( 'productFacets', 1, true ) == nil )

-- ── type detection ──────────────────────────────────────────────────────────

PRODUCT, PRODUCT_TABLE, NAMED = 'TWISTER', 'Water_Slide_Products', 0
BUILT_BY = { Class = { { 'Body', 37 }, { 'Mat', 3 } } }
VARIANT_FACETS = { { '', 36 } }
html = run( { Variant = 'yes' } )
check( 'the class is detected with no Type argument',
	html:find( 'productFacets__rowLabel">Class<', 1, true ) ~= nil )
check( 'detection probes each product table until it hits', PROBES == 4, PROBES )

PRODUCT, PRODUCT_TABLE = 'Boomerang', 'Roller_Coaster_Products'
VARIANT_FACETS = { { '', 50 }, { 'Custom', 2 } }
html = run( { Variant = 'yes' } )
check( 'a coaster page is detected', html:find( 'productFacets', 1, true ) ~= nil )
check( 'a detected coaster gets no class row',
	html:find( 'productFacets__rowLabel">Class<', 1, true ) == nil )
check( 'detection stops at the first table with a row', PROBES == 2, PROBES )

PRODUCT, PRODUCT_TABLE = 'TWISTER', 'Water_Slide_Products'
check( 'an explicit Type still wins', ( function()
	local h = run( { Type = 'Water Slide', Variant = 'yes' } )
	return h:find( 'productFacets__rowLabel">Class<', 1, true ) ~= nil
end )() )

check( 'no product row is a message, never a Lua error', ( function()
	PRODUCT = nil
	local ok, out = pcall( run, {} )
	PRODUCT, PRODUCT_TABLE = 'TWISTER', 'Water_Slide_Products'
	return ok and tostring( out ):find( 'once this page is saved', 1, true ) ~= nil,
		tostring( out )
end )() )

check( 'a page with no product row still works with an explicit Type', ( function()
	PRODUCT = nil
	local h = run( { Type = 'Water Slide', Variant = 'yes' } )
	PRODUCT = 'TWISTER'
	return h:find( '<table', 1, true ) ~= nil
		and h:find( 'productFacets', 1, true ) == nil
end )() )

-- ── the Variant column decides itself ───────────────────────────────────────

PRODUCT, PRODUCT_TABLE, NAMED = 'TWISTER', 'Water_Slide_Products', 0
OFFERED_BY = { Class = 'Body' }
BUILT_BY = { Class = { { 'Body', 37 } } }
INSTALLS = { { _pageTitle = 'A', Name = 'A', Park = 'P', Country = 'USA',
	Status = 'operating', Product_Variant = '' } }

local function hasVariantColumn( h ) return h:find( '<th>Variant</th>', 1, true ) ~= nil end

VARIANT_FACETS = { { '', 100 } }
check( 'every installation blank: no Variant column',
	not hasVariantColumn( run( {} ) ) )

VARIANT_FACETS = { { '', 36 }, { 'Custom', 4 } }
check( 'values that differ: the column appears', hasVariantColumn( run( {} ) ) )

VARIANT_FACETS = { { 'Standard', 40 } }
check( 'one real value everywhere: the column appears', hasVariantColumn( run( {} ) ) )

VARIANT_FACETS = { { '', 100 } }
check( 'Variant=yes forces the column on',
	hasVariantColumn( run( { Variant = 'yes' } ) ) )
VARIANT_FACETS = { { '', 36 }, { 'Custom', 4 } }
check( 'Variant=no forces the column off',
	not hasVariantColumn( run( { Variant = 'no' } ) ) )

check( 'a page with no product row keeps the column opt-in', ( function()
	PRODUCT = nil
	local off = hasVariantColumn( run( { Type = 'Water Slide' } ) )
	local on  = hasVariantColumn( run( { Type = 'Water Slide', Variant = 'yes' } ) )
	PRODUCT = 'TWISTER'
	return not off and on
end )() )

-- ── the strip hides itself when it has nothing to say ───────────────────────

PRODUCT, PRODUCT_TABLE, NAMED = 'Boomerang', 'Roller_Coaster_Products', 0
VARIANT_FACETS = { { '', 52 } }
html = run( {} )
check( 'a coaster with every variant blank renders no strip',
	html:find( 'productFacets', 1, true ) == nil )
check( 'and no styles are loaded for it',
	html:find( 'AttractionsByProduct/styles.css', 1, true ) == nil )
check( 'and the table is unaffected', html:find( '<table', 1, true ) ~= nil )

VARIANT_FACETS = { { '', 36 }, { 'Custom', 4 } }
check( 'a coaster with differing variants gets the strip',
	run( {} ):find( 'productFacets', 1, true ) ~= nil )

PRODUCT, PRODUCT_TABLE = 'TWISTER', 'Water_Slide_Products'
OFFERED_BY = { Class = 'Body' }
BUILT_BY = { Class = { { 'Body', 37 }, { 'Mat', 3 } } }
VARIANT_FACETS = { { '', 40 } }
html = run( {} )
check( 'a water slide keeps its strip for the class row alone',
	html:find( 'productFacets__rowLabel">Class<', 1, true ) ~= nil )
check( 'and drops the uninformative Variant row',
	html:find( '>Variant<', 1, true ) == nil )

-- ── rows carry their facet values for the gadget ────────────────────────────

PRODUCT, PRODUCT_TABLE, NAMED = 'TWISTER', 'Water_Slide_Products', 0
OFFERED_BY = { Class = 'Body' }
BUILT_BY = { Class = { { 'Body', 43 }, { 'Mat', 5 } } }
VARIANT_FACETS = { { '', 40 }, { 'Custom', 8 } }
INSTALLS = { { _pageTitle = 'A', Name = 'A', Park = 'P', Country = 'USA',
	Status = 'operating', Product_Variant = 'Custom', Facet1 = 'Mat' } }

html = run( {} )
check( 'rows carry the as-built value', html:find( 'data-class="Mat"', 1, true ) ~= nil )
check( 'rows carry the variant value',
	html:find( 'data-variant="Custom"', 1, true ) ~= nil )
check( 'the values stamped are raw, not display labels',
	html:find( 'data-variant="Base"', 1, true ) == nil )

INSTALLS = { { _pageTitle = 'A', Name = 'A', Park = 'P', Country = 'USA',
	Status = 'operating', Product_Variant = '', Facet1 = 'Body' } }
html = run( {} )
check( 'a blank variant stamps an empty string, matching its pill',
	html:find( 'data-variant=""', 1, true ) ~= nil )

check( 'a coaster with no axis data stamps no axis value', ( function()
	PRODUCT, PRODUCT_TABLE = 'Boomerang', 'Roller_Coaster_Products'
	local h = run( {} )
	PRODUCT, PRODUCT_TABLE = 'TWISTER', 'Water_Slide_Products'
	return h:find( 'data-lift-launch', 1, true ) == nil
		and h:find( 'data-class', 1, true ) == nil
end )() )

-- ── every axis decides itself, and each carries its own key ────────────────

-- Freefall's real shape: one class everywhere, containment genuinely split.
PRODUCT, PRODUCT_TABLE, NAMED =
	'Freefall (WhiteWater West product)', 'Water_Slide_Products', 0
OFFERED_BY = { Class = 'Body', Containment = 'Open#Partially enclosed' }
BUILT_BY = {
	Class       = { { 'Body', 12 } },
	Containment = { { '', 1 }, { 'Enclosed', 1 }, { 'Open', 5 },
	                { 'Partially enclosed', 5 } },
}
VARIANT_FACETS = { { '', 11 }, { 'Plus', 1 } }
-- Facet1, not Facet2: the aliases are positional over the *rendered* axes, and
-- the single-value Class row never renders.
INSTALLS = { { _pageTitle = 'A', Name = 'A', Park = 'P', Country = 'USA',
	Status = 'operating', Product_Variant = 'Plus', Facet1 = 'Partially enclosed' } }

html = run( {} )
check( 'a containment axis renders',
	html:find( 'productFacets__rowLabel">Containment<', 1, true ) ~= nil )
check( 'a class row with one value everywhere is suppressed',
	html:find( 'productFacets__rowLabel">Class<', 1, true ) == nil )
check( 'containment pills carry their own facet key',
	html:find( 'data-facet="containment"', 1, true ) ~= nil )
check( 'an unrecorded value reads Unrecorded',
	html:find( '>Unrecorded<', 1, true ) ~= nil )
check( 'a containment built but never advertised is dashed',
	select( 2, html:gsub( 'productFacets__pill%-%-unadvertised', '' ) ) == 1 )
check( 'rows stamp the containment value',
	html:find( 'data-containment="Partially enclosed"', 1, true ) ~= nil )
check( 'rows carry the marker attribute the gadget selects on',
	html:find( 'data-facets=""', 1, true ) ~= nil )
check( 'a suppressed axis stamps nothing',
	html:find( 'data-class', 1, true ) == nil )

BUILT_BY = { Class = { { 'Body', 12 } }, Containment = { { '', 12 } } }
check( 'an axis nobody has recorded is suppressed',
	run( {} ):find( 'productFacets__rowLabel">Containment<', 1, true ) == nil )

OFFERED_BY = {}
BUILT_BY = { Containment = { { 'Open', 5 }, { 'Enclosed', 2 } } }
check( 'a product advertising nothing dashes nothing — silence contradicts nothing',
	run( {} ):find( 'productFacets__pill%-%-unadvertised' ) == nil )

-- ── a slide built from several products (Avalaunch) ────────────────────────

-- The slide's own Product_Variant is FlyingSAUCER 45, which belongs to its
-- FlyingSAUCER component. On the TornadoWAVE 60 page it must not appear.
PRODUCT, PRODUCT_TABLE, NAMED = 'TornadoWAVE 60', 'Water_Slide_Products', 0
OFFERED_BY, BUILT_BY = {}, {}
VARIANT_FACETS = { { '', 22 } }
INSTALLS = {
	{ _pageTitle = 'Avalaunch', _pageID = '58836', Name = 'Avalaunch', Park = 'P',
		Country = 'USA', Status = 'operating', Product_Variant = 'FlyingSAUCER 45' },
	{ _pageTitle = 'Waikiki', _pageID = '57682', Name = 'Waikiki', Park = 'P',
		Country = 'USA', Status = 'operating', Product_Variant = 'FlyingSAUCER 30' },
}
-- Only this product's components come back, as the LIKE on Product selects.
COMPONENTS = { { Id = '58836', Variant = '' }, { Id = '57682', Variant = '' } }
for i = 1, 22 do table.insert( COMPONENTS, { Id = 'F1.' .. i, Variant = '' } ) end

html = run( { Variant = 'yes' } )
check( 'another component\'s variant is not a pill',
	html:find( 'FlyingSAUCER', 1, true ) == nil, html:match( 'FlyingSAUCER[^<]*' ) )
check( 'every installation counts as this product\'s base',
	html:find( 'productFacets', 1, true ) == nil )
check( 'the row stamps this component\'s variant, not the slide\'s',
	html:find( 'data-variant=""', 1, true ) ~= nil )
check( 'components are matched on the plain Product string, namespace guarded',
	COMPONENT_WHERE:find( 'COALESCE(Product,"") LIKE', 1, true ) ~= nil
	and COMPONENT_WHERE:find( 'HOLDS', 1, true ) == nil
	and COMPONENT_WHERE:find( '_pageNamespace = 0', 1, true ) ~= nil, COMPONENT_WHERE )

-- The FlyingSAUCER page sees the same slides through its own components.
PRODUCT, NAMED = 'FlyingSAUCER', 5
COMPONENTS = { { Id = '58836', Variant = 'FlyingSAUCER 45' },
	{ Id = '57682', Variant = 'FlyingSAUCER 30' }, { Id = '57682', Variant = 'FlyingSAUCER 30' } }
VARIANT_FACETS = {}
html = run( { Variant = 'yes' } )
check( 'the owning product shows each variant once per slide',
	html:find( 'data-variant="FlyingSAUCER 45"', 1, true ) ~= nil
	and html:find( 'data-variant="FlyingSAUCER 30"', 1, true ) ~= nil )
COMPONENTS = nil

-- ── coasters and rides: one product, one variant ────────────────────────────

-- One variant slot for the whole page, so it belongs to the product only when
-- the page names exactly one of each. The public API applies the same rule.
PRODUCT, PRODUCT_TABLE, NAMED = 'Boomerang', 'Roller_Coaster_Products', 0
OFFERED_BY, BUILT_BY = {}, {}
VARIANT_FACETS = { { '', 10 }, { 'Junior', 2 } }
INSTALLS = {
	{ _pageTitle = 'Two', Name = 'Two', Park = 'P', Country = 'USA', Status = 'operating',
		Products = '[[Boomerang]]#[[SLC]]', Product_Variant = 'Custom' },
	{ _pageTitle = 'Pair', Name = 'Pair', Park = 'P', Country = 'USA', Status = 'operating',
		Products = '[[Boomerang]]', Product_Variant = 'Junior#Custom' },
	{ _pageTitle = 'One', Name = 'One', Park = 'P', Country = 'USA', Status = 'operating',
		Products = '[[Boomerang]]', Product_Variant = 'Junior' },
}
html = run( { Variant = 'yes' } )
check( 'a variant beside two products is not this product\'s',
	html:find( '>Custom<', 1, true ) == nil, html:match( '>Custom<' ) )
check( 'two variants beside one product cannot be told apart either',
	html:find( 'Junior#Custom', 1, true ) == nil and html:find( 'Junior, Custom', 1, true ) == nil )
check( 'both read blank, and count under it',
	html:find( 'data-value=""', 1, true ) ~= nil
	and html:match( 'data%-value=""[^>]*><span[^>]*>[^<]*</span><span[^>]*>(%d+)<' ) == '12',
	html:match( 'data%-value=""[^>]*><span[^>]*>[^<]*</span><span[^>]*>(%d+)<' ) )
check( 'one product and one variant still pair',
	html:find( 'data-variant="Junior"', 1, true ) ~= nil
	and html:match( 'data%-value="Junior"[^>]*><span[^>]*>[^<]*</span><span[^>]*>(%d+)<' ) == '3' )
check( 'the unpaired rows stamp a blank variant',
	select( 2, html:gsub( 'data%-variant=""', '' ) ) == 2 )

-- ── coasters: restraints only ──────────────────────────────────────────────

-- Boomerang's real spread: mostly unrecorded, three restraint types across the
-- generations. Lift_Launch is deliberately not an axis — see the FACETS comment.
PRODUCT, PRODUCT_TABLE, NAMED = 'Boomerang', 'Roller_Coaster_Products', 0
OFFERED_BY = { Restraints = 'Lap-bars' }
BUILT_BY = {
	Lift_Launch = { { '[[Chain lift]] hill', 30 }, { '[[Chain lift|Chain lift hill]]', 4 } },
	Restraints  = { { '', 41 }, { 'Over-the-shoulder', 5 }, { 'Lap-bars', 3 },
	                { 'Vest harness', 3 } },
}
VARIANT_FACETS = { { '', 52 } }
INSTALLS = { { _pageTitle = 'A', Name = 'A', Park = 'P', Country = 'USA',
	Status = 'operating', Facet1 = 'Over-the-shoulder' } }

html = run( {} )
check( 'coasters get a restraints row',
	html:find( 'productFacets__rowLabel">Restraints<', 1, true ) ~= nil )
check( 'lift/launch is not an axis, however varied the column',
	html:find( 'Lift/launch', 1, true ) == nil
	and html:find( 'data-lift-launch', 1, true ) == nil )
check( 'the restraints axis carries its own facet key',
	html:find( 'data-facet="restraints"', 1, true ) ~= nil )
check( 'rows stamp the restraint value',
	html:find( 'data-restraints="Over-the-shoulder"', 1, true ) ~= nil )
check( 'restraints built but not advertised are dashed',
	select( 2, html:gsub( 'productFacets__pill%-%-unadvertised', '' ) ) == 2 )
check( 'a partly-recorded axis still renders, blanks and all',
	html:find( '>Unrecorded<', 1, true ) ~= nil )

-- ── rides still read Type from the product and Category1 from the attraction ─

PRODUCT, PRODUCT_TABLE = 'Frisbee (Zamperla product)', 'Ride_Products'
OFFERED_BY = { Type = 'Frisbee' }
BUILT_BY = { Category1 = { { 'Frisbee', 20 }, { 'Top Spin', 2 } } }
VARIANT_FACETS = { { '', 22 } }
INSTALLS = { { _pageTitle = 'A', Name = 'A', Park = 'P', Country = 'USA',
	Status = 'operating', Facet1 = 'Top Spin' } }

html = run( {} )
check( 'a ride axis reads across two differently-named columns',
	html:find( 'productFacets__rowLabel">Type<', 1, true ) ~= nil
	and html:find( '>Top Spin<', 1, true ) ~= nil )
check( 'the ride axis keys off its own name, not its Cargo column',
	html:find( 'data-facet="type"', 1, true ) ~= nil
	and html:find( 'data-category1', 1, true ) == nil )
check( 'and its rows stamp under that key',
	html:find( 'data-type="Top Spin"', 1, true ) ~= nil )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
