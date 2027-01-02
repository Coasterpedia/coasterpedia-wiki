-- Uncertain dates (migration/rebuild-2026-10.md A9): the Date column takes only
-- exact dates; from `building`, the EDTF and bounds go beside it. Coaster, ride,
-- water slide, past location and park, plus the data issues a date raises.
local H = require( 'henv' )
package.preload[ 'Module:Common' ] = function() return dofile( '../../Common.lua' ) end

local pass, fail = 0, 0
local function check( name, cond, got )
	if cond then pass = pass + 1; print( 'PASS  ' .. name )
	else fail = fail + 1; print( 'FAIL  ' .. name .. ( got ~= nil and ('  got: ' .. tostring( got )) or '' ) ) end
end

package.preload[ 'Module:Infobox/typed' ]  = function() return dofile( '../../Infobox/typed.lua' ) end
package.preload[ 'Module:Infobox/common' ] = function() return dofile( '../../Infobox/common.lua' ) end
package.preload[ 'Module:Maps' ]           = function() return { render = function() return 'MAP' end,
	renderData = function() return 'MAP' end, renderPoints = function() return 'MAP' end } end
package.preload[ 'Module:Country handler' ] = function()
	return { country = function( c ) return tostring( c ) end,
		_main = function() return 'CH' end, main = function() return 'CH' end }
end
package.preload[ 'Module:ImageGallery' ] = function()
	return setmetatable( {}, { __index = function() return function() return '' end end } )
end
package.preload[ 'Module:Infobox/tiered' ] = function() return dofile( 'Module_Infobox_tiered.lua' ) end
package.preload[ 'Module:Details' ] = function() return dofile( '../../Details.lua' ) end
mw.ext.cargo.query = function() return {} end

local STATE = require( 'Module:SchemaState' )._STATE

local PAGE = { text = 'Test Coaster', prefixedText = 'Test Coaster', namespace = 0, id = 1,
	-- Read by common.setCoordGap, the Add coordinates slot on a live ride with none.
	fullUrl = function( self, query ) return '//coasterpedia.net/index.php?title=' .. self.prefixedText .. '&' .. query end }
mw.title.getCurrentTitle = function() return PAGE end

--- Render one infobox; ns 0 stores, ns 10 declares.
local function run( module, args, ns )
	_G.__HARNESS_NS = ns or 0
	PAGE.namespace = ns or 0
	_G.__CARGO_ROWS, _G.__PP_LOG = {}, {}
	local M = dofile( '../../Infobox/' .. module .. '.lua' )
	local html = M.main( { args = args,
		callParserFunction = function() return '' end,
		preprocess = function( _, s ) return s end } )
	local main
	for _, r in ipairs( _G.__CARGO_ROWS ) do
		if r.table ~= 'History' then main = r.data end
	end
	return html, main or {}
end

local function find( html, s ) return html:find( s, 1, true ) ~= nil end

local DATES = { units = 'metric', name = 'Dated', status = 'defunct',
	park = '[[Some Park]]', country = 'UK',
	opened = "''1989 or earlier''", closed = '1997-98' }

-- ── old: the Date column only, and only exact dates reach it ────────────────
for _, t in ipairs( { 'Roller_Coasters', 'Rides', 'Water_Slides', 'Roller_Coaster_Past_Locations', 'Amusement_Parks' } ) do
	STATE[t] = 'old'
end
local html, row = run( 'coaster', DATES, 0 )
check( 'old: an uncertain opening stores no Date', row.Opened == nil, row.Opened )
check( 'old: no bounds stored', row.Opened_EDTF == nil and row.Opened_Latest == nil, row.Opened_EDTF )
check( 'old: the date still shows as written', find( html, '1989 or earlier' ) )
check( 'old: the MoS form raises nothing', not find( html, 'Manual of Style' ) and not find( html, "can't be read" ) )
run( 'coaster', DATES, 10 )
check( 'old: Opened_EDTF not declared', H.declaredType( 'Opened_EDTF' ) == nil, H.declaredType( 'Opened_EDTF' ) )
check( 'old: Opened still a Date', H.declaredType( 'Opened' ) == 'Date', H.declaredType( 'Opened' ) )

