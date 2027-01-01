-- Minimal Scribunto stand-ins, enough for a data-only module.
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

-- The current page's namespace, which Registry.titleFor reads. Set
-- _G.CURRENT_NS = 'Draft' to render as a draft.
mw = { title = { getCurrentTitle = function() return { nsText = _G.CURRENT_NS or '' } end } }
