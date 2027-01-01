-- Module:Mbox, offline. From this folder: lua run.lua
-- "lua run.lua html" prints the notices as the wikitext the module hands the wiki.
package.path = './?.lua;' .. package.path
table.unpack, table.pack, table.move = nil, nil, nil
unpack = function( t, i, j ) i = i or 1; j = j or #t; if i > j then return end; return t[ i ], unpack( t, i + 1, j ) end

dofile( '../MapData-harness/env.lua' )

-- Real modules from the mirror, whatever env.lua loaded.
local function use( name, file ) package.loaded[ name ] = nil; package.preload[ name ] = function() return dofile( '../' .. file ) end end
package.preload[ 'strict' ] = package.preload[ 'strict' ] or function() return {} end
use( 'Module:Details', 'Details.lua' )
use( 'Module:Icon', 'Icon.lua' )
use( 'Module:Arguments', 'Arguments.lua' )
use( 'Module:Yesno', 'Yesno.lua' )
use( 'Module:Error', 'Error.lua' )
package.loaded[ 'libraryUtil' ] = {
	checkType = function( name, i, v, want, nilOk )
		if not ( nilOk and v == nil ) and type( v ) ~= want then error( name .. ': argument ' .. i .. ' should be ' .. want, 3 ) end
	end,
	checkTypeForNamedArg = function( name, key, v, want )
		if type( v ) ~= want then error( name .. ': ' .. key .. ' should be ' .. want, 3 ) end
	end
}
mw.ustring = mw.ustring or {}
mw.ustring.lower = string.lower
-- Builder methods the shared env lacks.
local Html = getmetatable( mw.html.create( 'div' ) )
Html.newline = function( self ) return self:wikitext( '\n' ) end
Html.cssText = function( self, css ) return self:attr( 'style', css ) end

local function tagOf( t )
	local a = {}
	for _, k in ipairs{ 'src', 'class', 'open' } do
		if t.args and t.args[ k ] then a[ #a + 1 ] = ' ' .. k .. '="' .. t.args[ k ] .. '"' end
	end
	return '<' .. t.name .. table.concat( a ) .. '>' .. ( t.content or '' ) .. '</' .. t.name .. '>'
end
local frame = {
	extensionTag = function( _, t ) return tagOf( t ) end,
	callParserFunction = function( _, _, args ) return 'https://images.coasterpedia.net/' .. args[ 1 ] end
}
mw.getCurrentFrame = function() return frame end

local M = dofile( '../Mbox.lua' )
local function invoke( args, parent )
	return M.main( { args = args, getParent = function() return { args = parent or {} } end } )
end

-- The arguments a notice template passes, read from the template itself.
local function template( name )
	local f = assert( io.open( '../../Templates/' .. name .. '.wikitext' ) ); local s = f:read( '*a' ); f:close()
	local body = assert( s:match( '{{#invoke:Mbox|main\n(.-)\n}}' ), name .. ' does not invoke Mbox' )
	local args = {}
	for line in ( body .. '\n' ):gmatch( '(.-)\n' ) do
		local k, v = line:match( '^|(%w+)=(.*)$' )
		assert( k, name .. ': stray line ' .. line )
		args[ k ] = v
	end
	return args, s
end
local NOTICES = { 'Delete', 'Stub', 'Disambig', 'Placeholder title', 'No documentation', 'Wikipedia template' }

if arg and arg[ 1 ] == 'html' then
	for _, n in ipairs( NOTICES ) do print( '<!-- ' .. n .. ' -->\n' .. invoke( ( template( n ) ) ) ) end
	return
end

local pass, fail = 0, 0
local function t( name, fn )
	local ok, err = pcall( fn )
	if ok then pass = pass + 1 else fail = fail + 1; print( 'FAIL ' .. name .. '\n  ' .. tostring( err ) ) end
end
local function has( s, needle ) assert( s:find( needle, 1, true ), 'missing ' .. needle .. '\n  in ' .. s ) end
local function hasNot( s, needle ) assert( not s:find( needle, 1, true ), 'unexpected ' .. needle ) end

t( 'a title alone is a plain box with nothing to open', function()
	local s = invoke( { title = 'Hello' } )
	has( s, 'role="note"' ); hasNot( s, '<details' ); hasNot( s, 't-mbox__indicator' )
end )
t( 'a body makes it a closed <details>', function()
	local s = invoke( { title = 'Hello', text = 'More' } )
	has( s, 'open="no"' ); has( s, '<summary class="t-mbox__header">' ); has( s, 't-mbox__indicator' )
	has( s, '<div class="t-mbox__text">\nMore\n</div>' )
end )
t( 'open=yes opens it', function() has( invoke( { title = 'A', text = 'B', open = 'yes' } ), 'open="yes"' ) end )
t( 'a blank body is no body', function() hasNot( invoke( { title = 'A', text = '  ' } ), '<details' ) end )
t( 'an unknown type is a notice', function() has( invoke( { title = 'A', type = 'high' } ), 't-mbox--notice' ) end )
t( 'no title says so', function() has( invoke( {} ), 'class="error"' ) end )
t( 'the calling template\'s own parameters never reach the box', function()
	local s = invoke( { title = 'A', text = 'B' }, { type = 'error', open = 'yes', class = 'x' } )
	has( s, 't-mbox--notice' ); has( s, 'open="no"' )
end )
t( 'kept out of previews and search', function()
	has( invoke( { title = 'A', text = 'B' } ), 'navigation-not-searchable noexcerpt' )
end )
t( 'the icon loads its stylesheet, and only then', function()
	has( invoke( { title = 'A', icon = 'X.svg' } ), 'Module:Icon/styles.css' )
	hasNot( invoke( { title = 'A' } ), 'Module:Icon/styles.css' )
end )
for _, n in ipairs( NOTICES ) do
	t( n .. ' draws, and nothing of the old box is left', function()
		local args, src = template( n )
		assert( args.title and args.text and args.icon )
		hasNot( args.title, '[[' ); hasNot( src, 'mbox-' ); hasNot( src, 'Template:Mbox' )
		has( invoke( args ), '<details' )
	end )
end
for _, n in ipairs{ 'Delete', 'Stub', 'No documentation' } do
	t( n .. ' starts open', function() has( invoke( ( template( n ) ) ), 'open="yes"' ) end )
end
print( pass .. ' passed, ' .. fail .. ' failed' )
os.exit( fail == 0 )
