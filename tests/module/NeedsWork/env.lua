-- Harness environment for Module:NeedsWork. Scribunto is Lua 5.1; this runs on
-- 5.4, so the 5.2+ additions are removed first and the harness fails the way
-- the wiki would.
table.unpack, table.pack, table.move = nil, nil, nil
math.type, math.tointeger, math.ult = nil, nil, nil
string.pack, string.unpack, string.packsize = nil, nil, nil
utf8, rawlen = nil, nil
unpack = function( t, i, j ) i = i or 1; j = j or #t; if i > j then return end; return t[ i ], unpack( t, i + 1, j ) end
loadstring = load

dofile( '../MapData-harness/env.lua' )

local MONTHS = { 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December' }

mw.text.trim = function( s ) return ( tostring( s or '' ):gsub( '^%s+', '' ):gsub( '%s+$', '' ) ) end
mw.text.split = function( s, sep, plain )
	local out, i = {}, 1
	while true do
		local a, b = string.find( s, sep, i, plain )
		if not a then out[ #out + 1 ] = s:sub( i ); break end
		out[ #out + 1 ] = s:sub( i, a - 1 ); i = b + 1
	end
	return out
end
mw.ustring.lower = string.lower
mw.getContentLanguage = function()
	return {
		formatDate = function( _, fmt, iso )
			local y, m, d = iso:match( '^(%d+)%-(%d+)%-(%d+)$' )
			return tonumber( d ) .. ' ' .. MONTHS[ tonumber( m ) ] .. ' ' .. y
		end
	}
end

-- The real vocabulary, read from the gadget's JSON with a tiny decoder that
-- handles exactly the shapes that file uses.
local function readJson( path )
	local f = assert( io.open( path ) ); local s = f:read( '*a' ); f:close()
	s = s:gsub( '"(%w+)"%s*:', '["%1"]=' ):gsub( '%[(%s*{)', '{%1' ):gsub( '}(%s*)%]', '}%1}' ):gsub( ':%s*true', '=true' )
	return assert( load( 'return ' .. s ) )()
end
local VOCAB = readJson( '../../Gadgets/Patrol/patrol-reasons.json' )
mw.loadJsonData = function( page )
	assert( page == 'MediaWiki:Gadget-patrol-reasons.json', 'unexpected page ' .. page )
	return VOCAB
end
