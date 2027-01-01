-- §10.5/§10.6 end-to-end on the real Module:Infobox/water slide: component slots
-- reaching Cargo, Class as a list, and both category loops walking every slot
-- rather than slot 1 alone.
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
package.preload[ 'Module:Infobox/tiered' ] = function() return dofile( 'Module_Infobox_tiered.lua' ) end
mw.ext.cargo.query = function() return {} end

local PAGE = { text = 'Colossal Curl', prefixedText = 'Colossal Curl', namespace = 0, id = 9002 }
mw.title.getCurrentTitle = function() return PAGE end

local function run( args, ns )
	PAGE.namespace = ns or 0
	_G.__HARNESS_NS = PAGE.namespace
	_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
	local M = dofile( '../../Infobox/water slide.lua' )
	local html = M.main( { args = args,
		callParserFunction = function() return '' end,
		preprocess = function( _, s ) return s end } )
	local slide, comps = nil, {}
	for _, r in ipairs( _G.__CARGO_ROWS ) do
		if r.table == 'Water_Slide_Components' then comps[ #comps + 1 ] = r.data
		elseif r.table == 'Water_Slides' then slide = r.data end
	end
	return html, slide, comps
end

-- ── Colossal Curl: TORNADO 24 + TornadoWAVE 60, both tube ───────────────────

local ARGS = {
	name = 'Colossal Curl', status = 'operating',
	product          = '[[TORNADO (ProSlide product)|TORNADO]]',
	product_variant  = '24',
	product2         = '[[TornadoWAVE (ProSlide product)|TornadoWAVE]]',
	product_variant2 = '60',
	class = 'Tube',
}
local html, slide, comps = run( ARGS )

check( 'two component rows reach Cargo', #comps == 2, #comps )
check( 'each keeps its own variant',
	comps[1].Product_Variant == '24' and comps[2].Product_Variant == '60' )
check( 'each component carries its own product link, as the parent list does',
	comps[1].Product == '[[TORNADO (ProSlide product)|TORNADO]]'
		and comps[2].Product == '[[TornadoWAVE (ProSlide product)|TornadoWAVE]]',
	comps[1].Product .. ' / ' .. comps[2].Product )
check( 'and the infobox renders the editor\'s labels',
	has( html, '|TORNADO]]' ) and has( html, '|TornadoWAVE]]' ) )
check( 'the slide row lists both products',
	slide.Product == '[[TORNADO (ProSlide product)|TORNADO]]#[[TornadoWAVE (ProSlide product)|TornadoWAVE]]',
	slide.Product )
check( 'the slide row lists both variants', slide.Product_Variant == '24#60', slide.Product_Variant )
check( 'both products render in the infobox',
	has( html, 'TORNADO' ) and has( html, 'TornadoWAVE' ) )
check( 'a category per component',
	has( html, '[[Category:TORNADO (ProSlide product)]]' )
		and has( html, '[[Category:TornadoWAVE (ProSlide product)]]' ) )

-- ── Anaconda (Océade): one product, body AND tube ───────────────────────────

local html2, slide2, comps2 = run( {
	name = 'Anaconda', status = 'operating',
	product = '[[Magic Oval (Van Egdom product)|Magic Oval]]',
	class1 = 'Body', class2 = 'Tube',
} )
check( 'a single component can carry several classes',
	slide2.Class == 'Body#Tube', slide2.Class )
check( 'still one component row', #comps2 == 1, #comps2 )
check( 'a multi-class slide lands in both class categories',
	has( html2, '[[Category:Body water slides]]' )
		and has( html2, '[[Category:Tube water slides]]' ) )

-- ── the common case is untouched ────────────────────────────────────────────

local html3, slide3, comps3 = run( {
	name = 'Aspen Falls', status = 'operating',
	product = '[[TurboTWISTER (ProSlide product)|TurboTWISTER]]', class = 'Tube',
} )
check( 'bare |class= is still slot 1', slide3.Class == 'Tube', slide3.Class )
check( 'bare |product= still stores one product',
	slide3.Product == '[[TurboTWISTER (ProSlide product)|TurboTWISTER]]', slide3.Product )
check( 'one component row', #comps3 == 1, #comps3 )
check( 'one class category', has( html3, '[[Category:Tube water slides]]' ) )

-- ── Multi is retired: the pages still using it are told, and stay in the list ──

local html4, slide4 = run( { name = 'Zuluu Hill', status = 'operating', class = 'Multi' } )
check( 'an old Multi page keeps what it says', slide4.Class == 'Multi', slide4.Class )
check( 'Multi raises a validation error', has( html4, 'not a recognised value' ) )
check( 'and stays in its category, which lists the pages to convert',
	has( html4, '[[Category:Multi water slides]]' ) )

-- ── an unknown class is still rejected ──────────────────────────────────────

local html5 = run( { name = 'X', status = 'operating', class = 'Raft' } )
check( 'an unrecognised class still errors', has( html5, 'not a recognised value' ) )

-- ── template namespace: declares, no stores ─────────────────────────────────

local _, _, compsT = run( {}, 10 )
local decl = table.concat( _G.__PP_LOG or {}, '\n' )
check( 'the slide template attaches to the component table',
	has( decl, '{{#cargo_attach:_table=Water_Slide_Components}}' ) )
check( 'the slide template declares only Water_Slides',
	select( 2, decl:gsub( '#cargo_declare', '' ) ) == 1
		and has( decl, '_table=Water_Slides' ) )

-- ── the component table's own declaring template ────────────────────────────

local M = dofile( '../../Infobox/water slide.lua' )
PAGE.namespace = 10
_G.__HARNESS_NS, _G.__CARGO_ROWS, _G.__PP_LOG = 10, {}, {}
local declOnly = M.componentTable( { args = {},
	callParserFunction = function() return '' end,
	preprocess = function( _, s ) return s end } )
check( 'the declaring template declares the component table',
	has( declOnly, '_table=Water_Slide_Components' ), declOnly )
check( 'with the schema the infobox writes rows against',
	has( declOnly, 'Ordering=Integer' ) and has( declOnly, 'Product=Wikitext string' )
		and has( declOnly, 'Product_Variant=String' ), declOnly )
check( 'and renders no infobox', not has( declOnly, 'infobox' ), declOnly )

PAGE.namespace = 0
_G.__HARNESS_NS, _G.__CARGO_ROWS, _G.__PP_LOG = 0, {}, {}
local declInArticle = M.componentTable( { args = {},
	callParserFunction = function() return '' end,
	preprocess = function( _, s ) return s end } )
check( 'the declaring template is inert in an article', declInArticle == '', declInArticle )
check( 'and stores nothing', #_G.__CARGO_ROWS == 0, #_G.__CARGO_ROWS )
check( 'Class declares as a # list', has( decl, 'Class=List (#) of String' ) )
check( 'no component rows stored in template namespace', #compsT == 0, #compsT )

print( '' )
print( '=== water slide components + class: ' .. pass .. ' passed, ' .. fail .. ' failed ===' )
os.exit( fail == 0 and 0 or 1 )
