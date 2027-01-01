-- Module:Product variant table — §5.2. Layout flip, empty-column dropping,
-- group headers, anchors, and the unsaved-page guard.
local H = require( 'henv' )

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got and ('  got: ' .. tostring( got )) or '' ) ) end
end

package.preload[ 'Module:Infobox/typed' ] = function()
	return dofile( '../../Infobox/typed.lua' )
end
package.preload[ 'Module:Infobox/product/common' ] = function()
	return dofile( '../../Infobox/product/common.lua' )
end
package.preload[ 'Module:Maps' ] = function()
	-- renderData is the live path (Gadget:AtlasMap); render() is the Cargo map
	-- only Module:Maps/Examples still calls. Both return the same marker so a
	-- driver asserting on placement does not care which one ran.
	return { render = function() return 'MAP' end,
	         renderData = function() return 'MAP' end,
	         renderPoints = function() return 'MAP' end }
end
-- The real common, not tenv's stub: this driver checks rendered measurements.
package.preload[ 'Module:Infobox/common' ] = function()
	return dofile( '../../Infobox/common.lua' )
end
package.preload[ 'Module:Hatnote' ] = function()
	return { _hatnote = function( text ) return 'HATNOTE(' .. text .. ')' end }
end

-- Units per variant: the layer-2 module is driven on its own in
-- drive_varianttally.lua, so here it answers whatever TALLY holds.
local TALLY, TALLY_ARGS = {}, nil
package.preload[ 'Module:VariantTally' ] = function()
	return { forProduct = function( tbl, scope, titles )
		TALLY_ARGS = { table = tbl, titles = titles }
		return TALLY
	end }
end

mw.uri = mw.uri or {}
mw.uri.anchorEncode = function( s ) return ( s:gsub( ' ', '_' ) ) end

