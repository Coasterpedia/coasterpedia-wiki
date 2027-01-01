-- Horizontal parity. The eager path (renderHorizontalConcat: string columns
-- combined with `..`) is run against orig_typed; the refactored path
-- (renderHorizontalList: handle columns combined with `{ }`) is run against
-- new_typed. Identical output proves the explicitContent handle-list branch +
-- renderColumn container reproduce Product's compose-by-hand behaviour, and
-- confirms the `..` -> `{ }` edit is the whole consumer change.

require( 'tenv' )

local drive = dofile( 'drive.lua' )

local function run( file, fn )
	_G.__CARGO_ROWS = {}
	_G.__PP_LOG = {}
	_G.__HARNESS_NS = 0
	local Typed = dofile( file )
	local html = fn( Typed )
	-- serialise cargo rows
	local rows = {}
	for _, r in ipairs( _G.__CARGO_ROWS ) do
		local keys = {}
		for k in pairs( r.data ) do keys[ #keys + 1 ] = k end
		table.sort( keys )
		local parts = {}
		for _, k in ipairs( keys ) do parts[ #parts + 1 ] = k .. '=' .. tostring( r.data[ k ] ) end
		rows[ #rows + 1 ] = r.table .. ' { ' .. table.concat( parts, ', ' ) .. ' }'
	end
	return html, table.concat( rows, '\n' )
end

local origHtml, origCargo = run( 'orig_typed.lua', drive.renderHorizontalConcat )
local newHtml,  newCargo  = run( 'new_typed.lua',  drive.renderHorizontalList )

local ok = true
if origHtml == newHtml then
	print( string.format( 'PASS  horizontal html   (%d bytes)', #origHtml ) )
else
	ok = false
	print( 'FAIL  horizontal html' )
	-- show first divergence
	local i = 1
	while i <= #origHtml and i <= #newHtml and origHtml:sub(i,i) == newHtml:sub(i,i) do i = i + 1 end
	print( '  diverge at byte ' .. i )
	print( '  orig: ...' .. origHtml:sub( math.max(1,i-40), i+60 ) )
	print( '  new : ...' .. newHtml:sub(  math.max(1,i-40), i+60 ) )
end
if origCargo == newCargo then
	print( string.format( 'PASS  horizontal cargo  (%d bytes)', #origCargo ) )
else
	ok = false
	print( 'FAIL  horizontal cargo' )
	print( '  orig: ' .. origCargo )
	print( '  new : ' .. newCargo )
end
print( ok and '\n*** HORIZONTAL PARITY PASS ***' or '\n!!! HORIZONTAL PARITY FAILURE !!!' )
os.exit( ok and 0 or 1 )
