-- Renders Module:SiteYear's page offline into the gadget's preview harness.
--
--   cd Modules/SiteYear-harness && lua5.4 dump.lua
--
-- Writes Gadgets/SiteYear-harness/page.html. The wikitext links in the output
-- are turned into plain <a> tags here (roughly as the parser would), so the
-- preview shows links, not brackets, and feature screenshots load from
-- Uploads/SiteYear-2026.

package.path = '../YearInReview-harness/?.lua;' .. package.path
require( 'env' )
mw.getContentLanguage = mw.language.getContentLanguage
package.preload[ 'Module:Share' ] = function() return dofile( '../Share.lua' ) end
mw.loadData = function( name )
	return dofile( '../' .. name:match( '^Module:(.+)$' ) .. '.lua' )
end
-- A feature screenshot "exists" when scripts/site-year-shots.mjs has written it.
local SHOTS = '../../Uploads/SiteYear-2026/'
local newTitle = mw.title.new
mw.title.new = function( t, ns )
	local o = newTitle( t )
	if ns == 'File' then
		local fh = io.open( SHOTS .. t )
		o.file = { exists = fh ~= nil }
		if fh then fh:close() end
	end
	return o
end
_G.CURRENT_TITLE = 'Coasterpedia:2026'
_G.FRAME.args = { year = '2026' }

local html = dofile( '../SiteYear.lua' ).page( _G.FRAME )

local function url( title )
	return 'https://coasterpedia.net/wiki/' .. title:gsub( ' ', '_' )
end
html = html:gsub( '%[%[Category:[^%]]+%]%]', '' )
html = html:gsub( '%[%[File:([^|%]]+)|[^%]]*%]%]', function( name )
	return '<span typeof="mw:File"><img src="' .. SHOTS .. name:gsub( ' ', '%%20' ) .. '" alt="" loading="lazy"></span>'
end )
html = html:gsub( '%[%[([^|%]]+)|([^%]]+)%]%]', function( t, text )
	return '<a href="' .. url( t ) .. '">' .. text .. '</a>'
end )
html = html:gsub( '%[(%S+) ([^%]]+)%]', function( u, text )
	if u:sub( 1, 2 ) == '//' then
		u = 'https:' .. u
	end
	return '<a class="external" href="' .. u .. '">' .. text .. '</a>'
end )

local out = assert( io.open( '../../Gadgets/SiteYear-harness/page.html', 'w' ) )
out:write( '<div class="mw-parser-output">' .. html .. '</div>\n' )
out:close()
print( 'wrote Gadgets/SiteYear-harness/page.html (' .. #html .. ' bytes)' )
