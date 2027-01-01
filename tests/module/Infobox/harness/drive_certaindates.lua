-- Certain dates (decided 2026-10-18): a question about a period takes a row only
-- when its date certainly falls there, never an approximate one, and the oldest
-- rank an uncertain opening at the latest it can be. Module:Scope holds the rule;
-- TimeSeries, Records, RankingsFormat and Provenance use it.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got ~= nil and ('  got: ' .. tostring( got )) or '' ) ) end
end
local function has( s, needle ) return ( s or '' ):find( needle, 1, true ) ~= nil end

package.preload[ 'Module:Provenance' ] = function() return dofile( '../../Provenance.lua' ) end
package.preload[ 'Module:RankingsFormat' ] = function() return dofile( '../../RankingsFormat.lua' ) end
-- The real lifecycle rules: Records' never-built guard reads Status.wasBuilt,
-- which tenv's render stub lacks.
package.preload[ 'Module:Status' ] = function() return dofile( '../../Status.lua' ) end

local QUERIES, ROWS = {}, {}
mw.ext.cargo.query = function( tables, fields, args )
	table.insert( QUERIES, { tables = tables, fields = fields, args = args or {} } )
	local r = ROWS[ tables ]
	if type( r ) == 'function' then return r( fields, args or {} ) end
	return r or {}
end
local function reset( rows ) QUERIES, ROWS = {}, rows or {} end

local Scope = require( 'Module:Scope' )
local STATE = require( 'Module:SchemaState' )._STATE

-- ── Scope's helpers ──────────────────────────────────────────────────────────

check( 'Roller_Coasters.Opened has bounds', Scope.dateBounds( 'Roller_Coasters', 'Opened' ) )
check( 'Opening has none', not Scope.dateBounds( 'Roller_Coasters', 'Opening' ) )
check( 'History has none', not Scope.dateBounds( 'History', 'Start' ) )

local y = Scope.dateYears( 'Rides', 'Closed', 'R.' )
check( 'years: earliest', y.lo == 'YEAR(R.Closed_Earliest)', y.lo )
check( 'years: latest', y.hi == 'YEAR(R.Closed_Latest)', y.hi )
check( 'years: approximate is out', has( y.guard, 'R.Closed_EDTF NOT LIKE "%~%"' )
	and has( y.guard, 'R.Closed_EDTF NOT LIKE "%?%"' ), y.guard )
y = Scope.dateYears( 'Rides', 'Opening' )
check( 'years without bounds: the Date column', y.lo == 'YEAR(Opening)' and y.hi == 'YEAR(Opening)'
	and y.guard == 'Opening IS NOT NULL', y.guard )

local w = Scope.dateInYears( 'Rides', 'Opened', 1990, 1999 )
check( 'in years: the whole range sits inside', has( w, 'YEAR(Opened_Earliest) >= 1990' )
	and has( w, 'YEAR(Opened_Latest) <= 1999' ), w )
w = Scope.dateInYears( 'Rides', 'Opened', nil, 1999 )
check( 'in years: an open start', not has( w, '>=' ) and has( w, 'YEAR(Opened_Latest) <= 1999' ), w )

local index, where = Scope.datePeriod( 'Rides', 'Opened', 10 )
check( 'decade index', index == 'FLOOR(YEAR(Opened_Earliest)/10)', index )
check( 'decade: both ends in one decade', has( where, 'FLOOR(YEAR(Opened_Earliest)/10) = FLOOR(YEAR(Opened_Latest)/10)' ), where )
index, where = Scope.datePeriod( 'Rides', 'Opened', 1 )
check( 'year index', index == 'YEAR(Opened_Earliest)', index )
check( 'year: both ends in one year', has( where, 'YEAR(Opened_Earliest) = YEAR(Opened_Latest)' ), where )
index, where = Scope.datePeriod( 'Rides', 'Opening', 10 )
check( 'decade without bounds', index == 'FLOOR(YEAR(Opening)/10)' and where == 'Opening IS NOT NULL', where )

