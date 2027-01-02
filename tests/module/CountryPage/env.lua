-- Minimal Scribunto-ish environment for Module:CountryPage's sparse layout.
-- Real modules load from ../ (Module:Foo -> ../Foo.lua) unless stubbed below.

-- ── mw.html builder ────────────────────────────────────────────────────────
local Html = {}
Html.__index = Html

local function create( tag )
	return setmetatable( { tagName = tag, classes = {}, attrs = {}, order = {}, children = {} }, Html )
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
function Html:cssText( s ) return self:attr( 'style', s ) end
function Html:wikitext( s )
	if s ~= nil then table.insert( self.children, tostring( s ) ) end
	return self
end
function Html:newline() return self:wikitext( '\n' ) end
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

Html.__tostring = function( self )
	local inner = {}
	for _, ch in ipairs( self.children ) do inner[ #inner + 1 ] = tostring( ch ) end
	inner = table.concat( inner )
	if self.tagName == nil then return inner end
	local parts = {}
	if #self.classes > 0 then parts[ #parts + 1 ] = 'class="' .. table.concat( self.classes, ' ' ) .. '"' end
	for _, k in ipairs( self.order ) do parts[ #parts + 1 ] = k .. '="' .. tostring( self.attrs[ k ] ) .. '"' end
	local attrStr = #parts > 0 and ( ' ' .. table.concat( parts, ' ' ) ) or ''
	return '<' .. self.tagName .. attrStr .. '>' .. inner .. '</' .. self.tagName .. '>'
end

-- ── Scenario hooks, set by run.lua ─────────────────────────────────────────
CARGO = function() return {} end
EXISTS = {}
CALLS = {}

local lang = {
	formatNum = function( _, n ) return tostring( n ) end,
	ucfirst = function( _, s ) return ( s:gsub( '^%l', string.upper ) ) end,
	lc = function( _, s ) return s:lower() end,
	lcfirst = function( _, s ) return ( s:gsub( '^%u', string.lower ) ) end,
	-- No date means now, as Scribunto's does.
	formatDate = function( _, fmt, d ) return fmt .. '(' .. ( d or 'now' ) .. ')' end,
}

mw = {
	html = { create = create },
	ustring = { format = string.format },
	text = { split = function( s, sep ) local o = {} for p in ( s .. sep ):gmatch( '(.-)' .. sep ) do o[ #o + 1 ] = p end return o end },
	language = { getContentLanguage = function() return lang end },
	getContentLanguage = function() return lang end,
	logObject = function() end,
	uri = { new = function( t )
		local keys, parts = {}, {}
		for k in pairs( t.query or {} ) do keys[ #keys + 1 ] = k end
		table.sort( keys )
		for _, k in ipairs( keys ) do parts[ #parts + 1 ] = k .. '=' .. tostring( t.query[ k ] ) end
		return '//coasterpedia.net' .. ( t.path or '' ) .. ( #parts > 0 and ( '?' .. table.concat( parts, '&' ) ) or '' )
	end },
	title = {
		getCurrentTitle = function() return { text = 'Harness' } end,
		new = function( t )
			return {
				text = t,
				exists = EXISTS[ t ] == true,
				fullUrl = function( _, q ) return '//coasterpedia.net/w/index.php?title=' .. t:gsub( ' ', '_' ) .. '&action=' .. q.action end,
			}
		end,
	},
	ext = { cargo = { query = function( tbl, fields, args )
		table.insert( CALLS, { tbl, fields, args and args.where } )
		return CARGO( tbl, fields, args or {} )
	end } },
}

-- ── libraryUtil ────────────────────────────────────────────────────────────
local libraryUtil = {}
function libraryUtil.checkType( name, argIdx, arg, expectType, nilOk )
	if arg == nil and nilOk then return end
	if type( arg ) ~= expectType then
		error( string.format( "bad argument #%d to '%s' (%s expected, got %s)", argIdx, name, expectType, type( arg ) ), 3 )
	end
end
package.preload[ 'libraryUtil' ] = function() return libraryUtil end
package.preload[ 'strict' ] = function() return true end

-- ── Stubs: modules the sparse path does not exercise ───────────────────────
local stubs = {
	[ 'Module:Arguments' ] = { getArgs = function( frame ) return frame.args end },
	[ 'Module:Tables' ] = {},
	[ 'Module:Hatnote' ] = { _hatnote = function( s ) return s end },
	[ 'Module:TableUtils' ] = {},
	[ 'Module:Maps' ] = { renderData = function() return '<MAP/>' end },
	[ 'Module:ManufacturerTally' ] = { basedIn = function() return {} end },
	[ 'Module:ParkTally' ] = { forScope = function( scope ) PARK_TALLY_SCOPE = scope; return {} end },
	[ 'Module:Milestones' ] = {
		-- A test sets OPENING_SOON to give the section rows, UNDATED the count beneath.
		forScope = function( scope, opts ) return OPENING_SOON and OPENING_SOON( scope, opts ) or {} end,
		undated = function() return UNDATED or 0 end,
	},
	[ 'Module:PhotoGrid' ] = { new = function() return { add = function() end, render = function() return '' end } end },
	[ 'Module:Segmented' ] = {
		render = function( tabs, opts )
			local o = {}
			for _, t in ipairs( tabs ) do o[ #o + 1 ] = '[TAB ' .. t.label .. ']' .. t.content end
			if #o > 0 and opts and opts.slot then o[ 1 ] = '[SLOTTED]' .. o[ 1 ] end
			return table.concat( o )
		end,
		slot = function() return '<SLOT/>' end,
	},
	[ 'Module:ImageGallery' ] = { leadFilesFor = function() return {} end },
	[ 'Module:ImageGallery/data' ] = { leadFilesFor = function() return {} end },
}
for name, mod in pairs( stubs ) do package.preload[ name ] = function() return mod end end

table.insert( package.searchers, 2, function( name )
	local rest = name:match( '^Module:(.+)$' )
	if not rest then return nil end
	local path = '../' .. rest:gsub( '/', '/' ) .. '.lua'
	local f = io.open( path, 'r' )
	if not f then return '\n\tno file ' .. path end
	f:close()
	return function() return dofile( path ) end
end )

function frame_for( args )
	return {
		args = args,
		extensionTag = function( _, t )
			if t.name == 'indicator' then
				return '<indicator name="' .. t.args.name .. '">' .. t.content .. '</indicator>'
			end
			return '<templatestyles src="' .. t.args.src .. '"/>'
		end,
		callParserFunction = function() end,
	}
end