html, row = run( 'coaster', { units = 'metric', name = 'Jaycopter', status = 'defunct',
	park = '[[Some Park]]', country = 'USA', opened = 'c1964', closed = 'September 12, 1971' }, 0 )
check( 'c1964 no longer reaches Cargo as a day', row.Opened == nil, row.Opened )
check( 'an exact US date goes to Cargo as ISO', row.Closed == '1971-09-12', row.Closed )
html, row = run( 'coaster', { units = 'metric', name = 'M', status = 'defunct',
	park = '[[Some Park]]', country = 'UK', opened = 'May 1996', closed = '1998' }, 0 )
check( 'a month goes to Cargo as Month YYYY', row.Opened == 'May 1996', row.Opened )
check( 'a year goes to Cargo as YYYY', row.Closed == '1998', row.Closed )

-- ── building: EDTF and bounds beside each Date ──────────────────────────────
STATE.Roller_Coasters = 'building'
html, row = run( 'coaster', DATES, 0 )
check( 'building: Opened stays empty', row.Opened == nil, row.Opened )
check( 'building: Opened_EDTF', row.Opened_EDTF == '[..1989]', row.Opened_EDTF )
check( 'building: Opened_Earliest open', row.Opened_Earliest == nil, row.Opened_Earliest )
check( 'building: Opened_Latest', row.Opened_Latest == '1989-12-31', row.Opened_Latest )
check( 'building: Closed_EDTF', row.Closed_EDTF == '[1997..1998]', row.Closed_EDTF )
check( 'building: Closed bounds', row.Closed_Earliest == '1997-01-01' and row.Closed_Latest == '1998-12-31',
	tostring( row.Closed_Earliest ) .. '/' .. tostring( row.Closed_Latest ) )
run( 'coaster', DATES, 10 )
check( 'building: Opened_EDTF declared String', H.declaredType( 'Opened_EDTF' ) == 'String', H.declaredType( 'Opened_EDTF' ) )
check( 'building: Opened_Earliest declared Date', H.declaredType( 'Opened_Earliest' ) == 'Date', H.declaredType( 'Opened_Earliest' ) )
check( 'building: Closed_Latest declared Date', H.declaredType( 'Closed_Latest' ) == 'Date', H.declaredType( 'Closed_Latest' ) )
check( 'building: no Opening bounds (not in A9)', H.declaredType( 'Opening_EDTF' ) == nil, H.declaredType( 'Opening_EDTF' ) )

html, row = run( 'coaster', { units = 'metric', name = 'Exact', status = 'operating',
	park = '[[Some Park]]', country = 'UK', opened = '4 May 1996' }, 0 )
check( 'building: exact date keeps its Date', row.Opened == '1996-05-04', row.Opened )
check( 'building: exact date bounds are the day', row.Opened_Earliest == '1996-05-04' and row.Opened_Latest == '1996-05-04', row.Opened_Earliest )
check( 'building: exact EDTF', row.Opened_EDTF == '1996-05-04', row.Opened_EDTF )
STATE.Roller_Coasters = 'old'

-- ── the other four tables ───────────────────────────────────────────────────
for _, c in ipairs( {
	{ 'Rides', 'ride' }, { 'Water_Slides', 'water slide' }, { 'Amusement_Parks', 'park' },
} ) do
	STATE[c[1]] = 'old'
	html, row = run( c[2], DATES, 0 )
	check( c[1] .. ' old: no EDTF', row.Opened_EDTF == nil, row.Opened_EDTF )
	STATE[c[1]] = 'building'
	html, row = run( c[2], DATES, 0 )
	check( c[1] .. ' building: Opened_EDTF', row.Opened_EDTF == '[..1989]', row.Opened_EDTF )
	check( c[1] .. ' building: Closed_Latest', row.Closed_Latest == '1998-12-31', row.Closed_Latest )
	STATE[c[1]] = 'old'
