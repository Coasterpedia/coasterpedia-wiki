require( 'env' )

-- Bits of Scribunto the shared harness doesn't mock, added here so env.lua
-- stays module-agnostic and reusable.
mw.text.trim = function( s ) return ( tostring( s ):gsub( '^%s+', '' ):gsub( '%s+$', '' ) ) end

-- Scribunto's nowiki character map, verbatim. Everything else it does (line-start
-- markup, ----, __, ://) cannot fire on a JSON payload of names and numbers.
local NOWIKI = {
	['"'] = '&#34;', ['&'] = '&#38;', ["'"] = '&#39;', ['<'] = '&#60;',
	['='] = '&#61;', ['>'] = '&#62;', ['['] = '&#91;', [']'] = '&#93;',
	['{'] = '&#123;', ['|'] = '&#124;', ['}'] = '&#125;',
}
mw.text.nowiki = function( s ) return ( tostring( s ):gsub( '["&\'<=>%[%]{|}]', NOWIKI ) ) end

local function encode( v )
	local t = type( v )
	if t == 'nil' then return 'null'
	elseif t == 'boolean' then return tostring( v )
	elseif t == 'number' then
		if v == math.floor( v ) and math.abs( v ) < 1e15 then return string.format( '%d', v ) end
		return string.format( '%.6f', v )
	elseif t == 'string' then
		return '"' .. v:gsub( '[\\"]', '\\%0' ):gsub( '\n', '\\n' ) .. '"'
	end
	-- array vs object
	local n = 0
	for _ in pairs( v ) do n = n + 1 end
	if #v == n then
		local parts = {}
		for _, item in ipairs( v ) do table.insert( parts, encode( item ) ) end
		return '[' .. table.concat( parts, ',' ) .. ']'
	end
	local keys = {}
	for k in pairs( v ) do table.insert( keys, k ) end
	table.sort( keys )
	local parts = {}
	for _, k in ipairs( keys ) do table.insert( parts, encode( tostring( k ) ) .. ':' .. encode( v[ k ] ) ) end
	return '{' .. table.concat( parts, ',' ) .. '}'
end
mw.text.jsonEncode = encode

package.preload[ 'strict' ] = function() return {} end
mw.ext = { cargo = dofile( 'cargo_stub.lua' ) }

package.preload[ 'Module:CargoUtils' ] = function() return dofile( 'Module_CargoUtils.lua' ) end
package.preload[ 'Module:Arguments' ] = function()
	return { getArgs = function( frame ) return ( frame and frame.args ) or {} end }
end

local MapData = dofile( 'Module_MapData.lua' )

local function payload( html )
	local json = html:match( '<div class="cp%-map%-data[^"]*"[^>]*>(.*)</div>' )
	-- The gadget reads the div back with .textContent, which decodes the entities
	-- nowiki wrote. Assert against the JSON the gadget actually parses.
	return ( json:gsub( '&#(%d+);', function( n ) return string.char( tonumber( n ) ) end ) )
end

local function jsonFile( name, str )
	local f = assert( io.open( name, 'w' ) )
	f:write( str )
	f:close()
	return #str
end

-- ── Tier 1: countries ─────────────────────────────────────────────────────
local countries = payload( MapData.countries( { args = {} } ) )
local nCountries = select( 2, countries:gsub( '"c":', '' ) )
print( string.format( 'countries : %4d rows  %8d bytes', nCountries, jsonFile( 'out_countries.json', countries ) ) )

-- ── Tier 2: parks ─────────────────────────────────────────────────────────
local parks = payload( MapData.parks( { args = {} } ) )
local nParks = select( 2, parks:gsub( '"p":', '' ) )
print( string.format( 'parks     : %4d rows  %8d bytes', nParks, jsonFile( 'out_parks.json', parks ) ) )

-- ── Tier 3: bbox (Orlando) ────────────────────────────────────────────────
local bbox = payload( MapData.bbox( { args = { s = '28.2', n = '28.7', w = '-81.8', e = '-81.2' } } ) )
local nBbox = select( 2, bbox:gsub( '"p":', '' ) )
print( string.format( 'bbox/Orl  : %4d rows  %8d bytes', nBbox, jsonFile( 'out_bbox.json', bbox ) ) )

-- ── Assertions ────────────────────────────────────────────────────────────
local fails = 0
local function check( label, ok, detail )
	if not ok then fails = fails + 1; print( '  FAIL ' .. label .. ( detail and ( ' -- ' .. detail ) or '' ) )
	else print( '  ok   ' .. label ) end
end
print( '\nassertions:' )

-- every attraction is counted exactly once across the country tier
local total = 0
for n in countries:gmatch( '"t":(%d+)' ) do total = total + tonumber( n ) end
check( 'country tier totals 7624', total == 7624, 'got ' .. total )

local parkTotal = 0
for n in parks:gmatch( '"t":(%d+)' ) do parkTotal = parkTotal + tonumber( n ) end
check( 'park tier totals 7611 (7624 less the 13 with no park)', parkTotal == 7611, 'got ' .. parkTotal )

-- USA centroid should sit in North America, not at (0,0) or a mean-of-means artefact
local usaY, usaX = countries:match( '"c":"USA".-"x":([%-%d%.]+).-"y":([%-%d%.]+)' )
if not usaY then usaY, usaX = countries:match( '"c":"USA".-"y":([%-%d%.]+).-"x":([%-%d%.]+)' ) end
check( 'USA centroid in North America',
	tonumber( usaY ) and tonumber( usaY ) < -60 and tonumber( usaY ) > -130,
	'lon=' .. tostring( usaY ) )

-- link-target merging: Cedar Point must appear once, with all its attractions
local cedar = parks:match( '{[^{}]-"p":"Cedar Point"[^{}]-}' )
check( 'Cedar Point present as one row', cedar ~= nil, 'not found' )
if cedar then print( '       ' .. cedar ) end

-- antimeridian: a box spanning the date line must return rows
local wrap = payload( MapData.bbox( { args = { s = '-50', n = '70', w = '160', e = '-160' } } ) )
local nWrap = select( 2, wrap:gsub( '"p":', '' ) )
check( 'antimeridian bbox returns rows', nWrap > 0, 'got ' .. nWrap )
print( string.format( '       %d attractions across the date line', nWrap ) )

-- park merge: 1628 distinct link targets, two of which (Central Park, Standalone)
-- name a different park in a second country and so stay apart on the country
-- half of the merge key. No query in this snapshot reaches PAGE_SIZE, so the
-- paging loop is exercised by the stub honouring limit/offset, not by row count.
check( 'park tier merges to 1630 rows', nParks > 0 and nParks == 1630, 'got ' .. nParks )

print( fails == 0 and '\nALL PASS' or ( '\n' .. fails .. ' FAILURES' ) )
