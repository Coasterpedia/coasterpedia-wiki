-- Module:Documentation and Module:DependencyList, offline, against the real
-- sources in the mirror. From this folder: lua run.lua
-- "lua run.lua html <page>" prints what one page's {{Documentation}} gives.
table.unpack, table.pack, table.move = nil, nil, nil
unpack = function( t, i, j ) i = i or 1; j = j or #t; if i > j then return end; return t[ i ], unpack( t, i + 1, j ) end

dofile( '../MapData-harness/env.lua' )

local function use( name, file ) package.loaded[ name ] = nil; package.preload[ name ] = function() return dofile( '../' .. file ) end end
package.preload[ 'strict' ] = package.preload[ 'strict' ] or function() return {} end
for name, file in pairs{
	[ 'Module:Details' ] = 'Details.lua', [ 'Module:Icon' ] = 'Icon.lua', [ 'Module:Button' ] = 'Button.lua',
	[ 'Module:Mbox' ] = 'Mbox.lua', [ 'Module:Array' ] = 'Array.lua', [ 'Module:Yesno' ] = 'Yesno.lua',
	[ 'Module:DependencyList' ] = 'DependencyList.lua', [ 'Module:Arguments' ] = 'Arguments.lua',
	[ 'Module:DependencyList/Parse' ] = 'DependencyList/Parse.lua', [ 'Module:Module toc' ] = 'Module toc.lua'
} do use( name, file ) end

local nop = function() end
package.loaded[ 'libraryUtil' ] = { checkType = nop, checkTypeMulti = nop, checkTypeForNamedArg = nop }
package.loaded[ 'Module:Paramtest' ] = {
	is_empty = function( a ) return not string.find( a or '', '%S' ) end,
	default_to = function( a, d ) if string.find( a or '', '%S' ) then return a end return d end
}
package.loaded[ 'Module:User error' ] = function( m ) return '<strong class="error">' .. m .. '</strong>' end

