-- Minimal Scribunto-ish environment: enough of mw.html + libraryUtil to
-- exercise Module:Infobox.renderStat and the real Module:Icon it calls.

-- ── mw.html builder ────────────────────────────────────────────────────────
local Html = {}
Html.__index = Html

local function create( tag )
	return setmetatable(
		{ tagName = tag, classes = {}, attrs = {}, order = {}, children = {} },
		Html
	)
end

function Html:addClass( c )
	if c ~= nil and c ~= '' then table.insert( self.classes, c ) end
	return self
end

function Html:attr( k, v )
	if self.attrs[ k ] == nil then table.insert( self.order, k ) end
	self.attrs[ k ] = v
	return self
end

function Html:wikitext( s )
	if s ~= nil then table.insert( self.children, tostring( s ) ) end
	return self
end

function Html:tag( t )
	local child = create( t )
	child.parent = self
	table.insert( self.children, child )
	return child
end

function Html:node( n )
	if n ~= nil then
		if type( n ) == 'table' then n.parent = self end
		table.insert( self.children, n )
	end
	return self
end

function Html:done() return self.parent or self end

local function esc( s )
	return ( tostring( s ):gsub( '&', '&amp;' ):gsub( '"', '&quot;' ) )
end

Html.__tostring = function( self )
	local inner = {}
	for _, ch in ipairs( self.children ) do inner[ #inner + 1 ] = tostring( ch ) end
	inner = table.concat( inner )
	if self.tagName == nil then return inner end            -- fragment (mw.html.create())
	local parts = {}
	if #self.classes > 0 then
		parts[ #parts + 1 ] = string.format( 'class="%s"', esc( table.concat( self.classes, ' ' ) ) )
	end
	for _, k in ipairs( self.order ) do
		parts[ #parts + 1 ] = string.format( '%s="%s"', k, esc( self.attrs[ k ] ) )
	end
	local attrStr = #parts > 0 and ( ' ' .. table.concat( parts, ' ' ) ) or ''
	return string.format( '<%s%s>%s</%s>', self.tagName, attrStr, inner, self.tagName )
end

-- ── mw global ──────────────────────────────────────────────────────────────
mw = {
	html = { create = create },
	ustring = { format = string.format },
	text = {
		split = function( s, sep, plain )
			local out = {}
			for piece in ( s .. sep ):gmatch( '(.-)' .. sep:gsub( '%p', '%%%1' ) ) do
				out[ #out + 1 ] = piece
			end
			return out
		end,
	},
	title = {
		getCurrentTitle = function() return { text = 'Harness Test Page' } end,
		-- MediaWiki's normalisation: underscores are spaces, the first letter capital.
		new = function( t )
			local norm = tostring( t ):gsub( '_', ' ' )
			return { prefixedText = norm:sub( 1, 1 ):upper() .. norm:sub( 2 ) }
		end,
	},
	getContentLanguage = function()
		return { formatNum = function( _, n ) return tostring( n ) end }
	end,
	getCurrentFrame = function()
		return {
			extensionTag = function( _, t )
				return '<templatestyles src="' .. ( t.args and t.args.src or '' ) .. '"/>'
			end,
		}
	end,
}

-- ── libraryUtil (faithful enough) ──────────────────────────────────────────
local libraryUtil = {}
function libraryUtil.checkType( name, argIdx, arg, expectType, nilOk )
	if arg == nil and nilOk then return end
	if type( arg ) ~= expectType then
		error( string.format(
			"bad argument #%d to '%s' (%s expected, got %s)",
			argIdx, name, expectType, type( arg ) ), 3 )
	end
end
function libraryUtil.checkTypeMulti( name, argIdx, arg, expectTypes )
	local t = type( arg )
	for _, e in ipairs( expectTypes ) do if t == e then return end end
	error( string.format(
		"bad argument #%d to '%s' (%s expected, got %s)",
		argIdx, name, table.concat( expectTypes, ' or ' ), t ), 3 )
end

package.preload[ 'libraryUtil' ] = function() return libraryUtil end
package.preload[ 'Module:Icon' ] = function() return dofile( 'Module_Icon.lua' ) end
package.preload[ 'Module:Infobox/sandbox' ] = function() return dofile( 'Module_Infobox.lua' ) end
