-- Harness env for the *live* (non-sandbox) module names.
-- tenv.lua preloads the /sandbox variants Project 1 worked against; the current
-- Modules/Infobox/typed.lua requires the plain names, so alias them across.
-- Unlike the Project 1 drivers, this one loads the mirrored sources of record
-- directly rather than a snapshot copy, so it always tests what would be pushed.
-- Run from this directory.
require( 'tenv' )

local SRC  = '../../Infobox/'
local BASE = '../../Infobox.lua'

mw.language = mw.language or {}
mw.language.getContentLanguage = mw.language.getContentLanguage or function()
	return {
		lc        = function( _, s ) return s and s:lower() or s end,
		formatNum = function( _, n ) return tostring( n ) end,
		-- Module:PhotoGrid capitalises a card's status word with it; lc,
		-- formatNum and ucfirst are the only three the mirrored modules use.
		ucfirst   = function( _, s )
			if s == nil or s == '' then return s end
			return s:sub( 1, 1 ):upper() .. s:sub( 2 )
		end,
	}
end

local sandboxCommon = package.preload[ 'Module:Infobox/common/sandbox' ]
package.preload[ 'Module:Infobox/common' ] = function()
	local c = sandboxCommon()
	c.get_scalar = c.get_scalar or function( n, unit )
		return n .. ( unit and tostring( unit ) or '' )
	end
	-- get_list is the live module's one multi-value renderer, and both
	-- renderCategories and get_products go through it, so the mock has to run
	-- the real thing rather than a join -- an hlist is what the infobox emits.
	c.get_list = function( values )
		if values == nil or #values == 0 then return nil end
		return require( 'Module:List' ).makeList( 'horizontal', values )
	end
	local mockProduct = c.get_product
	c.get_products = function( components )
		if components == nil or #components == 0 then return nil end
		local parts = {}
		for _, comp in ipairs( components ) do
			table.insert( parts, mockProduct( comp.product, comp.variant ) )
		end
		return c.get_list( parts )
	end
	-- Which attractions should have a pin, and the slot that asks for one:
	-- the real thing, shared by the park's gap line and the attraction infobox.
	local real = dofile( SRC .. 'common.lua' )
	for _, name in ipairs( { 'isMapGapStatus', 'isShip', 'wantsCoordinates' } ) do
		c[ name ] = real[ name ]
	end
	-- Drivers mock the current title with only the fields they read; a real
	-- mw.title also has these two.
	c.setCoordGap = function( ... )
		local get = mw.title.getCurrentTitle
		mw.title.getCurrentTitle = function()
			local t = get()
			t.namespace = t.namespace or 0
			t.prefixedText = t.prefixedText or t.text
			t.fullUrl = t.fullUrl or function( self, query )
				return '//coasterpedia.net/index.php?title='
					.. self.prefixedText:gsub( ' ', '_' ) .. '&' .. query
			end
			return t
		end
		local ok, err = pcall( real.setCoordGap, ... )
		mw.title.getCurrentTitle = get
		if not ok then error( err, 0 ) end
	end
	return c
end
package.preload[ 'Module:Infobox' ] =
	function() return dofile( BASE ) end
package.preload[ 'Module:Infobox/values' ] =
	function() return dofile( SRC .. 'values.lua' ) end

local cargoUtils = package.preload[ 'Module:CargoUtils' ]
package.preload[ 'Module:CargoUtils' ] = function()
	local c = cargoUtils()
	-- Identities on purpose: an unescaped WHERE clause is what the drivers
	-- assert on. Keep these ahead of the graft below so the real escapers,
	-- which add backslashes, do not silently change every clause string.
	c.escapeLikePattern = c.escapeLikePattern or function( s ) return s end
	c.escapeSql = c.escapeSql or function( s ) return s end
	-- Everything else the layer-2 modules reach for -- cleanName, quoteList,
	-- buildWikilinkMatchClause -- comes from the real module. tenv's stub is
	-- two functions; Module:Travelling alone needs three more. Grafting only
	-- the gaps keeps the two deliberate offline stubs above intact.
	local real = dofile( '../../CargoUtils.lua' )
	for name, fn in pairs( real ) do
		if c[ name ] == nil then c[ name ] = fn end
	end
	return c
end

-- Module:Status's real lifecycle map, grafted onto tenv's render stub.
-- Module:Counts buckets every row through Status.group, and that name->group
-- map is the wiki's only one (Module:Status, DR-001), so a hand-written copy
-- here would be a second one to drift. The stub's get_pill/get_status stay:
-- four drivers assert on their PILL(...)/STATUS(...) markers.
local status = package.preload[ 'Module:Status' ]
package.preload[ 'Module:Status' ] = function()
	local s = status()
	s.group = s.group or dofile( '../../Status.lua' ).group
	return s