local o = Scope.dateOrder( 'Roller_Coasters', 'Opened', 'asc' )
check( 'oldest first: the latest it can be', has( o, 'COALESCE(Opened, Opened_Latest)' ), o )
check( 'oldest first: approximate has no key', has( o, 'IF(Opened_EDTF LIKE "%~%" OR Opened_EDTF LIKE "%?%", NULL' ), o )
check( 'newest first: the earliest it can be', has( Scope.dateOrder( 'Roller_Coasters', 'Opened', 'desc' ),
	'COALESCE(Opened, Opened_Earliest)' ) )
check( 'order without bounds: the column', Scope.dateOrder( 'Rides', 'Opening', 'asc' ) == 'Opening' )

-- The year dimension, on a table and on the stints joined to one.
w = Scope.new( { year = 2023 } ):where( 'Rides' )
check( 'year scope: certainly that year', has( w, 'YEAR(Opened_Earliest) >= 2023' )
	and has( w, 'YEAR(Opened_Latest) <= 2023' ) and has( w, 'Opened_EDTF NOT LIKE' ), w )
check( 'year scope: no bare YEAR(Opened)', not has( w, 'YEAR(Opened) =' ), w )
w = Scope.new( { year = 2023 } ):stintFilter( 'P', 'Roller_Coasters', 'R' )
check( 'year scope on a stint: the stint\'s own bounds', has( w, 'YEAR(P.Opened_Earliest) >= 2023' ), w )

-- While a table is not live, it has no bounds to name.
STATE.Rides = 'building'
check( 'building: no bounds yet', not Scope.dateBounds( 'Rides', 'Opened' ) )
check( 'building: year scope falls back', has( Scope.new( { year = 2023 } ):where( 'Rides' ), 'YEAR(Opened) >= 2023' ) )
STATE.Rides = 'live'

-- ── TimeSeries ───────────────────────────────────────────────────────────────

local TimeSeries = require( 'Module:TimeSeries' )
reset( { Rides = { { Period = '1990', N = '38' } } } )
local series = TimeSeries.forScope( Scope.new(), { tables = { 'Rides' }, period = 'decade' } )
local q = QUERIES[ 1 ] or { fields = '', args = {} }
check( 'decades by the earliest year', has( q.fields, 'FLOOR(YEAR(Opened_Earliest)/10)*10=Period' ), q.fields )
check( 'only where the decade is certain', has( q.args.where, 'FLOOR(YEAR(Opened_Earliest)/10) = FLOOR(YEAR(Opened_Latest)/10)' ), q.args.where )
check( 'and not approximate', has( q.args.where, 'Opened_EDTF NOT LIKE "%~%"' ), q.args.where )
check( 'counts come back', series.series[ 1 ].counts[ 1990 ] == 38 )
reset()
TimeSeries.forScope( Scope.new(), { tables = { 'Rides' }, period = 'year', column = 'Opening' } )
q = QUERIES[ 1 ] or { fields = '', args = {} }
check( 'Opening still by its year', has( q.fields, 'YEAR(Opening)=Period' ) and has( q.args.where, 'Opening IS NOT NULL' ), q.fields )

-- ── Records: oldest ──────────────────────────────────────────────────────────