end

STATE.Roller_Coaster_Past_Locations = 'building'
html, row = run( 'past location', { name = 'Dated', park = '[[Old Park]]', country = 'UK',
	opened = 'c. 1950', closed = '1960s' }, 0 )
check( 'past building: Opened_EDTF circa', row.Opened_EDTF == '1950~', row.Opened_EDTF )
check( 'past building: Closed decade', row.Closed_EDTF == '196X' and row.Closed_Latest == '1969-12-31', row.Closed_EDTF )
STATE.Roller_Coaster_Past_Locations = 'old'

-- ── data issues ─────────────────────────────────────────────────────────────
STATE.Roller_Coasters = 'building'
html, row = run( 'coaster', { units = 'metric', name = 'Sym', status = 'defunct',
	park = '[[Some Park]]', country = 'UK', opened = '≤ 1961', closed = 'Before 2016' }, 0 )
check( '≤ is read', row.Opened_EDTF == '[..1961]', row.Opened_EDTF )
check( '≤ is raised with the MoS spelling', find( html, '1961 or earlier' ) and find( html, 'Manual of Style' ) )
check( 'before is raised as one year earlier', find( html, '2015 or earlier' ) )
check( 'non-standard category', find( html, 'Pages with non-standard infobox dates' ) )

html, row = run( 'coaster', { units = 'metric', name = 'Typo', status = 'defunct',
	park = '[[Some Park]]', country = 'UK', opened = '2006 of earlier', closed = 'present' }, 0 )
check( 'an unreadable date stores nothing', row.Opened == nil and row.Opened_EDTF == nil, row.Opened_EDTF )
check( 'an unreadable date is raised', find( html, "can't be read as a date" ) )
check( 'present is raised as not a date', find( html, "isn't a date" ) )
check( 'unreadable category', find( html, 'Pages with unreadable infobox dates' ) )
check( 'still shows as written', find( html, '2006 of earlier' ) )
STATE.Roller_Coasters = 'old'

-- ── closed before it opened ─────────────────────────────────────────────────
local function out( module, opened, closed )
	return ( run( module, { units = 'metric', name = 'Order', status = 'defunct',
		park = '[[Some Park]]', country = 'UK', opened = opened, closed = closed }, 0 ) )
end
html = out( 'coaster', 'c. 2004', '1997' )
check( 'closing certainly before opening is raised', find( html, 'The closing date (1997) is before the opening date (c. 2004).' ) )
check( 'and categorised', find( html, 'Pages with infobox dates out of order' ) )
html = out( 'coaster', '1995', '1990s' )
check( 'a closing that may be after the opening is left alone', not find( html, 'is before the opening date' ) )
html = out( 'coaster', '4 May 1996', '4 May 1996' )
check( 'closing on the opening day is not out of order', not find( html, 'is before the opening date' ) )
html = out( 'ride', '2005', '2001 or earlier' )
check( 'ride: raised through renderDate', find( html, 'The closing date (2001 or earlier) is before the opening date (2005).' ) )
html = out( 'park', '1980', '1975' )
check( 'park: raised', find( html, 'is before the opening date' ) )
html = run( 'past location', { name = 'Order', park = '[[Old Park]]', country = 'UK',
	opened = '1990', closed = '1985' }, 0 )
check( 'past location: raised', find( html, 'is before the opening date' ) )
html = out( 'water slide', '2010', nil )
check( 'no closing, nothing to compare', not find( html, 'is before the opening date' ) )

