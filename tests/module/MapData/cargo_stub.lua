-- In-memory stand-in for mw.ext.cargo over the real 7,624-row snapshot.
-- Supports exactly the field/groupBy/where shapes Module:MapData issues.
local rows = dofile( 'snapshot.lua' )

local KIND_FOR = { Roller_Coasters = 'coaster', Rides = 'ride', Water_Slides = 'slide' }

local function parseFields( spec )
	local out = {}
	for part in spec:gmatch( '[^,]+' ) do
		-- AVG(Coord__lat)=y  /  COUNT(*)=n  /  Park=k
		local expr, alias = part:match( '^(.-)=([%w_]+)$' )
		if expr then table.insert( out, { expr = expr, alias = alias } ) end
	end
	return out
end

-- Column expressions, evaluated per row. A CASE is a row-level expression in
-- Cargo too, so the mapped-count test lives here and SUM() below folds it.
-- nil is SQL NULL; Cargo hands NULL back as an empty string.
local VALUE = {
	Country     = function( r ) return r.c end,
	Park        = function( r ) return r.k end,
	_pageName   = function( r ) return r.n end,
	Coord__lat  = function( r ) return r.y end,
	Coord__lon  = function( r ) return r.x end,
	['CASE WHEN Coord__lat IS NOT NULL THEN 1 ELSE 0 END'] =
		function( r ) return r.y ~= nil and 1 or 0 end,
}

local function text( v )
	if v == nil then return '' end
	return tostring( v )
end

local function bboxFilter( where )
	if not where then return function() return true end end
	local latS, latN = where:match( 'Coord__lat BETWEEN ([%-%d%.]+) AND ([%-%d%.]+)' )
	local lonW, lonE = where:match( 'Coord__lon BETWEEN ([%-%d%.]+) AND ([%-%d%.]+)' )
	local wrapW, wrapE = where:match( '%(Coord__lon >= ([%-%d%.]+) OR Coord__lon <= ([%-%d%.]+)%)' )
	return function( r )
		if latS and not ( r.y >= tonumber( latS ) and r.y <= tonumber( latN ) ) then return false end
		if lonW and not ( r.x >= tonumber( lonW ) and r.x <= tonumber( lonE ) ) then return false end
		if wrapW and not ( r.x >= tonumber( wrapW ) or r.x <= tonumber( wrapE ) ) then return false end
		return true
	end
end

local cargo = {}

function cargo.query( tables, fields, args )
	local kind = KIND_FOR[ tables ]
	local specs = parseFields( fields )
	local keep = bboxFilter( args.where )

	local matched = {}
	for _, r in ipairs( rows ) do
		if r.t == kind and keep( r ) then table.insert( matched, r ) end
	end

	local result = {}
	if args.groupBy then
		local groupCols = {}
		for col in args.groupBy:gmatch( '[^,]+' ) do table.insert( groupCols, ( col:gsub( '%s', '' ) ) ) end
		local buckets, order = {}, {}
		for _, r in ipairs( matched ) do
			local parts = {}
			for _, col in ipairs( groupCols ) do table.insert( parts, tostring( VALUE[ col ]( r ) ) ) end
			local key = table.concat( parts, '\1' )
			local b = buckets[ key ]
			if not b then
				b = { rows = {}, first = r, key = key }
				buckets[ key ] = b
				table.insert( order, key )
			end
			table.insert( b.rows, r )
		end
		table.sort( order )
		for _, key in ipairs( order ) do
			local b = buckets[ key ]
			local out = {}
			for _, s in ipairs( specs ) do
				local fn, col = s.expr:match( '^(%u+)%((.-)%)$' )
				if s.expr == 'COUNT(*)' then
					out[ s.alias ] = tostring( #b.rows )
				elseif fn == 'SUM' or fn == 'AVG' then
					-- Both skip NULLs, and both are NULL over a group holding
					-- nothing else -- which is what makes AVG(Coord__lat) the
					-- centroid of the mapped rows alone.
					local sum, seen = 0, 0
					for _, r in ipairs( b.rows ) do
						local v = VALUE[ col ]( r )
						if v ~= nil then sum, seen = sum + v, seen + 1 end
					end
					if seen == 0 then
						out[ s.alias ] = ''
					else
						out[ s.alias ] = tostring( fn == 'SUM' and sum or sum / seen )
					end
				else
					out[ s.alias ] = text( VALUE[ s.expr ]( b.first ) )
				end
			end
			table.insert( result, out )
		end
	else
		for _, r in ipairs( matched ) do
			local out = {}
			for _, s in ipairs( specs ) do out[ s.alias ] = text( VALUE[ s.expr ]( r ) ) end
			table.insert( result, out )
		end
		table.sort( result, function( a, b ) return ( a.p or '' ) < ( b.p or '' ) end )
	end

	-- Honour limit/offset the way Cargo does, so paging is genuinely exercised.
	local page, offset, limit = {}, args.offset or 0, args.limit or #result
	for i = offset + 1, math.min( offset + limit, #result ) do
		table.insert( page, result[ i ] )
	end
	return page
end

return cargo
