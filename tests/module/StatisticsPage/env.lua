-- Scribunto stand-ins: mw.html good enough to assert structure on, plus hooks
-- for the Cargo driver and template expansion.

-- ── Lua 5.1, because Scribunto is ─────────────────────────────────────────
-- This harness runs on lua5.4 and the wiki runs 5.1, so everything 5.4 added
-- is taken away again here. Without this the harness happily exercises code
-- the wiki cannot load, and the first anyone knows of it is a red Lua error on
-- an article: `table.unpack` shipped that way on 2026-09-22.
--
-- Runtime only. goto, ::labels::, //, <const> and the bitwise operators are
-- SYNTAX, which no shim can reach -- Tools/lua51-lint.py catches those, and
-- the README says to run it.
local unpack51 = unpack or table.unpack   -- captured before it is taken away
table.unpack, table.pack, table.move = nil, nil, nil
math.type, math.tointeger, math.ult = nil, nil, nil
string.pack, string.unpack, string.packsize = nil, nil, nil
coroutine.close, coroutine.isyieldable = nil, nil
utf8, rawlen = nil, nil

-- And 5.1 HAS these, which 5.4 dropped. Restored so that a module using them
-- is exercised as the wiki would exercise it, rather than failing here for a
-- reason the wiki would not have.
unpack = unpack51
loadstring = loadstring or load

local libraryUtil = {}
function libraryUtil.checkType( name, i, arg, expect, nilOk )
	if arg == nil and nilOk then return end
	if type( arg ) ~= expect then
		error( ("bad argument #%d to '%s' (%s expected, got %s)"):format( i, name, expect, type( arg ) ), 3 )
	end
end
function libraryUtil.checkTypeForNamedArg( name, argName, arg, expect, nilOk )
	if arg == nil and nilOk then return end
	if type( arg ) ~= expect then
		error( ("bad named argument %s to '%s' (%s expected, got %s)"):format( argName, name, expect, type( arg ) ), 3 )
	end
end
package.preload['libraryUtil'] = function() return libraryUtil end
package.preload['strict'] = function() return {} end

local Html = {}
Html.__index = Html
local function esc( s ) return ( tostring( s ):gsub( '&', '&amp;' ):gsub( '<', '&lt;' ):gsub( '>', '&gt;' ) ) end

local function newNode( tagName )
	-- NB: tagName, not tag -- `tag` is a method and would be shadowed.
	return setmetatable( { tagName = tagName, classes = {}, kids = {}, attrs = {}, attrOrder = {} }, Html )
end
function Html:tag( name ) local n = newNode( name ); table.insert( self.kids, n ); return n end
function Html:addClass( c ) for w in tostring( c ):gmatch( '%S+' ) do table.insert( self.classes, w ) end; return self end
--- Attributes print in the order they were set, as Scribunto's do.
function Html:attr( k, v )
	if self.attrs[ k ] == nil then table.insert( self.attrOrder, k ) end
	self.attrs[ k ] = v
	return self
end
--- Scribunto writes inline CSS as style="prop:value;prop:value".
function Html:node( n ) if n ~= nil then table.insert( self.kids, n ) end; return self end

function Html:css( k, v )
	return self:attr( 'style', ( self.attrs.style and ( self.attrs.style .. ';' ) or '' ) .. k .. ':' .. v )
