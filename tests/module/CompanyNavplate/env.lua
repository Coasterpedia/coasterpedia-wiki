-- Harness environment for Module:CompanyParks and Module:Navplate/Company.
-- Scribunto is Lua 5.1; the 5.2+ additions are removed so the harness fails
-- the way the wiki would.
table.unpack, table.pack, table.move = nil, nil, nil
math.type, math.tointeger, math.ult = nil, nil, nil
string.pack, string.unpack, string.packsize = nil, nil, nil
utf8, rawlen = nil, nil
unpack = function( t, i, j ) i = i or 1; j = j or #t; if i > j then return end; return t[ i ], unpack( t, i + 1, j ) end
loadstring = load

dofile( '../MapData-harness/env.lua' )

mw.text.trim = function( s ) return ( tostring( s or '' ):gsub( '^%s+', '' ):gsub( '%s+$', '' ) ) end
mw.ustring.lower = string.lower
mw.language = { getContentLanguage = mw.getContentLanguage }

-- extensionTag renders the tag itself, so <details>/<summary> and their
-- attributes reach the assertions.
local frame = {
	args = {},
	extensionTag = function( _, t )
		local attrs = {}
		for k, v in pairs( t.args or {} ) do attrs[ #attrs + 1 ] = string.format( ' %s="%s"', k, v ) end
		table.sort( attrs )
		if t.content == nil then return '<' .. t.name .. table.concat( attrs ) .. '/>' end
		return '<' .. t.name .. table.concat( attrs ) .. '>' .. t.content .. '</' .. t.name .. '>'
	end,
}
mw.getCurrentFrame = function() return frame end

-- Pages by title: { id, namespace, isRedirect, redirectTarget }.
PAGES = {}
mw.title.new = function( text ) return PAGES[ text ] end
CURRENT = { text = 'Harness Test Page', id = 0, namespace = 0 }
mw.title.getCurrentTitle = function() return CURRENT end

-- Every query is recorded and answered by CARGO(tables, fields, args).
QUERIES = {}
CARGO = function() return {} end
mw.ext = { cargo = { query = function( tables, fields, args )
	QUERIES[ #QUERIES + 1 ] = { tables = tables, fields = fields, args = args or {} }
	return CARGO( tables, fields, args or {} )
end } }

local here = '../'
for name, file in pairs{
	[ 'Module:CargoUtils' ] = 'CargoUtils.lua', [ 'Module:Common' ] = 'Common.lua',
	[ 'Module:Navplate' ] = 'Navplate.lua', [ 'Module:CompanyParks' ] = 'CompanyParks.lua',
	[ 'Module:Navplate/Company' ] = 'Navplate/Company.lua',
} do package.preload[ name ] = function() return dofile( here .. file ) end end
package.preload[ 'strict' ] = function() return true end
