-- Full-contract parity: for orig vs new, compare rendered HTML (ns0), the
-- captured Cargo store rows, the cargo_declare string (ns10), and templatedata.

require( 'tenv' )   -- installs mw + dep preloads before any module is loaded

local function freshRequire( file )
	-- reset per-run global capture
	_G.__CARGO_ROWS = {}
	_G.__PP_LOG = {}
	package.loaded[ 'Module:Infobox/typed/sandbox' ] = nil
	return dofile( file )
end

local function sortedRows( rows )
	-- serialise cargo rows deterministically (field order within a row sorted;
	-- row order preserved as stored)
	local out = {}
	for _, r in ipairs( rows ) do
		local keys = {}
		for k in pairs( r.data ) do keys[ #keys + 1 ] = k end
		table.sort( keys )
		local parts = {}
		for _, k in ipairs( keys ) do
			parts[ #parts + 1 ] = k .. '=' .. tostring( r.data[ k ] )
		end
		out[ #out + 1 ] = r.table .. ' { ' .. table.concat( parts, ', ' ) .. ' }'
	end
	return table.concat( out, '\n' )
end

local function scenario( file )
	local drive = dofile( 'drive.lua' )

	-- ns 0: render + store
	_G.__HARNESS_NS = 0
	local Typed = freshRequire( file )
	local html = drive.render( Typed )
	local cargo = sortedRows( _G.__CARGO_ROWS )

	-- ns 10: declare
	_G.__HARNESS_NS = 10
	Typed = freshRequire( file )
	drive.render( Typed )
	local declare = table.concat( _G.__PP_LOG, '\n' )

	-- templatedata (ns 0)
	_G.__HARNESS_NS = 0
	Typed = freshRequire( file )
	local td = drive.templatedata( Typed )

	return { html = html, cargo = cargo, declare = declare, td = td }
end

local a = scenario( 'orig_typed.lua' )
local b = scenario( 'new_typed.lua' )

local function cmp( name, x, y )
	if x == y then
		print( string.format( 'PASS  %-12s (%d bytes)', name, #x ) )
		return true
	end
	print( string.format( 'FAIL  %-12s', name ) )
	print( '  orig: ' .. x:sub( 1, 400 ) )
	print( '  new : ' .. y:sub( 1, 400 ) )
	return false
end


local ok = true
ok = cmp( 'render html', a.html,    b.html )    and ok
ok = cmp( 'cargo store', a.cargo,   b.cargo )   and ok
ok = cmp( 'cargo declare', a.declare, b.declare ) and ok
ok = cmp( 'templatedata', a.td,     b.td )      and ok
print( ok and '\n*** ALL PARITY CHECKS PASS ***' or '\n!!! PARITY FAILURE !!!' )
os.exit( ok and 0 or 1 )