-- ── a planned opening keeps its year ────────────────────────────────────────
for _, c in ipairs( { { 'Roller_Coasters', 'coaster' }, { 'Rides', 'ride' },
	{ 'Water_Slides', 'water slide' }, { 'Amusement_Parks', 'park' } } ) do
	local was = STATE[c[1]]
	STATE[c[1]] = 'live'
	local function opening( text )
		local out, stored = run( c[2], { units = 'metric', name = 'Planned', status = 'under construction',
			park = '[[Some Park]]', country = 'Germany', opening = text }, 0 )
		return stored.Opening, out
	end
	local got, out = opening( 'Late 2028' )
	check( c[1] .. ': Late 2028 is stored as 2028', got == '2028', got )
	check( c[1] .. ': and still shows as written', find( out, 'Late 2028' ) )
	for text, want in pairs( { ['Spring 2027'] = '2027', ['Mid-2027'] = '2027', ['April–August 2027'] = '2027',
		['March 2027'] = 'March 2027', ['2027-05-04'] = '2027-05-04', ['2027'] = '2027' } ) do
		got = opening( text )
		check( c[1] .. ': ' .. text .. ' is stored as ' .. want, got == want, got )
	end
	for _, text in ipairs( { "''2026 or later''", '2027-2029', 'c. 2028', 'Summer 2028?', 'Unknown' } ) do
		got = opening( text )
		check( c[1] .. ': ' .. text .. ' stores no date', got == nil, got )
	end
	local _, stored = run( c[2], { units = 'metric', name = 'Open', status = 'operating',
		park = '[[Some Park]]', country = 'UK', opened = 'Late 2020' }, 0 )
	check( c[1] .. ': Opened still takes only an exact date', stored.Opened == nil
		and stored.Opened_EDTF == '2020-39', stored.Opened )
	STATE[c[1]] = was
end

-- ── Opening and Closing bounds, waiting for the next rebuild ────────────────
local PENDING = require( 'Module:SchemaState' )._PENDING_STATE
for _, c in ipairs( { { 'Roller_Coasters', 'coaster' }, { 'Rides', 'ride' },
	{ 'Water_Slides', 'water slide' }, { 'Amusement_Parks', 'park' } } ) do
	local was = STATE[c[1]]
	STATE[c[1]] = 'live'
	local plan = { units = 'metric', name = 'Planned', status = 'under construction',
		park = '[[Some Park]]', country = 'Germany', opening = 'Late 2028' }
	local last = { units = 'metric', name = 'Going', status = 'operating',
		park = '[[Some Park]]', country = 'Germany', closing = '2027 or later' }

	check( c[1] .. ': pending columns start switched off', PENDING[c[1]] == 'old', PENDING[c[1]] )
	local _, stored = run( c[2], plan, 0 )
	check( c[1] .. ' waiting: no Opening_EDTF stored', stored.Opening_EDTF == nil and stored.Opening_Latest == nil, stored.Opening_EDTF )
	run( c[2], plan, 10 )
	check( c[1] .. ' waiting: none declared', H.declaredType( 'Opening_EDTF' ) == nil and H.declaredType( 'Closing_Latest' ) == nil )
	check( c[1] .. ' waiting: Opened_EDTF still declared', H.declaredType( 'Opened_EDTF' ) == 'String' )

	PENDING[c[1]] = 'building'
	_, stored = run( c[2], plan, 0 )
	check( c[1] .. ' building: the whole date is stored', stored.Opening_EDTF == '2028-39'
		and stored.Opening_Earliest == '2028-09-01' and stored.Opening_Latest == '2028-12-31', stored.Opening_EDTF )
	check( c[1] .. ' building: Opening is exact dates only again', stored.Opening == nil, stored.Opening )
	_, stored = run( c[2], last, 0 )
	check( c[1] .. ' building: Closing too', stored.Closing_EDTF == '[2027..]' and stored.Closing_Latest == nil, stored.Closing_EDTF )
	run( c[2], plan, 10 )
	check( c[1] .. ' building: declared', H.declaredType( 'Opening_EDTF' ) == 'String'
		and H.declaredType( 'Opening_Latest' ) == 'Date' and H.declaredType( 'Closing_Earliest' ) == 'Date' )
	PENDING[c[1]] = 'old'
	STATE[c[1]] = was
end

print( string.format( '\n%d passed, %d failed', pass, fail ) )
os.exit( fail == 0 and 0 or 1 )
