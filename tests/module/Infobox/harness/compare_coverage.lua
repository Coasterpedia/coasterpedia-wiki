-- Coverage battery: full byte-identical parity for the converted leaves not
-- reached standalone by the other fixtures (renderInteger, renderFloat,
-- renderProduct, renderDimensions, renderParkSection, renderCategories
-- values-mode). Header leads (only registrar), so all four surfaces must be
-- byte-identical -- same gate as compare_all.
require( 'tenv' )

local function freshRequire( file )
	_G.__CARGO_ROWS = {}; _G.__PP_LOG = {}
	return dofile( file )
end
local function sortedRows( rows )
	local out = {}
	for _, r in ipairs( rows ) do
		local keys = {}
		for k in pairs( r.data ) do keys[ #keys + 1 ] = k end
		table.sort( keys )
		local parts = {}
		for _, k in ipairs( keys ) do parts[ #parts + 1 ] = k .. '=' .. tostring( r.data[ k ] ) end
		out[ #out + 1 ] = r.table .. ' { ' .. table.concat( parts, ', ' ) .. ' }'
	end
	return table.concat( out, '\n' )
end
local function scenario( file )
	local drive = dofile( 'drive.lua' )
	_G.__HARNESS_NS = 0
	local Typed = freshRequire( file )
	local html = drive.renderCoverage( Typed )
	local cargo = sortedRows( _G.__CARGO_ROWS )
	_G.__HARNESS_NS = 10
	Typed = freshRequire( file )
	drive.renderCoverage( Typed )
	local declare = table.concat( _G.__PP_LOG, '\n' )
	_G.__HARNESS_NS = 0
	Typed = freshRequire( file )
	local td = drive.templatedataCoverage( Typed )
	return { html = html, cargo = cargo, declare = declare, td = td }
end
local a = scenario( 'orig_typed.lua' )
local b = scenario( 'new_typed.lua' )
local function cmp( name, x, y )
	if x == y then print( string.format( 'PASS  %-12s (%d bytes)', name, #x ) ); return true end
	print( 'FAIL  ' .. name )
	local i = 1
	while i <= #x and i <= #y and x:sub(i,i) == y:sub(i,i) do i = i + 1 end
	print( '  diverge @' .. i )
	print( '  orig: ' .. x:sub( math.max(1,i-30), i+70 ) )
	print( '  new : ' .. y:sub( math.max(1,i-30), i+70 ) )
	return false
end
local ok = true
ok = cmp( 'render html', a.html,    b.html )    and ok
ok = cmp( 'cargo store', a.cargo,   b.cargo )   and ok
ok = cmp( 'cargo declare', a.declare, b.declare ) and ok
ok = cmp( 'templatedata', a.td,     b.td )      and ok
print( ok and '\n*** COVERAGE PARITY PASS ***' or '\n!!! COVERAGE PARITY FAILURE !!!' )
os.exit( ok and 0 or 1 )