-- ROWS_BY_TABLE lets the class-detection probes answer per table; the COUNT(*)
-- probe and the real query both come through here.
local ROWS_BY_TABLE, QUERIED, PROBES = {}, nil, 0
mw.ext.cargo.query = function( tbl, fields, opts )
	-- CargoUtils.findAllTitlesForPage, resolving the product's titles.
	if tbl == '_pageData' then return {} end
	local rows = ROWS_BY_TABLE[ tbl ] or {}
	if fields:find( 'COUNT(*)', 1, true ) then
		PROBES = PROBES + 1
		return { { N = tostring( #rows ) } }
	end
	QUERIED = { table = tbl, fields = fields, opts = opts }
	return rows
end

local PAGE = { text = "Disk'O (Zamperla product)",
	prefixedText = "Disk'O (Zamperla product)", namespace = 0, id = 9001 }
mw.title.getCurrentTitle = function() return PAGE end

local T = dofile( '../../Product variant table.lua' )

--- `where` is the class whose variant table holds the rows.
local function run( where, rows, args, pageID )
	ROWS_BY_TABLE = {}
	local tables = { coaster = 'Roller_Coaster_Product_Variants',
		ride = 'Ride_Product_Variants', waterslide = 'Water_Slide_Product_Variants' }
	ROWS_BY_TABLE[ tables[ where ] ] = rows
	QUERIED, PROBES = nil, 0
	PAGE.id = pageID == nil and 9001 or pageID
	_G.__HARNESS_NS = 0
	return T.main( {
		args = args or {},
		extensionTag = function( _, t ) return '<' .. t.name .. '/>' end,
	} )
end

local function row( t )
	t.Units = t.Units or 'metric'
	return t
end

-- ── the query (§5.2) ────────────────────────────────────────────────────────

run( "coaster", { row{ Variant_Name = 'A', Height = '35' } } )
check( 'queries the coaster variant table',
	QUERIED.table == 'Roller_Coaster_Product_Variants', QUERIED.table )
check( 'skips the nameless base row',
	QUERIED.opts.where:find( 'Variant_Name IS NOT NULL', 1, true ) ~= nil )
check( 'scopes to this page', QUERIED.opts.where:find( '_pageID = 9001', 1, true ) ~= nil )
check( 'orders by group then name',
	QUERIED.opts.orderBy == 'Variant_Group, Variant_Name', QUERIED.opts.orderBy )
check( 'requests both dimension fields',
	QUERIED.fields:find( 'Dimension1', 1, true ) and QUERIED.fields:find( 'Dimension2', 1, true ) )

-- ── layout flip ─────────────────────────────────────────────────────────────

local three = {
	row{ Variant_Name = 'A', Height = '35' },
	row{ Variant_Name = 'B', Height = '40' },
	row{ Variant_Name = 'C', Height = '45' },
}
local four = {
	row{ Variant_Name = 'A', Height = '35' }, row{ Variant_Name = 'B', Height = '40' },
	row{ Variant_Name = 'C', Height = '45' }, row{ Variant_Name = 'D', Height = '50' },
}

local html = run( "coaster", three )
check( 'three variants transpose', html:find( 'sortable', 1, true ) == nil )
check( 'transposed puts the field label in a row header',
	html:find( '>Height<', 1, true ) ~= nil )

html = run( "coaster", four )
check( 'four variants become rows', html:find( 'sortable', 1, true ) ~= nil )
check( 'rows layout heads the name column', html:find( '>Variant<', 1, true ) ~= nil )

check( 'layout=rows overrides the flip',
	run( "coaster", three, { layout = 'rows' } ):find( 'sortable', 1, true ) ~= nil )
check( 'layout=transposed overrides the flip',
	run( "coaster", four, { layout = 'transposed' } ):find( 'sortable', 1, true ) == nil )
check( 'an unknown layout falls back to the count',
	run( "coaster", four, { layout = 'nonsense' } ):find( 'sortable', 1, true ) ~= nil )

-- ── one variant still renders (§5.2) ────────────────────────────────────────

html = run( "coaster", { row{ Variant_Name = 'Only', Height = '35' } } )
check( 'a single named variant renders', html:find( 'Only', 1, true ) ~= nil )
check( 'zero variants render nothing', run( "coaster", {} ) == '' )

-- ── empty columns drop ──────────────────────────────────────────────────────

html = run( "coaster", four )
check( 'a column no variant fills is dropped', html:find( 'G-Force', 1, true ) == nil )
check( 'a column one variant fills is kept', ( function()
	local mixed = {
		row{ Variant_Name = 'A', Height = '35' }, row{ Variant_Name = 'B', Height = '40' },
		row{ Variant_Name = 'C', Height = '45' },
		row{ Variant_Name = 'D', Height = '50', GForce = '5.2' },
	}
	return run( "coaster", mixed ):find( 'G-Force', 1, true ) ~= nil
end )() )
check( 'a variant missing a kept column shows a dash', ( function()
	local mixed = {
		row{ Variant_Name = 'A', Height = '35' }, row{ Variant_Name = 'B', Height = '40' },
		row{ Variant_Name = 'C', Height = '45' },
		row{ Variant_Name = 'D', Height = '50', GForce = '5.2' },
	}
	return run( "coaster", mixed ):find( '—', 1, true ) ~= nil
end )() )
check( 'Area needs only one of the two dimension fields present to drop', ( function()
	return run( "coaster", four ):find( '>Area<', 1, true ) == nil
end )() )

-- ── groups ──────────────────────────────────────────────────────────────────

local grouped = {
	row{ Variant_Name = 'A', Variant_Group = 'Simple', Height = '35' },
	row{ Variant_Name = 'B', Variant_Group = 'Simple', Height = '40' },
	row{ Variant_Name = 'C', Variant_Group = 'Coaster', Height = '45' },
	row{ Variant_Name = 'D', Variant_Group = 'Coaster', Height = '50' },
}
-- One table per group: each block stays independently sortable, and no header
-- row can go stale under a sort.
html = run( 'coaster', grouped )
check( 'one table per group', select( 2, html:gsub( '<table', '' ) ) == 2 )
check( 'each table is captioned with its group',
	html:find( '<caption class="variantTable__group">Simple</caption>', 1, true ) ~= nil
	and html:find( '<caption class="variantTable__group">Coaster</caption>', 1, true ) ~= nil )
check( 'group blocks follow the query order',
	html:find( 'Simple', 1, true ) < html:find( 'Coaster', 1, true ) )
check( 'each block keeps its own variants',
	html:match( 'Simple(.-)Coaster' ):find( '>A<', 1, true ) ~= nil )
-- MediaWiki's sanitizer escapes <thead>/<tbody> into visible text; Remex builds
-- the tbody itself, as it does for every hand-written wikitable.
check( 'no thead or tbody is emitted',
	html:find( 'thead', 1, true ) == nil and html:find( 'tbody', 1, true ) == nil )
check( 'every block is sortable',
	select( 2, html:gsub( 'sortable', '' ) ) == 2 )
check( 'no Group column survives', html:find( '>Group<', 1, true ) == nil )
check( 'no full-width header row is emitted', html:find( 'colspan', 1, true ) == nil )

check( 'columns are chosen across all groups, not per block', ( function()
	-- only a Coaster-group variant has a G-Force; the Simple block must still
	-- carry the column, or the two blocks stop being comparable
	local mixed = {
		row{ Variant_Name = 'A', Variant_Group = 'Simple', Height = '35' },
		row{ Variant_Name = 'B', Variant_Group = 'Simple', Height = '40' },
		row{ Variant_Name = 'C', Variant_Group = 'Coaster', Height = '45' },
		row{ Variant_Name = 'D', Variant_Group = 'Coaster', Height = '50', GForce = '5.2' },
	}
	local h = run( 'coaster', mixed )
	return select( 2, h:gsub( 'G%-Force', '' ) ) == 2
end )() )

check( 'ungrouped variants make one uncaptioned table',
	run( 'coaster', four ):find( '<caption', 1, true ) == nil )
check( 'ungrouped variants still make a single table',
	select( 2, run( 'coaster', four ):gsub( '<table', '' ) ) == 1 )
check( 'a mix of grouped and ungrouped splits into blocks', ( function()
	local mixed = {
		row{ Variant_Name = 'A', Height = '35' },
		row{ Variant_Name = 'B', Variant_Group = 'Simple', Height = '40' },
		row{ Variant_Name = 'C', Variant_Group = 'Simple', Height = '45' },
		row{ Variant_Name = 'D', Variant_Group = 'Simple', Height = '50' },
	}
	local h = run( 'coaster', mixed )
	return select( 2, h:gsub( '<table', '' ) ) == 2
		and select( 2, h:gsub( '<caption', '' ) ) == 1
end )() )

check( 'transposed splits per group too', ( function()
	local h = run( 'coaster', grouped, { layout = 'transposed' } )
	return select( 2, h:gsub( '<table', '' ) ) == 2
		and h:find( '<caption', 1, true ) ~= nil
end )() )
check( 'the layout flip is decided once for the whole page', ( function()
	-- four variants in three groups: every block is small, but the total is
	-- above the limit, so all of them render as rows
	local many = {
		row{ Variant_Name = 'A', Variant_Group = 'One', Height = '35' },
		row{ Variant_Name = 'B', Variant_Group = 'Two', Height = '40' },
		row{ Variant_Name = 'C', Variant_Group = 'Two', Height = '45' },
		row{ Variant_Name = 'D', Variant_Group = 'Three', Height = '50' },
	}
	local h = run( 'coaster', many )
	return select( 2, h:gsub( 'sortable', '' ) ) == 3
end )() )

-- ── units ───────────────────────────────────────────────────────────────────

html = run( "coaster", { row{ Variant_Name = 'A', Height = '35', Speed = '47' } } )
check( 'metric rows use metric units',
	html:find( '35 m', 1, true ) ~= nil or html:find( '35</span>', 1, true ) ~= nil )
html = run( "coaster", { row{ Variant_Name = 'A', Units = 'imperial', Height = '115' } } )
check( 'an imperial row uses imperial units', html:find( 'ft', 1, true ) ~= nil )
check( 'unit-bearing cells stay gadget-convertable',
	html:find( 'convertable-length', 1, true ) ~= nil )

-- ── dates ───────────────────────────────────────────────────────────────────

-- Python (WhiteWater West product): Cargo holds "2011" as 2011-01-01 at year
-- precision, and the cell printed the raw day. The date checks below start
-- from tables without the A9 columns; the switch is tested after them.
local STATE = require( 'Module:SchemaState' )._STATE
local SAVED_STATE = {}
for _, t in ipairs( { 'Roller_Coaster_Product_Variants', 'Ride_Product_Variants',
		'Water_Slide_Product_Variants' } ) do
	SAVED_STATE[ t ] = STATE[ t ]
	STATE[ t ] = 'old'
end
html = run( 'waterslide', {
	row{ Variant_Name = 'Family Python', Introduced = '2011-01-01', Introduced__precision = '3' },
	row{ Variant_Name = 'Python', Introduced = '2011-01-01', Introduced__precision = '3' },
} )
check( 'requests the date precision',
	QUERIED.fields:find( 'Introduced__precision', 1, true ) ~= nil, QUERIED.fields )
check( 'a year-precision date shows the year', html:find( '>2011<', 1, true ) ~= nil, html )
check( 'no invented day', html:find( '2011-01-01', 1, true ) == nil, html )
html = run( 'coaster', { row{ Variant_Name = 'A', Introduced = '1996-05-01', Introduced__precision = '2' } } )
check( 'a month-precision date shows the month', html:find( '>May 1996<', 1, true ) ~= nil, html )
html = run( 'coaster', { row{ Variant_Name = 'A', Discontinued = '1996-05-04', Discontinued__precision = '1' } } )
check( 'a day-precision date shows the day', html:find( '>4 May 1996<', 1, true ) ~= nil, html )
check( 'no EDTF requested while SchemaState lists none',
	QUERIED.fields:find( '_EDTF', 1, true ) == nil, QUERIED.fields )

html = run( 'coaster', four, { layout = 'rows' } )
check( 'no date column when no variant has one', html:find( '>Introduced<', 1, true ) == nil )
local dated = {
	row{ Variant_Name = 'A', Introduced = '1996-05-04', Introduced__precision = '1' },
	row{ Variant_Name = 'B', Introduced = '1990-01-01', Introduced__precision = '3' },
	row{ Variant_Name = 'C' }, row{ Variant_Name = 'D' },
}
html = run( 'coaster', dated )
check( 'a date sorts by its ISO day', html:find( 'data-sort-value="1996-05-04"', 1, true ) ~= nil, html )
check( 'an undated variant shows a dash and no sort key',
	select( 2, html:gsub( 'data%-sort%-value', '' ) ) == 2, html )

-- Once the table has the A9 columns, an uncertain date shows as written.
for _, s in ipairs( { 'old', 'building' } ) do
	STATE.Roller_Coaster_Product_Variants = s
	run( 'coaster', dated )
	check( s .. ': no EDTF requested before the switch',
		QUERIED.fields:find( '_EDTF', 1, true ) == nil, QUERIED.fields )
end
STATE.Roller_Coaster_Product_Variants = 'live'
html = run( 'coaster', {
	row{ Variant_Name = 'A', Introduced_EDTF = '[..1989]', Introduced_Latest = '1989-12-31' },
	row{ Variant_Name = 'B', Introduced = '1996-01-01', Introduced__precision = '3',
		Introduced_EDTF = '1996', Introduced_Earliest = '1996-01-01', Introduced_Latest = '1996-12-31' },
	row{ Variant_Name = 'C' }, row{ Variant_Name = 'D' },
} )
check( 'requests the EDTF and bounds when listed',
	QUERIED.fields:find( 'Introduced_EDTF', 1, true ) and QUERIED.fields:find( 'Introduced_Earliest', 1, true )
	and QUERIED.fields:find( 'Introduced_Latest', 1, true ), QUERIED.fields )
check( 'an uncertain date shows in words', html:find( '>1989 or earlier<', 1, true ) ~= nil, html )
check( 'an open-ended date sorts by its known end',
	html:find( 'data-sort-value="1989-12-31"', 1, true ) ~= nil, html )
check( 'a bounded date sorts by its earliest day',
	html:find( 'data-sort-value="1996-01-01"', 1, true ) ~= nil, html )
run( 'ride', { row{ Variant_Name = 'A', Introduced = '1996-01-01', Introduced__precision = '3' } } )
check( 'another table still old requests no EDTF',
	QUERIED.fields:find( '_EDTF', 1, true ) == nil, QUERIED.fields )
for t, s in pairs( SAVED_STATE ) do STATE[ t ] = s end

-- ── anchors (§5.3) ──────────────────────────────────────────────────────────

html = run( "coaster", { row{ Variant_Name = "Mega Disk'O (40)", Height = '35' } } )
check( 'variant names carry an anchor id',
	html:find( 'id="Mega_Disk\'O_(40)"', 1, true ) ~= nil )

-- ── unsaved page (§7) ───────────────────────────────────────────────────────

html = run( "coaster", four, {}, 0 )
check( 'unsaved page says so, rather than rendering empty',
	html:find( 'Variants appear here once the page is saved', 1, true ) ~= nil )
check( 'unsaved page renders no table', html:find( '<table', 1, true ) == nil )

-- ── the other two classes ───────────────────────────────────────────────────

run( "ride", { row{ Variant_Name = 'A', Cabins = '2' } } )
check( 'ride reads its own table', QUERIED.table == 'Ride_Product_Variants', QUERIED.table )
check( 'ride requests Sweep', QUERIED.fields:find( 'Sweep', 1, true ) ~= nil )
check( 'ride requests no coaster field', QUERIED.fields:find( 'Track_Length', 1, true ) == nil )

run( "waterslide", { row{ Variant_Name = 'A', Length = '160' } } )
check( 'water slide reads its own table',
	QUERIED.table == 'Water_Slide_Product_Variants', QUERIED.table )
check( 'water slide requests Max_Weight_Per_Tube',
	QUERIED.fields:find( 'Max_Weight_Per_Tube', 1, true ) ~= nil )
check( 'water slide requests Diameter', QUERIED.fields:find( 'Diameter', 1, true ) ~= nil )

html = run( "waterslide", { row{ Variant_Name = '24', Diameter = '24', Units = 'imperial' },
	row{ Variant_Name = '32' } } )
check( 'a water slide diameter renders in its own units', html:find( 'ft', 1, true ) ~= nil )
check( 'and gets a Diameter column', html:find( 'Diameter', 1, true ) ~= nil )

html = run( "waterslide", { row{ Variant_Name = 'A', Max_Weight = '150' } } )
check( 'weight renders with a weight unit', html:find( 'kg', 1, true ) ~= nil )

-- ── one template, class detected ────────────────────────────────────────────

run( 'coaster', { row{ Variant_Name = 'A', Height = '35' } } )
check( 'a coaster page is detected without a class param',
	QUERIED.table == 'Roller_Coaster_Product_Variants', QUERIED.table )
check( 'detection stops at the first table with rows', PROBES == 1, PROBES )

run( 'waterslide', { row{ Variant_Name = 'A', Length = '160' } } )
check( 'a water slide page is detected',
	QUERIED.table == 'Water_Slide_Product_Variants', QUERIED.table )
check( 'detection probes every table until it finds one', PROBES == 3, PROBES )

check( 'no variants in any table renders nothing',
	run( 'coaster', {} ) == '' )

run( 'ride', { row{ Variant_Name = 'A', Cabins = '2' } }, { class = 'water slide' } )
check( 'an explicit class param wins over detection',
	QUERIED.table == 'Water_Slide_Product_Variants', QUERIED.table )
check( 'an explicit class param skips the probes', PROBES == 0, PROBES )

run( 'coaster', { row{ Variant_Name = 'A', Height = '35' } }, { class = 'nonsense' } )
check( 'an unknown class param falls back to detection',
	QUERIED.table == 'Roller_Coaster_Product_Variants', QUERIED.table )

-- ── units per variant ───────────────────────────────────────────────────────

local function units( operating, closed, opened )
	local byStatus = {}
	if operating then byStatus[ 'operating' ] = operating end
	if closed then byStatus[ 'defunct' ] = closed end
	return { total = ( operating or 0 ) + ( closed or 0 ), byStatus = byStatus, firstOpened = opened }
end

TALLY = {}
html = run( 'waterslide', four )
check( 'no installations: no unit columns', html:find( 'Operational', 1, true ) == nil )
check( 'no installations: no note', html:find( 'HATNOTE', 1, true ) == nil )
check( 'asks for the class\'s attraction table', TALLY_ARGS.table == 'Water_Slides', TALLY_ARGS.table )

TALLY = { A = units( 3, 1, '2004-06-01' ), B = units( 2, nil, '2010-01-01' ) }
html = run( 'waterslide', four )
check( 'an operating unit makes the Operational column', html:find( '>Operational<', 1, true ) ~= nil )
check( 'a defunct unit counts as Closed', html:find( '>Closed<', 1, true ) ~= nil )
check( 'a bucket no variant fills is dropped', html:find( 'Under construction', 1, true ) == nil )
check( 'first opened shows the year', html:find( '>2004<', 1, true ) ~= nil )
check( 'and sorts by the full date', html:find( 'data-sort-value="2004-06-01"', 1, true ) ~= nil )
check( 'a count sorts as a number', html:find( 'data-sort-value="3"', 1, true ) ~= nil )
check( 'counts are right-aligned', html:find( 'variantTable__count', 1, true ) ~= nil )
check( 'a variant with no units shows a dash', select( 2, html:gsub( '—', '' ) ) >= 4 )
check( 'the note says where the counts come from', html:find( 'Product field links to this', 1, true ) ~= nil )

TALLY = { A = units( 1 ), [ '' ] = units( 2 ), Custom = units( 1 ) }
html = run( 'waterslide', four )
check( 'installations with no variant get an Unknown row', html:find( "''Unknown''", 1, true ) ~= nil )
check( 'a value no block declares gets its own row', html:find( '>Custom<', 1, true ) ~= nil )
check( 'Unknown comes last', html:find( 'Custom', 1, true ) < html:find( 'Unknown', 1, true ) )
check( 'a recorded value carries no anchor', html:find( 'id="Custom"', 1, true ) == nil )
check( 'a declared variant keeps its anchor', html:find( 'id="A"', 1, true ) ~= nil )

TALLY = { A = units( 1 ), [ '' ] = units( 4 ) }
html = run( 'waterslide', { row{ Variant_Name = 'A', Height = '35' }, row{ Variant_Name = 'B', Height = '40' } } )
check( 'two variants plus Unknown still transpose', html:find( 'sortable', 1, true ) == nil )
check( 'and Unknown is a column', html:find( "''Unknown''", 1, true ) ~= nil )
TALLY = {}

-- ── riders per tube, a list field ──────────────────────────────────────────

TALLY = {}
html = run( 'waterslide', { row{ Variant_Name = 'A', Riders_Tube = '4#2' }, row{ Variant_Name = 'B', Riders_Tube = '' },
	row{ Variant_Name = 'C' }, row{ Variant_Name = 'D', Riders_Tube = '6' } } )
check( 'riders per tube is requested', QUERIED.fields:find( 'Riders_Tube', 1, true ) ~= nil )
check( 'riders per tube shows each value, smallest first', html:find( '>2, 4<', 1, true ) ~= nil )
check( 'riders per tube sorts by its first value', html:find( 'data-sort-value="2"', 1, true ) ~= nil )
check( 'coasters have no riders-per-tube column', ( function()
	run( 'coaster', four ); return QUERIED.fields:find( 'Riders_Tube', 1, true ) == nil end )() )

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
