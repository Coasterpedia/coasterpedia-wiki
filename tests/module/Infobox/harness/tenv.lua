-- Typed-specific harness environment.
-- Loads the bundled mw.html/libraryUtil mock (env.lua), then patches the extra
-- mw surface Module:Infobox/typed touches and preloads deterministic stubs for
-- the value-formatting deps. 2A touches only engine/entries plumbing, so these
-- stubs are held identical across the orig vs refactored runs — any output diff
-- therefore isolates the engine change, not the stubs.

require( 'env' )   -- installs mw.html, libraryUtil, and base preloads

-- ── extend mw ───────────────────────────────────────────────────────────────
mw.text.trim = function( s )
	if s == nil then return nil end
	return ( s:gsub( '^%s+', '' ):gsub( '%s+$', '' ) )
end
mw.text.jsonEncode = function( t )
	local function enc( v )
		local tv = type( v )
		if tv == 'string' then return '"' .. v:gsub( '\\', '\\\\' ):gsub( '"', '\\"' ) .. '"' end
		if tv == 'number' or tv == 'boolean' then return tostring( v ) end
		if tv == 'table' then
			-- array?
			local n = 0
			for _ in pairs( v ) do n = n + 1 end
			local isArr = ( #v == n )
			if isArr then
				local parts = {}
				for _, item in ipairs( v ) do parts[ #parts + 1 ] = enc( item ) end
				return '[' .. table.concat( parts, ',' ) .. ']'
			end
			local keys = {}
			for k in pairs( v ) do keys[ #keys + 1 ] = k end
			table.sort( keys )
			local parts = {}
			for _, k in ipairs( keys ) do parts[ #parts + 1 ] = '"' .. k .. '":' .. enc( v[ k ] ) end
			return '{' .. table.concat( parts, ',' ) .. '}'
		end
		return 'null'
	end
	return enc( t )
end
mw.text.JSON_PRETTY = 1

mw.ustring.lower = function( s ) return s and s:lower() or s end
mw.ustring.format = string.format
-- Characters, not bytes, as Scribunto counts them: Infobox/typed checks a value
-- against Cargo's 300-character String column with it.
mw.ustring.len = mw.ustring.len or function( s ) return utf8.len( s ) or #s end

-- namespace is settable per-run (0 = main/store, 10 = template/declare)
_G.__HARNESS_NS = 0
mw.title.getCurrentTitle = function()
	return { text = 'Harness Test Page', namespace = _G.__HARNESS_NS }
end

-- mw.title.new: existence is settable per-run, defaulting to "the page exists".
-- Category-existence gates (a product category is only emitted for a category
-- that exists) run through this.
_G.__TITLE_EXISTS = true
mw.title.new = function( text, ns )
	return { text = text, namespace = ns or 0, exists = _G.__TITLE_EXISTS }
end

-- cargo.store captures rows instead of touching a DB
_G.__CARGO_ROWS = {}
mw.ext = mw.ext or {}
mw.ext.cargo = {
	store = function( tbl, data )
		table.insert( _G.__CARGO_ROWS, { table = tbl, data = data } )
	end,
}

-- Faithful-enough frame: extensionTag renders a real <name ...>content</name>
-- (env.lua's stub only handled templatestyles); preprocess/callParserFunction
-- are deterministic identities so collapsible sections and declares don't crash.
mw.getCurrentFrame = function()
	return {
		extensionTag = function( _, t )
			local attrs = ''
			if t.args then
				for k, v in pairs( t.args ) do
					attrs = attrs .. string.format( ' %s="%s"', k, tostring( v ) )
				end
			end
			return string.format( '<%s%s>%s</%s>',
				t.name, attrs, tostring( t.content or '' ), t.name )
		end,
		preprocess = function( _, s )
			_G.__PP_LOG = _G.__PP_LOG or {}
			table.insert( _G.__PP_LOG, tostring( s ) )
			return '[[PP:' .. tostring( s ) .. ']]'
		end,
		callParserFunction = function( _, name, args )
			return '[[PF:' .. tostring( name ) .. ']]'
		end,
	}
end

-- ── deterministic dependency stubs ──────────────────────────────────────────
package.preload[ 'strict' ] = function() return {} end

package.preload[ 'Module:Yesno' ] = function()
	return function( v, default )
		if v == 'yes' or v == true then return true end
		if v == 'no'  or v == false then return false end
		return default
	end
end

package.preload[ 'Module:Arguments' ] = function()
	return { getArgs = function( frame ) return frame.args or frame end }
end

package.preload[ 'Module:CargoUtils' ] = function()
	return {
		-- returns a link target for [[X]]/[[X|Y]], else nil (keeps original)
		extractLinkTarget = function( s )
			if type( s ) ~= 'string' then return nil end
			return s:match( '%[%[%s*([^%]|]+)' )
		end,
		-- live version resolves the target through a redirect lookup; offline it
		-- is the target itself. nil/plain text yield nil without querying.
		cleanParameter = function( s )
			if type( s ) ~= 'string' then return nil end
			return s:match( '%[%[%s*([^%]|]+)' )
		end,
	}
end

package.preload[ 'Module:UnitConverter' ] = function()
	return {
		switchUnit = function( stored, units, target, fmt )
			if stored == nil then return nil end
			return tostring( stored ) .. '->' .. tostring( target )
		end,
	}
end

package.preload[ 'Module:Status' ] = function()
	return {
		get_pill   = function( s ) return 'PILL(' .. tostring( s ) .. ')' end,
		get_status = function( s ) return 'STATUS(' .. tostring( s ) .. ')' end,
	}
end

package.preload[ 'Module:TemplateData/values' ] = function()
	return { state = { 'CA', 'NY' }, country = { 'USA', 'UK' } }
end

package.preload[ 'Module:Icon' ] = function()
	return {
		_icon  = function( d ) return 'ICON(' .. tostring( d.filename ) .. ')' end,
		-- The empty-slot prompt and placeholder now render their glyph through
		-- Module:Icon.render; echo the file so tests can see which icon shipped.
		render = function( d ) return 'ICON(' .. tostring( d.icon ) .. ')' end,
	}
end

-- common: deterministic formatting + the setCoordIndicator SIDE CHANNEL that
-- inserts an indicator straight into base.entries (mirrors the live module).
package.preload[ 'Module:Infobox/common/sandbox' ] = function()
	return {
		processDate  = function( s ) return s end,
		processCoord = function( lat, long )
			if lat == nil or long == nil then return nil end
			return tostring( lat ) .. ',' .. tostring( long )
		end,
		setCoordIndicator = function( lat, long, base )
			-- inserts a top-level indicator via base.entries (side channel)
			base:renderIndicator( { data = 'COORD ' .. tostring( lat ) .. ',' .. tostring( long ) } )
		end,
		get_length = function( c, unit ) return c .. ' ' .. tostring( unit ) end,
		get_speed  = function( c, unit ) return c .. ' ' .. tostring( unit ) end,
		get_weight = function( c, unit ) return c .. ' ' .. tostring( unit ) end,
		get_section = function( sec, sub )
			if sec == nil then return nil end
			return sub and ( sec .. ' / ' .. sub ) or sec
		end,
		get_product = function( p, v )
			if p == nil then return nil end
			return v and ( p .. ' ' .. v ) or p
		end,
		-- mirrors the live get_products: slot order, ' / ' joined, each variant
		-- staying attached to its own product
		get_products = function( components )
			if components == nil or #components == 0 then return nil end
			local parts = {}
			for _, c in ipairs( components ) do
				table.insert( parts, c.variant
					and ( c.product .. ' ' .. c.variant ) or c.product )
			end
			return table.concat( parts, ' / ' )
		end,
		get_dimensions = function( a, b, imp )
			if a == nil and b == nil then return nil end
			return ( a or '?' ) .. 'x' .. ( b or '?' ) .. ( imp and ' ft' or ' m' )
		end,
		get_attraction_subheading = function( park, owner, loc, state, country )
			local parts = {}
			for _, v in ipairs( { park, owner, loc, state, country } ) do
				if v then parts[ #parts + 1 ] = v end
			end
			return '[' .. table.concat( parts, ' | ' ) .. ']'
		end,
	}
end
