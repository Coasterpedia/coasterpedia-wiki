--- What the test runner needs to know about this wiki. The runner is
--- https://github.com/StarCitizenTools/mediawiki-scribuntounit; tools/test_lua.py
--- fetches it, and the real Scribunto library for the release named here.
return {
	moduleRoot = 'pages/module',

	-- The release the wiki runs. Change it when the wiki is upgraded.
	scribunto = { ref = 'REL1_47' },

	setup = function( api )
		local mw = api.mw

		-- Cargo. A query a test didn't expect finds nothing, as on an empty table.
		-- Tests replace query() with their own rows.
		mw.ext = mw.ext or {}
		mw.ext.cargo = { query = function() return {} end, store = function() end }
		api.preload( 'mw.ext.cargo', function() return mw.ext.cargo end )

		-- Titles. The runner gives every title the same name.
		local NAMESPACES = { Category = 14, Coasterpedia = 4, File = 6, Module = 828, Template = 10, User = 2 }
		local blank = mw.title.getCurrentTitle()
		function mw.title.new( text )
			text = mw.text.trim( ( tostring( text ):gsub( '_', ' ' ) ) )
			if text == '' or text:find( '[%[%]{}|<>]' ) then return nil end
			local space, rest = text:match( '^(%a+):%s*(.+)$' )
			if not NAMESPACES[ space ] then space, rest = '', text end
			rest = rest:gsub( '^%l', string.upper )
			local full = ( space ~= '' and space .. ':' or '' ) .. rest
			return setmetatable( { text = rest, nsText = space, namespace = NAMESPACES[ space ] or 0,
				prefixedText = full, fullText = full }, { __index = blank } )
		end

		-- MediaWiki does these two in PHP.
		local json = dofile( '.scribuntounit/runner/vendor/dkjson.lua' )
		mw.text.jsonEncode = function( value ) return json.encode( value ) end
		mw.text.jsonDecode = function( text ) return ( json.decode( text ) ) end

		-- The runner's own child frame forgets the arguments it was given, and no
		-- frame knows its title.
		local frame = mw.getCurrentFrame()
		function frame:getTitle() return 'Module:Test' end
		function frame:newChild( options )
			local child = setmetatable( { args = options.args or {} }, { __index = frame } )
			child.getParent = function() return frame end
			return child
		end

		-- Dates: the letters our modules use, in English.
		local MONTHS = { 'January', 'February', 'March', 'April', 'May', 'June', 'July',
			'August', 'September', 'October', 'November', 'December' }
		local language = mw.getContentLanguage()
		function language:formatDate( format, date )
			local year, month, day = tostring( date ):match( '^(%d+)%-(%d+)%-(%d+)' )
			assert( year, 'formatDate: the test stand-in only reads YYYY-MM-DD, not ' .. tostring( date ) )
			local letters = { Y = year, n = tostring( tonumber( month ) ), m = month, F = MONTHS[ tonumber( month ) ],
				M = MONTHS[ tonumber( month ) ]:sub( 1, 3 ), j = tostring( tonumber( day ) ), d = day }
			return ( format:gsub( '%a', function( letter )
				return letters[ letter ] or error( 'formatDate: the test stand-in has no "' .. letter .. '"' )
			end ) )
		end
	end
}