local Html = getmetatable( mw.html.create( 'div' ) )
Html.newline = function( self ) return self:wikitext( '\n' ) end
Html.cssText = function( self, css ) return self:attr( 'style', css ) end
mw.text = mw.text or {}
mw.text.trim = function( s ) return ( s:gsub( '^%s+', '' ):gsub( '%s+$', '' ) ) end
mw.text.nowiki = function( s ) return ( s:gsub( '[{}%[%]|<>]', function( c ) return '&#' .. c:byte() .. ';' end ) ) end
mw.text.split = function( s, sep )
	local out, i = {}, 1
	while true do
		local a, b = s:find( sep, i, true )
		if not a then out[ #out + 1 ] = s:sub( i ); return out end
		out[ #out + 1 ] = s:sub( i, a - 1 ); i = b + 1
	end
end
mw.getContentLanguage = function() return { ucfirst = function( _, s ) return ( s:gsub( '^%l', string.upper ) ) end } end
mw.uri = { decode = function( s ) return ( s:gsub( '%%(%x%x)', function( h ) return string.char( tonumber( h, 16 ) ) end ) ) end, encode = function( s ) return ( s:gsub( ' ', '_' ) ) end, fullUrl = function( p ) return 'https://coasterpedia.net/' .. p end }

-- The wiki: a few pages, and what links to what.
local PAGES, TEMPLATE_LINKS, MODULE_LINKS, current = {}, {}, {}, nil
local function titleOf( full )
	local ns, text = full:match( '^(%a+):(.+)$' )
	return {
		fullText = full, text = text, nsText = ns, namespace = ( { Module = 828, Template = 10 } )[ ns ] or 0,
		baseText = text:match( '^(.*)/[^/]*$' ) or text, subpageText = text:match( '([^/]*)$' ),
		exists = PAGES[ full ] ~= nil, getContent = function() return PAGES[ full ] end
	}
end
mw.title = { new = titleOf, getCurrentTitle = function() return titleOf( current ) end }
package.loaded[ 'Module:DPLlua' ] = { ask = function( a, b )
	if not b then return {} end
	return TEMPLATE_LINKS[ a.linksto ] or {}, MODULE_LINKS[ b.linksto ] or {}
end }

local function read( path ) local f = assert( io.open( path ) ); local s = f:read( '*a' ); f:close(); return s end
PAGES[ 'Module:Mbox' ] = read( '../Mbox.lua' )
PAGES[ 'Module:Mbox/styles.css' ] = '.x { background: url( https://images.coasterpedia.net/6/60/WikimediaUI-Notice.svg ); }'
PAGES[ 'Module:DependencyList' ] = read( '../DependencyList.lua' )
PAGES[ 'Template:Delete' ] = read( '../../Templates/Delete.wikitext' )
PAGES[ 'Template:No documentation' ] = read( '../../Templates/No documentation.wikitext' )
PAGES[ 'Module:Documentation' ] = read( '../Documentation.lua' )
PAGES[ 'Module:CollapsibleCard' ] = read( '../CollapsibleCard.lua' )
PAGES[ 'Module:Details' ] = read( '../Details.lua' )
PAGES[ 'Module:Foo' ] = 'return {}'
PAGES[ 'Module:Foo/testcases' ] = 'return {}'
PAGES[ 'Template:Stub' ] = read( '../../Templates/Stub.wikitext' )
PAGES[ 'Template:Two' ] = '{{#invoke:Mbox|main|x}}{{#invoke:Mbox|{{{1|main}}}|x}}'
PAGES[ 'Template:Plain' ] = 'Hello'
TEMPLATE_LINKS[ 'Module:Mbox' ] = { 'Template:Plain', 'Template:Stub', 'Template:Two' }
TEMPLATE_LINKS[ 'Module:Details' ] = { 'Template:Plain' }
TEMPLATE_LINKS[ 'Module:String' ] = { 'Template:No documentation' }
PAGES[ 'Module:String' ] = 'return {}'
MODULE_LINKS[ 'Module:Details' ] = { 'Module:CollapsibleCard', 'Module:Mbox', 'Module:Foo' }

local function tagOf( t )
	local a = {}
	for _, k in ipairs{ 'src', 'class', 'open' } do
		if t.args and t.args[ k ] then a[ #a + 1 ] = ' ' .. k .. '="' .. t.args[ k ] .. '"' end
	end
	return '<' .. t.name .. table.concat( a ) .. '>' .. ( t.content or '' ) .. '</' .. t.name .. '>'
end
local parentArgs = {}
local frame = {
	extensionTag = function( _, t ) return tagOf( t ) end,
	callParserFunction = function( _, _, args ) return 'https://images.coasterpedia.net/' .. args[ 1 ] end,
	preprocess = function( _, s ) return s end,
	getParent = function() return { args = parentArgs } end
}
mw.getCurrentFrame = function() return frame end

local M = dofile( '../Documentation.lua' )
local function doc( page, args ) current, parentArgs = page, args or {}; return M.doc( frame ) end

if arg and arg[ 1 ] == 'html' then print( doc( arg[ 2 ], arg[ 3 ] and { [ arg[ 3 ] ] = 'true' } or {} ) ) return end

local pass, fail = 0, 0
local function t( name, fn )
	local ok, err = pcall( fn )
	if ok then pass = pass + 1 else fail = fail + 1; print( 'FAIL ' .. name .. '\n  ' .. tostring( err ) ) end
end
local function has( s, needle ) assert( s:find( needle, 1, true ), 'missing ' .. needle .. '\n  in ' .. s ) end
local function hasNot( s, needle ) assert( not s:find( needle, 1, true ), 'unexpected ' .. needle .. '\n  in ' .. s ) end
local function count( s, needle ) local n, i = 0, 1; while true do local a, b = s:find( needle, i, true ); if not a then return n end; n = n + 1; i = b + 1 end end

t( 'a module page: header, actions and exactly one box', function()
	local s = doc( 'Module:Mbox' )
	has( s, 'Module documentation' ); has( s, '[[Module:Mbox/doc]]' )
	has( s, '[[Special:EditPage/Module:Mbox/doc|' ); has( s, '[[Special:PageHistory/Module:Mbox/doc|' ); has( s, '[[Special:Purge/Module:Mbox|' )
	assert( count( s, '<details' ) == 1, count( s, '<details' ) )
	has( s, 'Technical details' ); hasNot( s, 'hatnote' )
end )
t( 'every div that opens closes', function()
	for _, page in ipairs{ 'Module:Mbox', 'Module:Mbox/doc', 'Template:Stub', 'Module:Foo' } do
		local s = doc( page )
		assert( count( s, '<div' ) == count( s, '</div>' ), page )
	end
end )
t( 'every page named is a real link, which is what "used by" is built from', function()
	local s = doc( 'Module:Mbox' )
	for _, link in ipairs{ 'Module:Details|Details', 'Module:Icon|Icon', 'Module:Yesno|Yesno', 'Module:Error|Error', 'Template:Stub|Stub',
		'Module:Mbox/styles.css|/styles.css', 'Module:Icon/styles.css|Icon/styles.css' } do
		has( s, '[[' .. link .. ']]' )
	end
	hasNot( s, 'Template:Plain' )
end )
t( 'Lua\'s own libraries are not pages', function()
	local s = doc( 'Module:Mbox' ); hasNot( s, 'LibraryUtil' ); hasNot( s, 'mediawiki.org' ); hasNot( s, 'mw:Special' )
end )
t( 'a template that invokes two functions is listed once', function()
	local s = doc( 'Module:Mbox' )
	assert( count( s, '[[Template:Two|Two]]' ) == 1 )
	has( s, '[[Template:Two|Two]] <code>main</code>, <code>' ); hasNot( s, '{{{' )
end )
t( 'one function shared by every caller is named once, below', function()
	local s = doc( 'Template:Stub' ); has( s, 'Via <code>main</code>' ); has( s, '[[Module:Mbox|Mbox]]</li>' )
end )
t( 'an #invoke inside another is found from both ends', function()
	has( doc( 'Template:No documentation' ), '[[Module:String|String]] <code>replace</code>' )
	has( doc( 'Module:String' ), '[[Template:No documentation|No documentation]]' )
end )
t( 'the header counts what the rows show', function()
	local s = doc( 'Module:Mbox' )
	-- Arguments, Details, Error, Icon, Yesno; two stylesheets; one file, in its own stylesheet.
	has( s, 'Used by&nbsp;2 · uses&nbsp;8' )
	has( s, 'Requires <span class="t-chip">5</span>' ); has( s, 'Styles <span class="t-chip">2</span>' ); has( s, 'Files <span class="t-chip">1</span>' )
end )
t( 'files: a module\'s strings, a template\'s arguments, a stylesheet\'s URLs', function()
	has( doc( 'Module:Documentation' ), '[[:File:CdxIconEdit.svg|CdxIconEdit.svg]]' )
	has( doc( 'Template:Delete' ), '[[:File:WikimediaUI-Trash.svg|WikimediaUI-Trash.svg]]' )
	has( doc( 'Module:Mbox' ), '[[:File:WikimediaUI-Notice.svg|WikimediaUI-Notice.svg]]' )
end )
t( 'functions link to the line they start on', function()
	local s = doc( 'Module:Mbox' )
	local line = 0
	for text in PAGES[ 'Module:Mbox' ]:gmatch( '([^\n]*)\n' ) do line = line + 1; if text:find( '^function p%.render' ) then break end end
	has( s, '[[Module:Mbox#L-' .. line .. '|p.render]]' ); hasNot( doc( 'Template:Stub' ), 'Functions' )
end )
t( 'required by: only the modules that really require it', function()
	local s = doc( 'Module:Details' )
	has( s, '[[Module:CollapsibleCard|CollapsibleCard]]' ); has( s, '[[Module:Mbox|Mbox]]' ); hasNot( s, 'Module:Foo' )
	has( s, 'Used by&nbsp;2' ); has( s, '[[Category:Modules required by modules]]' )
end )
t( 'an unused module says so, in the same one box', function()
	local s = doc( 'Module:Foo' )
	has( s, 't-mbox--warning' ); has( s, 'Unused' ); has( s, '[[Category:Unused modules]]' )
	assert( count( s, '<details' ) == 1 ); hasNot( s, '{{[[' )
end )
t( 'isUsed silences it', function()
	local s = doc( 'Module:Foo', { isUsed = 'true' } )
	hasNot( s, 'Unused' ); hasNot( s, '<details' )
end )
t( 'category=false files nothing under the dependency categories', function()
	hasNot( doc( 'Module:Mbox', { category = 'false' } ), '[[Category:Modules requiring modules]]' )
end )
t( 'categories survive the rewrite', function()
	local s = doc( 'Module:Mbox' )
	has( s, '[[Category:Strict mode modules]]' ); has( s, '[[Category:Template invoked modules]]' ); has( s, '[[Category:Modules requiring modules]]' )
	has( doc( 'Template:Stub' ), '[[Category:Lua-based templates]]' )
	has( doc( 'Module:Mbox/doc' ), '[[Category:Module documentation|Mbox]]' )
end )
t( 'Star Citizen imports are filed as Star Citizen imports', function()
	local s = doc( 'Module:Mbox', { fromStarCitizen = 'true' } )
	has( s, '[[Category:Modules imported from the Star Citizen Wiki]]' ); hasNot( s, 'from Wikipedia' )
	has( s, '[https://starcitizen.tools/Module:Mbox Module:Mbox]' ); has( s, 'From the Star Citizen Wiki · used by' )
end )
t( 'Wikipedia imports stay where they were', function()
	has( doc( 'Template:Stub', { fromWikipedia = 'true' } ), '[[Category:Templates imported from Wikipedia]]' )
end )
t( 'a plain template has a header and no box', function()
	local s = doc( 'Template:Plain' ); has( s, 'Template documentation' ); hasNot( s, '<details' )
end )
t( 'the /doc page links back, with no box and no actions', function()
	local s = doc( 'Module:Mbox/doc' )
	has( s, 'Shown on [[Module:Mbox]]' ); hasNot( s, '<details' ); hasNot( s, 'Special:' )
end )
t( 'DependencyList=No leaves the box to {{No documentation}}', function()
	hasNot( doc( 'Module:Mbox', { DependencyList = 'No' } ), 'Technical details' )
end )
t( 'test cases still run', function() has( doc( 'Module:Foo' ), '{{#invoke:Foo/testcases|run}}' ) end )
t( 'a broken dependency list leaves the page standing', function()
	local real = package.loaded[ 'Module:DependencyList' ]
	package.loaded[ 'Module:DependencyList' ] = { _main = function() error( 'DPL is down' ) end }
	local ok, s = pcall( doc, 'Module:Mbox' )
	package.loaded[ 'Module:DependencyList' ] = real
	assert( ok, s ); has( s, 'DPL is down' ); has( s, 'Module documentation' )
end )
print( pass .. ' passed, ' .. fail .. ' failed' )
os.exit( fail == 0 )
