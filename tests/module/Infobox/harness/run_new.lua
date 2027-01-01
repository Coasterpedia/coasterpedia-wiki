package.preload[ 'Module:Infobox/typed/sandbox' ] = function() return dofile( 'new_typed.lua' ) end
require( 'tenv' )
local Typed = dofile( 'new_typed.lua' )
local drive = dofile( 'drive.lua' )
io.write( drive.render( Typed ) )