end

-- The real Module:ProductSchema, not a stub: which attraction table belongs to
-- which class, and which of them hold Product as a list, is exactly the
-- integration the product surfaces are being tested on. It requires
-- Module:CargoUtils, which is preloaded above.
package.preload[ 'Module:ProductSchema' ] = function()
	return dofile( '../../ProductSchema.lua' )
end

-- The real Module:List, not a stub: renderCategories and renderInline both
-- render through makeList( 'horizontal', ... ), so the hlist wrapper and the
-- Hlist/styles.css templatestyles tag are part of what the infobox emits.
-- It needs Module:TableTools, which is mirrored beside it.
package.preload[ 'Module:TableTools' ] = function()
	return dofile( '../../TableTools.lua' )
end
package.preload[ 'Module:List' ] = function()
	return dofile( '../../List.lua' )
end

-- The real Module:PhotoGrid: Module:ProductsByManufacturer draws its cards
-- through it, so the card markup the driver asserts on is the module's own.
-- Self-contained -- libraryUtil and mw.html, both already mocked.
package.preload[ 'Module:PhotoGrid' ] = function()
	return dofile( '../../PhotoGrid.lua' )
end

-- ── layer-2 aggregates (DR-004 §11) ─────────────────────────────────────────
-- The real modules, not stubs. Every one of them is render-free and reaches the
-- DB only through mw.ext.cargo.query, which each driver already mocks for its
-- own surface -- so the scope building, the table registry and the WHERE clauses
-- under test are the ones that would be pushed.
--
-- The whole layer goes in together rather than the two or three a driver names
-- today: they require each other (ManufacturerTally -> LinkTally -> Scope ->
-- Travelling), so a partial list only moves the "module not found" one require
-- deeper. Their dependencies close over Module:CargoUtils, Module:ProductSchema
-- and Module:Status, all preloaded above.
--
-- Module:Scope is the layer's floor: it holds the table registry, so an
-- unregistered dimension fails here exactly as it would on the wiki.
for _, name in ipairs( {
	'SchemaState', 'FuzzyDate', 'Travelling', 'Scope',
	'Counts', 'Records', 'Milestones', 'TimeSeries',
	'LinkTally', 'ManufacturerTally', 'ParkTally', 'ValueTally',
	'ProductRoster', 'ParkRoster', 'Roster', 'LeadImage', 'CoasterTracks', 'Continents',
	'Country handler',
} ) do
	package.preload[ 'Module:' .. name ] = function()
		return dofile( '../../' .. name .. '.lua' )
	end
end

-- ── run helpers ─────────────────────────────────────────────────────────────


-- env.lua's mw.html mock lacks :newline(), :css() and :done(), which
-- Module:AttractionsByProduct and Module:Tables chain. Patch every node,
-- including children, by wrapping :tag().
local function patchNode( node )
	if node == nil or node.__patched then return node end
	node.__patched = true
	if node.newline == nil then
		node.newline = function( self ) return self:wikitext( '\n' ) end
	end
	if node.css  == nil then node.css  = function( self ) return self end end
	if node.done == nil then node.done = function( self ) return self end end
	-- The real mw.html:attr() also takes a { name = value } table; env.lua's
	-- mock only handles the two-argument form.
	local attr = node.attr
	if attr ~= nil then
		node.attr = function( self, name, value )
			if type( name ) == 'table' then
				for k, v in pairs( name ) do attr( self, k, v ) end
				return self
			end
			return attr( self, name, value )
		end
	end
	local tag = node.tag
	if tag ~= nil then
		node.tag = function( self, ... ) return patchNode( tag( self, ... ) ) end
	end
	return node
end

local htmlCreate = mw.html.create
mw.html.create = function( ... ) return patchNode( htmlCreate( ... ) ) end

local Harness = {}

--- Fresh Typed instance over `args`, with Cargo capture reset.
function Harness.instance( args, cargoCfg )
	_G.__CARGO_ROWS = {}
	_G.__PP_LOG     = {}
	local Typed = dofile( SRC .. 'typed.lua' )
	return Typed:new( {
		frame = { args = args },
		title = 'Harness Test Page',
		cargo = cargoCfg or { table = 'Test_Products' },
	} )
end

--- The single captured Cargo row's data table (nil if nothing stored).
function Harness.row()
	local r = _G.__CARGO_ROWS[ 1 ]
	return r and r.data or nil
end

--- The declared Cargo type for `field`, read off the #cargo_declare preprocess.
function Harness.declaredType( field )
	for _, s in ipairs( _G.__PP_LOG or {} ) do
		if s:find( '#cargo_declare', 1, true ) then
			return s:match( '|' .. field .. '=([^|}]+)' )
		end
	end
	return nil
end

return Harness