local Records = require( 'Module:Records' )
reset( { Roller_Coasters = {
	{ Page = 'Exact', Name = 'Exact', Raw = '1912-12-13', Value = '1912', Edtf = '1912-12-13', Status = 'operating' },
	{ Page = 'Uncertain', Name = 'Uncertain', Value = '1971', Edtf = '[..1971]', Status = 'operating' },
} } )
local records = Records.forScope( Scope.new(), { table = 'Roller_Coasters', measures = { 'opened' }, lifecycle = 'any', limit = 5 } )
q = QUERIES[ #QUERIES ] or { fields = '', args = {} }
check( 'oldest ranks by the latest it can be', has( q.fields, 'YEAR(IF(Opened_EDTF LIKE' )
	and has( q.fields, 'COALESCE(Opened, Opened_Latest)' ), q.fields )
check( 'oldest asks for the date as written', has( q.fields, 'Opened_EDTF = Edtf' ), q.fields )
check( 'oldest leaves out what has no key', has( q.args.where, 'IS NOT NULL' ), q.args.where )
local entries = records[ 1 ] and records[ 1 ].entries or {}
check( 'an exact date has no display', entries[ 1 ] and entries[ 1 ].display == nil, entries[ 1 ] and entries[ 1 ].display )
check( 'an uncertain one says what was written', entries[ 2 ] and entries[ 2 ].display == '1971 or earlier',
	entries[ 2 ] and entries[ 2 ].display )
check( 'and still orders by its year', entries[ 2 ] and entries[ 2 ].value == 1971 )

local Format = require( 'Module:RankingsFormat' )
check( 'measurement prints the display', has( Format.measurement( 1971, 'year', 'metric', '1971 or earlier' ),
	'>1971 or earlier<' ) )
check( 'measurement without one prints the year', has( Format.measurement( 1912, 'year', 'metric' ), '>1912<' ) )
check( 'figure prints the display', Format.figure( {}, 1971, 'year', 'metric', '1971 or earlier' ) == '1971 or earlier' )

-- ── Provenance ───────────────────────────────────────────────────────────────

local Provenance = require( 'Module:Provenance' )
reset( {
	History = function( fields, args )
		if has( args.where, 'Position = 1' ) then
			return { { ID = '1', Page = 'Renamed', Name = 'New name', Start = '2023-04-01', Prec = '1' },
				{ ID = '2', Page = 'Approx', Name = 'New too', Start = '2023-04-01', Prec = '1' } }
		end
		return { { ID = '1', Name = 'Old name', Start = '1990-01-01' }, { ID = '2', Name = 'Old', Start = '1990-01-01' } }
	end,
	Rides = function( fields )
		return { { ID = '1', Page = 'Renamed', Name = 'New name', OpenedEdtf = '[..1989]', OpenedLatest = '1989-12-31' },
			{ ID = '2', Page = 'Approx', Name = 'New too', OpenedEdtf = '1989~', OpenedLatest = '1989-12-31' } }
	end,
} )
local renames = Provenance.renames( { year = 2023, table = 'Rides' } )
local found = {}
for _, r in ipairs( renames ) do found[ r.page ] = true end
q = nil
for _, x in ipairs( QUERIES ) do if x.tables == 'Rides' then q = x end end
check( 'renames read the latest an uncertain opening can be', q and has( q.fields, 'Opened_Latest=OpenedLatest' ), q and q.fields )
check( '"1989 or earlier" had opened before a 2023 rename', found.Renamed )
check( '"c. 1989" is not taken as certainly open', not found.Approx )

reset( { [ 'Rides=A,Roller_Coaster_Past_Locations=P' ] = { { Period = '2023', N = '5' } } } )
local moved = Provenance.movedByYear( Scope.new(), { tables = { 'Rides' } } )
q = QUERIES[ 1 ] or { fields = '', args = {} }
check( 'moved by year: the same year TimeSeries counts in', has( q.fields, 'YEAR(A.Opened_Earliest)=Period' ), q.fields )
check( 'moved by year: certain only', has( q.args.where, 'YEAR(A.Opened_Earliest) = YEAR(A.Opened_Latest)' ), q.args.where )
check( 'moved by year: counts', moved.Rides and moved.Rides[ 2023 ] == 5 )

-- Past locations, latest first: an uncertain closing is dated by its bounds.
reset( { Roller_Coaster_Past_Locations = function( fields )
	return {
		{ Page = 'Mover', Ordering = '1', Name = 'Exact', Closed = '1995-06-01', Prec = '1' },
		{ Page = 'Mover', Ordering = '2', Name = 'Uncertain', ClosedEdtf = '[1997..1998]',
		  ClosedEarliest = '1997-01-01', ClosedLatest = '1998-12-31' },
		{ Page = 'Mover', Ordering = '3', Name = 'Undated' },
	}
end } )
local prev = Provenance.previousLocations( { 'Mover' } ).Mover or { stints = {} }
q = QUERIES[ 1 ] or { fields = '' }
check( 'past locations read the closing bounds', has( q.fields, 'Closed_Latest=ClosedLatest' ), q.fields )
check( 'an uncertain later closing is the latest', prev.latest and prev.latest.name == 'Uncertain',
	prev.latest and prev.latest.name )
check( 'then the exact one', prev.stints[ 2 ] and prev.stints[ 2 ].name == 'Exact' )
check( 'undated last', prev.stints[ 3 ] and prev.stints[ 3 ].name == 'Undated' )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
