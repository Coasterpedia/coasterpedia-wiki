-- Minimal Scribunto stand-ins for Module:FuzzyDate.
local libraryUtil = {}
function libraryUtil.checkType( name, argIdx, arg, expectType, nilOk )
	if arg == nil and nilOk then return end
	if type( arg ) ~= expectType then
		error( string.format( "bad argument #%d to '%s' (%s expected, got %s)",
			argIdx, name, expectType, type( arg ) ), 3 )
	end
end
package.preload['libraryUtil'] = function() return libraryUtil end
package.preload['strict'] = function() return {} end
mw = { text = { trim = function( s ) return ( s:gsub( '^%s+', '' ):gsub( '%s+$', '' ) ) end } }