end
function Html:wikitext( t ) if t ~= nil then table.insert( self.kids, tostring( t ) ) end; return self end
--- Real methods the mock had not needed until something called them. done()
--- walks back up in Scribunto; here every builder keeps its own handle, so
--- returning self is enough to keep a chain running.
function Html:done() return self end
function Html:newline() table.insert( self.kids, '\n' ); return self end
function Html:allDone() return self end
function Html:__tostring()
	-- mw.html.create() with no tag is a fragment: its children and nothing else.
	if not self.tagName then
		local out = {}
		for _, kid in ipairs( self.kids ) do out[ #out + 1 ] = tostring( kid ) end
		return table.concat( out )
	end
	local out = { '<' .. self.tagName }
	if #self.classes > 0 then out[ #out + 1 ] = ' class="' .. table.concat( self.classes, ' ' ) .. '"' end
	for _, k in ipairs( self.attrOrder ) do out[ #out + 1 ] = ' ' .. k .. '="' .. esc( self.attrs[ k ] ) .. '"' end
	out[ #out + 1 ] = '>'
	for _, kid in ipairs( self.kids ) do out[ #out + 1 ] = tostring( kid ) end
	out[ #out + 1 ] = '</' .. self.tagName .. '>'
	return table.concat( out )
end

_G.CARGO_DRIVER = function() return {} end
_G.EXPANDED = {}

mw = {
	html = { create = function( t ) return newNode( t ) end },
	text = {
		trim = function( s ) return ( tostring( s ):gsub( '^%s+', '' ):gsub( '%s+$', '' ) ) end,
		--- "a", "a and b", "a, b and c" — the real one's default separators.
		listToText = function( list )
			local n = #list
			if n == 0 then return '' end
			if n == 1 then return tostring( list[ 1 ] ) end
			local head = {}
			for i = 1, n - 1 do head[ i ] = tostring( list[ i ] ) end
			return table.concat( head, ', ' ) .. ' and ' .. tostring( list[ n ] )
		end,
	},
	ustring = { len = function( s ) return #tostring( s ) end, lower = string.lower, upper = string.upper },
	ext = { cargo = { query = function( t, f, o ) return _G.CARGO_DRIVER( t, f, o ) end } },
	language = {
		getContentLanguage = function()
			-- Methods are called with ':' so each takes self first.
			return {
				lc = function( _, x ) return string.lower( tostring( x ) ) end,
				uc = function( _, x ) return string.upper( tostring( x ) ) end,
				ucfirst = function( _, x ) x = tostring( x ); return x:sub( 1, 1 ):upper() .. x:sub( 2 ) end,
				lcfirst = function( _, x ) x = tostring( x ); return x:sub( 1, 1 ):lower() .. x:sub( 2 ) end,
				--- MediaWiki date codes, enough of them to assert on: 'Y' is
				--- the year and 'M' the abbreviated month. A year-only date is
				--- stored as its 1 January, so printing one as a day would
				--- invent a January — which is why precision travels with it.
				formatDate = function( _, format, stamp )
					local y, m, d = tostring( stamp ):match( '^(%d%d%d%d)-(%d%d)-(%d%d)' )
					if not y then return tostring( stamp ) end
					local months = { 'Jan','Feb','Mar','Apr','May','Jun',
						'Jul','Aug','Sep','Oct','Nov','Dec' }
					-- 'j' first: the month names hold no lower-case j, and
					-- 'Y' last, since no month holds an upper-case Y.
					local out = format:gsub( 'j', tostring( tonumber( d ) ) )
					out = out:gsub( 'M', months[ tonumber( m ) ] or m )
					return ( out:gsub( 'Y', y ) )
				end,
				formatNum = function( _, n )
					local i, f = tostring( n ):match( '^(%-?%d+)(.*)$' )
					if not i then return tostring( n ) end
					local out = i:reverse():gsub( '(%d%d%d)', '%1,' ):reverse():gsub( '^,', '' )
					return out .. f
				end,
			}
		end,
	},
	log = function() end,
	-- fullUrl as Scribunto builds it: the page, then the query sorted by key so
	-- a test can assert on it whole.
	uri = { fullUrl = function( page, query )
		local keys, parts = {}, {}
		for k in pairs( query or {} ) do table.insert( keys, k ) end
		table.sort( keys )
		for _, k in ipairs( keys ) do table.insert( parts, k .. '=' .. tostring( query[ k ] ) ) end
		return '//coasterpedia.net/wiki/' .. page .. ( #parts > 0 and ( '?' .. table.concat( parts, '&' ) ) or '' )
	end },
	logObject = function() end,
	-- MediaWiki normalises a title: underscores are spaces and the first letter
	-- is capital, which is how Cargo's _pageName holds it.
	addWarning = function( text ) table.insert( _G.WARNINGS, text ) end,
	title = { new = function( t )
				local norm = tostring( t ):gsub( '_', ' ' )
				norm = norm:sub( 1, 1 ):upper() .. norm:sub( 2 )
				-- exists is read lazily, as in MediaWiki: making a title is free,
				-- asking whether it exists is the expensive lookup.
				return setmetatable( { prefixedText = norm }, { __index = function( _, k )
					if k == 'exists' then return ( _G.TITLE_EXISTS == nil ) or _G.TITLE_EXISTS( t ) end
				end } )
			  end,
			  getCurrentTitle = function()
				  local t = _G.CURRENT_TITLE or '2023 in rides'
				  return { prefixedText = t, text = t }
			  end },
	getCurrentFrame = function() return _G.FRAME end,
}

_G.WARNINGS = {}

_G.FRAME = {
	args = {},
	expandTemplate = function( _, o )
		local v = tostring( o.args[ 1 ] )
		if o.title == 'Flag' then return '<span class="flag-icon">[[File:' .. v .. '.svg|20px]]</span>' end
		table.insert( _G.EXPANDED, { title = o.title, value = v } )
		return ('<span class="convertable-length">%s %s</span>'):format(
			v, o.title == 'Metres' and 'metres' or 'km/h' )
	end,
	-- templatestyles as a marker; anything else (Extension:Details) as the tag
	-- it emits, class carried and open omitted when 'no'.
	extensionTag = function( _, o )
		if o.name == 'templatestyles' then return '<!--ts:' .. o.args.src .. '-->' end
		local args = o.args or {}
		return '<' .. o.name .. ( args.class and ( ' class="' .. args.class .. '"' ) or '' )
			.. ( args.open == 'yes' and ' open' or '' ) .. '>' .. ( o.content or '' ) .. '</' .. o.name .. '>'
	end,
}
