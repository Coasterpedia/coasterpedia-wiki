-- lua5.4 run.lua   (from Modules/CountryPage-harness)
require( 'env' )

local failures = 0
local function check( label, cond )
	print( ( cond and 'PASS  ' or 'FAIL  ' ) .. label )
	if not cond then failures = failures + 1 end
end
local function has( s, needle ) return s:find( needle, 1, true ) ~= nil end

local function fresh()
	for k in pairs( package.loaded ) do
		if k:match( '^Module:' ) then package.loaded[ k ] = nil end
	end
	CALLS = {}
	return require( 'Module:CountryPage' )
end

-- ── Yemen: one coaster, a red-linked park, a photo on file ────────────────
CARGO = function( tbl, fields )
	if fields:find( 'COUNT(DISTINCT', 1, true ) then
		return tbl == 'Roller_Coasters' and { { Value = 'operating', N = '1' } } or {}
	end
	if fields:find( '_pageName=Page,Name=Name,Location', 1, true ) then
		if tbl ~= 'Roller_Coasters' then return {} end
		return { {
			Page = 'Looping Star (Aden Park)', Name = 'Looping Star', Park = '[[Aden Park]]',
			Location = 'Aden, Adan', Status = 'operating', Opened = '', Opening = '',
			Image = 'Looping Star (Aden Park) 2.jpg', Owner = '', Manufacturer = '[[Pinfari]]',
			Category1 = 'Steel', M_Height_Metric = '', M_Speed_Metric = '', M_Track_Length_Metric = '',
			M_Tallest_Drop_Metric = '',
		} }
	end
	if tbl == '_pageData' then
		return { { PageTitle = 'Looping Star (Aden Park) 2.jpg', PageName = 'File:Looping Star (Aden Park) 2.jpg' } }
	end
	return {}
end
EXISTS = {}

local CountryPage = fresh()
local yemen = CountryPage.render_page_v2( frame_for{ Country = 'Yemen' } )
print( '\n' .. yemen .. '\n' )

check( 'Yemen: back to the countries index', has( yemen, '<div class="cp-country__back">← [[Coasterpedia:Countries|All countries]]</div>' ) )
check( 'Yemen: flag indicator', has( yemen, '<indicator name="flag">[[File:Yemen.svg|32px|link=|alt=]]</indicator>' ) )
check( 'Yemen: intro says one roller coaster', has( yemen, 'Coasterpedia holds one roller coaster in Yemen so far.' ) )
check( 'Yemen: no counts strip', not has( yemen, 'cp-country__counts' ) )
check( 'Yemen: no records', not has( yemen, '==Records==' ) )
check( 'Yemen: no parks grid', not has( yemen, 'Biggest parks' ) )
check( 'Yemen: map kept', has( yemen, '<MAP/>' ) )
check( 'Yemen: coaster heading', has( yemen, '==Roller coasters==' ) )
check( 'Yemen: photo rendered', has( yemen, '[[File:Looping Star (Aden Park) 2.jpg|240px' ) )
check( 'Yemen: chips in order', has( yemen, '<span class="t-chip">Steel</span><span class="t-chip">Pinfari</span>' ) )
check( 'Yemen: where line keeps park link', has( yemen, '[[Aden Park]] · Aden, Adan' ) )
check( 'Yemen: missing line', has( yemen, 'No opening date or dimensions recorded.' ) )
check( 'Yemen: park gap', has( yemen, 'Aden Park has no article' ) )
check( 'Yemen: no photo gap (a photo exists)', not has( yemen, 'no photograph' ) )
check( 'Yemen: date gap', has( yemen, 'Looping Star has no opening date' ) )
check( 'Yemen: dimensions gap', has( yemen, 'Looping Star has no dimensions' ) )
check( 'Yemen: edit link', has( yemen, 'title=Looping_Star_(Aden_Park)&action=edit Edit the article]' ) )
check( 'Yemen: help heading last', yemen:find( '==Help fill this in==', 1, true ) > yemen:find( '==Roller coasters==', 1, true ) )
local rosterCall
for _, c in ipairs( CALLS ) do if c[ 2 ]:find( 'Name=Name,Location' ) and c[ 1 ] == 'Water_Slides' then rosterCall = c end end
check( 'Water_Slides roster asks for no Owner', rosterCall and not rosterCall[ 2 ]:find( 'Owner' ) )

-- ── Three rides, one park, no photos ──────────────────────────────────────
CARGO = function( tbl, fields )
	if fields:find( 'COUNT(DISTINCT', 1, true ) then
		if tbl == 'Rides' then return { { Value = 'operating', N = '3' }, { Value = 'defunct', N = '1' } } end
		if tbl == 'Amusement_Parks' then return { { Value = 'operating', N = '1' } } end
		return {}
	end
	if fields:find( '_pageName=Page,Name=Name,Location', 1, true ) then
		if tbl == 'Rides' then
			return {
				{ Page = 'Big Wheel (Casela)', Name = 'Big Wheel', Park = '[[Casela]]', Location = 'Cascavelle, Mauritius', Status = 'operating', Opened = '2015-01-01', OpenedPrecision = '3', M_Height_Metric = '30' },
				{ Page = 'Frisbee (Joe Showman)', Name = 'Frisbee', Owner = '[[Joe Showman]]', Status = 'operating' },
				{ Page = 'Pirate Ship (Port Louis)', Name = 'Pirate Ship', Park = '[[Port Louis Fun Fair]]', Location = 'Port Louis, Mauritius', Status = 'defunct',
				  OpenedEdtf = UNCERTAIN and '[..1989]' or nil, OpeningEdtf = PLANNED and '2028-39' or nil },
				-- The live Mauritius row: a placeholder park on a touring ride.
				{ Page = 'Scream Machine (Mark Thurston)', Name = 'Scream Machine', Park = 'Owner unknown', Location = 'Travelling', Status = 'operating', Opened = '2018-09-01', OpenedPrecision = '2' },
			}
		end
		if tbl == 'Amusement_Parks' then
			return { { Page = 'Casela', Name = 'Casela Nature Parks', Location = 'Cascavelle, Mauritius', Status = 'operating', Opened = '1979-01-01', OpenedPrecision = '3' } }
		end
		return {}
	end
	return {}
end
EXISTS = { Casela = true }

CountryPage = fresh()
local mu = CountryPage.render_page_v2( frame_for{ Country = 'Mauritius' } )
print( '\n' .. mu .. '\n' )

check( 'Mauritius: intro joins types', has( mu, 'Coasterpedia holds four rides and one park in Mauritius so far.' ) )
check( 'Mauritius: placeholder park on a touring ride reads as travelling', has( mu, 'Travelling · Opened F Y(2018-09-01)' ) )
check( 'Mauritius: placeholder park never shown', not has( mu, 'Owner unknown' ) )
check( 'Mauritius: rides then parks', mu:find( '==Rides==', 1, true ) < mu:find( '==Parks==', 1, true ) )
check( 'Mauritius: country trimmed from location', has( mu, '[[Casela]] · Cascavelle · Opened Y(2015-01-01)' ) )
check( 'Mauritius: travelling label', has( mu, 'Travelling (Joe Showman)' ) )
check( 'Mauritius: placeholder photo', has( mu, 'cp-country__entry-photo t-photo-placeholder' ) )
check( 'Mauritius: listed park is not a gap', not has( mu, 'Casela has no article' ) )
check( 'Mauritius: wikilinked missing park is a gap', has( mu, 'Port Louis Fun Fair has no article' ) )
check( 'Mauritius: plural photo gap', has( mu, 'Five articles have no photograph' ) )
check( 'Mauritius: plural date gap', has( mu, 'Two articles have no opening date' ) )
check( 'Mauritius: plural gap has no action', has( mu, 'Two articles have no opening date' ) and not has( mu, 'opening date</div><div class="cp-country__gap-why">[[' ) )
check( 'Mauritius: park has no dimensions gap', not has( mu, 'Casela Nature Parks has no dimensions' ) )
check( 'Mauritius: dimensions gap plural', has( mu, 'Three articles have no dimensions' ) )

-- An uncertain opening is still a date (A9): shown as written, never a gap.
UNCERTAIN = true
CountryPage = fresh()
mu = CountryPage.render_page_v2( frame_for{ Country = 'Mauritius' } )
UNCERTAIN = nil
check( 'Mauritius: an uncertain opening shows as written', has( mu, 'Opened 1989 or earlier' ) )
check( 'Mauritius: and is not counted as missing', not has( mu, 'Two articles have no opening date' ) )
check( 'Mauritius: nor told it has none', not has( mu:match( 'Pirate Ship.-</div></div>' ) or '', 'No opening date' ) )

-- And so is a vague planned one, once Opening has its bounds.
PLANNED = true
CountryPage = fresh()
mu = CountryPage.render_page_v2( frame_for{ Country = 'Mauritius' } )
PLANNED = nil
check( 'Mauritius: a vague planned opening shows as written', has( mu, 'Opening Late 2028' ) )
check( 'Mauritius: and is not a missing date', not has( mu, 'Two articles have no opening date' ) )
for _, c in ipairs( CALLS ) do
	if c[ 2 ]:find( 'Opening_', 1, true ) and not c[ 2 ]:find( 'Opening__precision', 1, true ) then check( 'Opening bounds are not asked for yet', false ) end
end

-- ── Records need two candidates ───────────────────────────────────────────
CARGO = function( tbl, fields )
	if fields == 'Status=Value' then return { { Value = 'operating' } } end
	if tbl == 'Roller_Coasters' and fields:find( 'Height = Raw', 1, true ) then
		return {
			{ Page = 'A', Name = 'A', Status = 'operating', Units = 'metric', Raw = '50', Value = '50' },
			{ Page = 'B', Name = 'B', Status = 'operating', Units = 'metric', Raw = '40', Value = '40' },
		}
	end
	if tbl == 'Roller_Coasters' and fields:find( 'Track_Inversions = Raw', 1, true ) then
		return { { Page = 'A', Name = 'A', Status = 'operating', Units = '', Raw = '1', Value = '1' } }
	end
	return {}
end
CountryPage = fresh()
local rec = CountryPage.records_section( frame_for{ Country = 'Germany' } )
check( 'Records: tallest kept with two candidates', has( rec, 'Tallest' ) )
check( 'Records: inversions dropped with one', not has( rec, 'Most inversions' ) )
check( 'Records: tallest card shows the leader', has( rec, '[[A|A]]' ) and not has( rec, '[[B|B]]' ) )
check( 'Records: record name links to the ranking', has( rec, '<div class="cp-rank__record"><span class="plainlinks">[//coasterpedia.net/wiki/Coasters?country=Germany&loc=current&sort=height-desc&status=operating Tallest]</span></div>' ) )
check( 'Records: no separate ranking line', not has( rec, 'Full ranking' ) )
check( 'Records: portal card with the type class', has( rec, 'cp-rank__card cp-rank__card--coaster' ) and has( rec, 'cp-rank__rule' ) )
check( 'Records: portal stylesheet loaded', has( rec, '<templatestyles src="Module:RankingsPortal/styles.css"/>' ) )
check( 'Records: control sits above its panels, not in a heading slot', not has( rec, '[SLOTTED]' ) )
check( 'Records: card without a photo holds a placeholder', has( rec, 'cp-rank__photo cp-rank__photo--empty t-photo-placeholder' ) )
check( 'Records: stack is record, figure, holder',
	rec:find( 'cp-rank__record', 1, true ) < rec:find( 'cp-rank__value', 1, true )
	and rec:find( 'cp-rank__value', 1, true ) < rec:find( 'cp-rank__holder', 1, true ) )
local imageCall
for _, c in ipairs( CALLS ) do if c[ 2 ]:find( 'Height = Raw', 1, true ) then imageCall = c end end
check( 'Records: query asks for Image', imageCall and imageCall[ 2 ]:find( 'Image = Image', 1, true ) )

-- ── A record leader's photo reaches its card ──────────────────────────────
CARGO = function( tbl, fields )
	if fields == 'Status=Value' then return { { Value = 'operating' } } end
	if tbl == 'Roller_Coasters' and fields:find( 'Height = Raw', 1, true ) then
		return {
			{ Page = 'A', Name = 'A', Status = 'operating', Units = 'metric', Raw = '50', Value = '50', Image = 'A 1.jpg', Park = '[[Park A]]' },
			{ Page = 'B', Name = 'B', Status = 'operating', Units = 'metric', Raw = '40', Value = '40' },
		}
	end
	if tbl == '_pageData' then return { { PageTitle = 'A 1.jpg', PageName = 'File:A 1.jpg' } } end
	return {}
end
CountryPage = fresh()
rec = CountryPage.records_section( frame_for{ Country = 'Germany' } )
check( 'Records: leader photo rendered', has( rec, '<div class="cp-rank__photo">[[File:A 1.jpg|link=A|alt=|class=cp-rank__img|300x300px]]</div>' ) )
check( 'Records: park under the holder', has( rec, '<div class="cp-rank__meta">[[Park A]]</div>' ) )
local pageData = 0
for _, c in ipairs( CALLS ) do if c[ 1 ] == '_pageData' then pageData = pageData + 1 end end
check( 'Records: one photo lookup for the whole section', pageData == 1 )

-- ── Two records held by one leader are two cards ──────────────────────────
local function sweep_scenario( measures )
	CARGO = function( tbl, fields )
		if fields == 'Status=Value' then return { { Value = 'operating' } } end
		if tbl == 'Roller_Coasters' then
			for i, m in ipairs( measures ) do
				if fields:find( m .. ' = Raw', 1, true ) then
					-- A different figure per measure, so a row showing another record's value shows.
					local v = tostring( 50 + i * 11 )
					return {
						{ Page = 'A', Name = 'A', Status = 'operating', Units = 'metric', Raw = v, Value = v, Image = 'A 1.jpg' },
						{ Page = 'B', Name = 'B', Status = 'operating', Units = 'metric', Raw = '40', Value = '40' },
					}
				end
			end
		end
		if tbl == '_pageData' then return { { PageTitle = 'A 1.jpg', PageName = 'File:A 1.jpg' } } end
		return {}
	end
	CountryPage = fresh()
	local out = CountryPage.records_section( frame_for{ Country = 'Germany' } )
	return out:match( '%[TAB Roller coasters%](.-)%[TAB' ) or out
end
local coasterTab = sweep_scenario{ 'Height', 'Speed' }
local _, cards = coasterTab:gsub( 'cp%-rank__card cp', '' )
check( 'Records: two records below the hero floor are two cards', cards == 2 and not has( coasterTab, 'cp-rank__hero' ) )
check( 'Records: each record keeps its ranking', has( coasterTab, 'sort=height-desc' ) and has( coasterTab, 'sort=speed-desc' ) )

-- ── Three records held by one leader are the hero ─────────────────────────
coasterTab = sweep_scenario{ 'Height', 'Speed', 'Tallest_Drop' }
local _, heroPhotos = coasterTab:gsub( 'cp%-rank__photo', '' )
check( 'Hero: one card for the sweep', has( coasterTab, 'cp-rank__hero cp-rank__card--coaster' ) and not has( coasterTab, 'cp-rank__card cp' ) )
check( 'Hero: one photo', heroPhotos == 1 )
check( 'Hero: a row per record', select( 2, coasterTab:gsub( 'cp%-rank__hero%-row', '' ) ) == 3 )
check( 'Hero: each row shows its own record\'s figure', has( coasterTab, '61' ) and has( coasterTab, '72' ) and has( coasterTab, '83' ) )
check( 'Hero: says it holds all of them', has( coasterTab, 'Holds every roller coaster record here.' ) )
check( 'Hero: record rows link the ranking', has( coasterTab, 'sort=tallest_drop-desc&status=operating Biggest drop]' ) or has( coasterTab, 'sort=tallest_drop-desc' ) )

-- ── Level at the top is a joint record ────────────────────────────────────
local function tie_scenario( heightRows, inversionRows )
	CARGO = function( tbl, fields )
		if fields == 'Status=Value' then return { { Value = 'operating' } } end
		if tbl == 'Roller_Coasters' and fields:find( 'Height = Raw', 1, true ) then return heightRows end
		if tbl == 'Roller_Coasters' and fields:find( 'Track_Inversions = Raw', 1, true ) then return inversionRows or {} end
		return {}
	end
	CountryPage = fresh()
	local out = CountryPage.records_section( frame_for{ Country = 'Germany' } )
	return out:match( '%[TAB Roller coasters%](.-)%[TAB' ) or out
end
local function row( page, v ) return { Page = page, Name = page, Status = 'operating', Units = 'metric', Raw = v, Value = v } end

local tie = tie_scenario( { row( 'Silver Star', '73' ), row( 'Kärnan', '73.02' ), row( 'Other', '60' ) } )
check( 'Ties: both holders on one card', has( tie, '<div class="cp-rank__holder">[[Silver Star|Silver Star]] and [[Kärnan|Kärnan]]</div>' ) )
check( 'Ties: the beaten one is not named', not has( tie, '[[Other|Other]]' ) )

-- A joint record stays a card even when it would make up the hero's three.
CARGO = function( tbl, fields )
	if fields == 'Status=Value' then return { { Value = 'operating' } } end
	if tbl == 'Roller_Coasters' and fields:find( 'Height = Raw', 1, true ) then
		return { row( 'Silver Star', '73' ), row( 'Kärnan', '73' ), row( 'Other', '60' ) }
	end
	if tbl == 'Roller_Coasters' and ( fields:find( 'Speed = Raw', 1, true ) or fields:find( 'Tallest_Drop = Raw', 1, true ) ) then
		return { row( 'Silver Star', '67' ), row( 'Other', '50' ) }
	end
	return {}
end
CountryPage = fresh()
local same = CountryPage.records_section( frame_for{ Country = 'Germany' } )
same = same:match( '%[TAB Roller coasters%](.-)%[TAB' ) or same
check( 'Joint: not folded into a hero', not has( same, 'cp-rank__hero' ) )
check( 'Joint: co-holder still named', has( same, 'and [[Kärnan|Kärnan]]' ) )

local alone = tie_scenario( { row( 'Silver Star', '73' ), row( 'Kärnan', '70' ) } )
check( 'Ties: a clear leader names one holder', not has( alone, '[[Kärnan|Kärnan]]' ) )

local wide = tie_scenario( { row( 'A', '73' ), row( 'B', '73' ), row( 'C', '73' ), row( 'D', '73' ) } )
check( 'Ties: capped at three holders, then others', has( wide, '[[A|A]], [[B|B]], [[C|C]] and <span class="plainlinks">[' ) and has( wide, ' others]</span>' ) and not has( wide, '[[D|D]]' ) )

local three = tie_scenario( { row( 'A', '73' ), row( 'B', '73' ), row( 'C', '73' ), row( 'D', '60' ) } )
check( 'Ties: exactly three is no others', not has( three, 'others' ) )

local flat = tie_scenario( { row( 'A', '73' ), row( 'B', '60' ) }, { row( 'A', '1' ), row( 'B', '1' ) } )
check( 'Ties: level with nothing beneath is no record', not has( flat, 'inversions' ) )

-- ── USA: states index, national records, on the road ──────────────────────
local function height_rows()
	return {
		{ Page = 'A', Name = 'A', Status = 'operating', Units = 'imperial', Raw = '420', Value = '128' },
		{ Page = 'B', Name = 'B', Status = 'operating', Units = 'imperial', Raw = '300', Value = '91' },
	}
end
CARGO = function( tbl, fields, args )
	if fields == 'Status=Value' then return { { Value = 'operating' } } end
	if fields:find( '^Status=Value, COUNT' ) then return { { Value = 'operating', N = '30' } } end
	if fields:find( '^State=Value' ) then
		if tbl == 'Roller_Coasters' then return { { Value = 'Georgia', N = '34' }, { Value = 'Ohio', N = '114' } } end
		if tbl == 'Amusement_Parks' then return { { Value = 'Ohio', N = '49' } } end
		return {}
	end
	if tbl == 'Roller_Coasters' and fields:find( 'Height = Raw', 1, true ) then return height_rows() end
	return {}
end
local soonOpts
OPENING_SOON = function( _, opts )
	if opts.when ~= 'future' then return {} end
	soonOpts = opts
	return { { page = 'New Ride', name = 'New Ride', kind = 'ride', label = 'Ride', park = '[[Some Park]]',
		date = '2027-01-01', precision = '3' } }
end
CountryPage = fresh()
local usa = CountryPage.render_page_v2( frame_for{ Country = 'USA' } )
OPENING_SOON = nil
-- Parsoid ends a heading's section at any wrapper round it, splitting the section.
check( 'Headings: never wrapped in HTML', not has( usa, 'cp-country__head"' ) and not has( usa, '<SLOT/>' ) )
check( 'USA: one row for each state', select( 2, usa:gsub( 'data%-coaster="', '' ) ) == 2 )
check( 'USA: back to the countries index', has( usa, '[[Coasterpedia:Countries|All countries]]' ) )
check( 'USA: atlas map on the lower 48, not the country map', not has( usa, '<MAP/>' )
	and has( usa, '<div class="cp-country__atlas"><div class="cpAtlasMap" data-status="operating" data-bounds="24.4,-124.8,49.4,-66.9"></div></div>' ) )
check( 'USA: map between the counts and the states', usa:find( 'cpAtlasMap', 1, true ) > usa:find( 'cp-country__counts', 1, true )
	and usa:find( 'cpAtlasMap', 1, true ) < usa:find( '==States and territories==', 1, true ) )
check( 'USA: states section, one list, no switcher', has( usa, '\n==States and territories==\n<div class="cp-country__index">' )
	and not has( usa, '[TAB A–Z]' ) and not has( usa, '[TAB By size]' ) )
check( 'USA: headers carry sort keys', has( usa, '<span data-sort="name">State</span>' ) and has( usa, '<span data-sort="coaster">' ) and has( usa, '<span data-sort="park">' ) )
check( 'USA: rows carry their counts', has( usa, 'data-coaster="114" data-ride="0" data-slide="0" data-park="49"' ) )
check( 'USA: sort gadget gate category', has( usa, '[[Category:Pages with a place filter]]' ) )
check( 'USA: Georgia links to the state page', has( usa, '[[Georgia (state)|Georgia]]' ) )
check( 'USA: Georgia gets the state flag', has( usa, '<span class="cp-country__place-flag">[[File:Georgia (state).svg|20x14px|link=|alt=]]</span>[[Georgia (state)|Georgia]]' ) )
check( 'USA: Ohio flag', has( usa, '[[File:Ohio.svg|20x14px|link=|alt=]]' ) )
check( 'USA: rendered A–Z', usa:find( 'Georgia (state)', 1, true ) < usa:find( '[[Ohio', 1, true ) )
check( 'USA: empty counts are dashes', has( usa, 'cp-country__num--none' ) )
check( 'USA: national records, with their holder', usa:find( '[[A|A]]', usa:find( '==National records==', 1, true ) or #usa, true ) ~= nil )
local usaSoon = usa:find( '\n==Opening soon==\n', 1, true ) or 0
check( 'USA: opening soon sits between the records and the travelling rides',
	usaSoon > usa:find( '==National records==', 1, true ) and usaSoon < usa:find( '==Traveling==', 1, true ) )
check( 'USA: opening soon lists a ride at the precision it has',
	usa:find( 'coming-date-full">Y(2027-01-01)</span>', usaSoon, true ) ~= nil and usa:find( '[[New Ride|New Ride]]', usaSoon, true ) ~= nil )
check( 'USA: opening soon asks for future openings, soonest first',
	soonOpts ~= nil and soonOpts.event == 'opening' and soonOpts.when == 'future' and soonOpts.order == 'asc' )
check( 'USA: no parks section', not has( usa, '==Biggest parks==' ) )
check( 'USA: travelling ranking link', has( usa, 'loc=current&sort=height-desc&status=operating&travelling=1' ) )
check( 'USA: all travelling coasters link', has( usa, '/wiki/Coasters?country=USA&loc=current&travelling=1 All 30 travelling roller coasters]' ) )
check( 'USA: travelling rides tab without records keeps its link', has( usa, '/wiki/Rides?country=USA&loc=current&travelling=1 All 30 travelling rides]' ) )

-- ── Opening soon: overdue, dated, undated; ten open, the rest folded ──────
local asked
local function upcoming_with( overdue, future, undated )
	asked = {}
	local given = { overdue = overdue, future = future, undated = undated }
	OPENING_SOON = function( _, opts )
		asked[ opts.when ] = opts
		local rows = {}
		for i = 1, given[ opts.when ] or 0 do
			rows[ i ] = { page = opts.when .. ' ' .. i, name = opts.when .. ' ' .. i, kind = 'ride', label = 'Ride',
				date = opts.when == 'overdue' and '2026-01-01' or opts.when == 'future' and '2027-01-01' or '',
				precision = opts.when ~= 'undated' and '3' or '' }
		end
		return rows
	end
	local out = CountryPage.upcoming_section( frame_for{ Country = 'USA' } )
	OPENING_SOON = nil
	return out
end
local function pos( s, needle ) return s:find( needle, 1, true ) or 0 end

check( 'Opening soon: nothing to show, no section', upcoming_with( 0, 0, 0 ) == '' )
check( 'Opening soon: undated alone still shows', has( upcoming_with( 0, 0, 1 ), '[[undated 1|' ) )

local ten, mixed = upcoming_with( 1, 8, 1 ), upcoming_with( 2, 9, 3 )
check( 'Opening soon: ten rows need no button', has( ten, '[[undated 1|' ) and not has( ten, 'mw-collapsible' ) )
check( 'Opening soon: overdue, then dated, then undated', pos( mixed, '[[overdue 2|' ) > 0
	and pos( mixed, '[[overdue 2|' ) < pos( mixed, '[[future 1|' ) and pos( mixed, '[[future 9|' ) < pos( mixed, '[[undated 1|' ) )
local fold = pos( mixed, 'class="cp-country__tail mw-collapsible mw-collapsed"' )
check( 'Opening soon: the eleventh row on is folded', fold > pos( mixed, '[[future 8|' ) and fold < pos( mixed, '[[future 9|' ) )
check( 'Opening soon: the button counts every row', has( mixed, 'data-expandtext="Show all 14 openings"' ) )
check( 'Opening soon: an overdue row says when it was due', has( mixed, 'coming-date-full">Was due Y(2026-01-01)</span>' )
	and has( mixed, 'coming-date-secondary">Was due</span><span class="cp-country__coming-date-primary">Y(2026-01-01)</span>' ) )
check( 'Opening soon: a dated row does not', has( mixed, 'coming-date-full">Y(2027-01-01)</span>' ) )
check( 'Opening soon: an undated row says so, and formats no date', has( mixed, 'coming-date-full">No date</span>' )
	and not has( mixed, '()' ) )
check( 'Opening soon: overdue and undated are under construction only',
	asked.overdue.statuses[ 1 ] == 'under construction' and #asked.overdue.statuses == 1
	and asked.undated.statuses[ 1 ] == 'under construction' and #asked.undated.statuses == 1 and asked.future.statuses == nil )
check( 'Opening soon: overdue rows are never folded into a park', not asked.overdue.collapseIntoPark and asked.future.collapseIntoPark )
check( 'Opening soon: asks for every row, not one page of them', asked.future.limit == nil and asked.future.fetch >= 100 )

-- "Late 2028" and "2026 or later", once the tables store their bounds.
do
	local given = {
		overdue = { '2026-39', '2026-09-01' }, future = { '2028-39', '2028-09-01' }, openEnded = { '[2026..]', '2026-01-01' },
	}
	local opts = {}
	OPENING_SOON = function( _, o )
		opts[ o.when ] = o
		local g = given[ o.when ]
		return g and { { page = o.when, name = o.when, kind = 'slide', label = 'Water slide', edtf = g[ 1 ], date = g[ 2 ], precision = '3' } } or {}
	end
	local vague = CountryPage.upcoming_section( frame_for{ Country = 'Germany' } )
	OPENING_SOON = nil
	check( 'Opening soon: a vague date reads as written', has( vague, 'coming-date-full">Late 2028</span>' )
		and has( vague, 'coming-date-full">2026 or later</span>' ) and has( vague, 'coming-date-full">Was due Late 2026</span>' ) )
	check( 'Opening soon: and stacks with its year large', has( vague,
		'coming-date-secondary">Late</span><span class="cp-country__coming-date-primary">2028</span>' ) and has( vague,
		'coming-date-primary">2026</span><span class="cp-country__coming-date-secondary">or later</span>' ) )
	check( 'Opening soon: one with no end comes after the dated ones', pos( vague, '[[openEnded|' ) > pos( vague, '[[future|' ) )
	check( 'Opening soon: and only while under construction', opts.openEnded.statuses[ 1 ] == 'under construction' )
end

-- ── A state page leaves manufacturers to its country ──────────────────────
CountryPage = fresh()
check( 'State: no manufacturers', CountryPage.manufacturers_section( frame_for{ Country = 'USA', State = 'Ohio' } ) == '' )
CountryPage = fresh()
local ohio = CountryPage.render_page_v2( frame_for{ Country = 'USA', State = 'Ohio' } )
check( 'State: back to the USA, not the countries index', has( ohio, '<div class="cp-country__back">← [[USA|United States]]</div>' ) and not has( ohio, 'Coasterpedia:Countries' ) )

-- ── Ships: stored as parks, never called parks ────────────────────────────
CARGO = function( tbl, fields )
	if fields:find( 'COUNT', 1, true ) and fields:find( 'Status', 1, true ) then
		if tbl == 'Water_Slides' then return { { Value = 'operating', N = '29' }, { Value = 'defunct', N = '2' } } end
		if tbl == 'Amusement_Parks' then return { { Value = 'operating', N = '22' } } end
		return {}
	end
	return {}
end
CountryPage = fresh()
local ships = CountryPage.render_page_v2( frame_for{ Country = 'Ship' } )
check( 'Ships: full layout', has( ships, 'cp-country__counts' ) )
check( 'Ships: tile says ships', has( ships, ' Ships]' ) and not has( ships, ' Parks]' ) )
check( 'Ships: tile still links to the parks browser', has( ships, '/wiki/Parks?country=Ship' ) )
check( 'Ships: no map', not has( ships, '<MAP/>' ) )
local parkWhere = PARK_TALLY_SCOPE and PARK_TALLY_SCOPE:where( 'Water_Slides' ) or ''
check( 'Ships: cards count operating attractions only',
	has( parkWhere, '"operating"' ) and has( parkWhere, '"in production"' ) and not has( parkWhere, 'defunct' ) and has( parkWhere, 'Ship' ) )
check( 'Ships: ship flag', has( ships, '<indicator name="flag">[[File:Ship.svg|32px|link=|alt=]]</indicator>' ) )
-- The browser URL keeps /wiki/Parks; the words never say it.
check( 'Ships: never says parks', not has( ships, 'parks' ) and not has( ships, ' Parks' ) )

-- ── Countries ─────────────────────────────────────────────────────────────
CARGO = function( tbl, fields )
	if fields:find( '^Country=Value' ) and tbl == 'Rides' then
		return {
			{ Value = 'USA', N = '4386' }, { Value = 'ship', N = '3' }, { Value = 'Germany', N = '861' },
			{ Value = 'Russia', N = '90' }, { Value = 'Turkey', N = '37' },
			{ Value = 'Czech Republic', N = '11' }, { Value = 'Narnia', N = '1' },
		}
	end
	return {}
end
CountryPage = fresh()
local countries = CountryPage.countries_page( frame_for{} )
-- Each continent says how many countries it has. "ship" is a seventh Country value, and isn't one.
local counted = 0
for n in countries:gmatch( 'cp%-country__group%-count">(%d+) countr' ) do counted = counted + tonumber( n ) end
check( 'Countries: counts countries, not ships', counted == 6 and has( countries, 'Narnia' ), counted )
-- 2026-12-06: a module writes these pages, so they carry the Special-page
-- header marker and say what to edit instead.
check( 'Module page: country marker', has( usa, 'cp-country cp-module-page' ) )
check( 'Module page: country source line', has( usa, 'Counted from attraction and park articles. Edit one to change a number.' ) )
check( 'Module page: index marker and source line', has( countries, 'cp-module-page' ) and has( countries, 'Edit one to change a number.' ) )
check( 'Countries: abbreviation named, page kept', has( countries, '[[USA|United States]]' ) )
check( 'Countries: ship capitalised to its page', has( countries, '[[Ship|Cruise ships]]' ) )
check( 'Countries: flag before the name', has( countries, '<span class="cp-country__place-flag">[[File:USA.svg|20x14px|link=|alt=]]</span>[[USA|United States]]' ) )
check( 'Countries: ship flag', has( countries, '[[File:Ship.svg|20x14px|link=|alt=]]' ) )
local az = countries:find( '[TAB One list]', 1, true ) or 0
check( 'Countries: no By size panel', not has( countries, '[TAB By size]' ) and not has( countries, '[TAB A–Z]' ) )
check( 'Countries: one list sorts by name', countries:find( 'Cruise ships', az, true ) < countries:find( 'United States', az, true ) )

-- By continent: the default panel, continents largest first, then ships, then
-- anything no list holds. Totals here: North America 4386, Europe 962 (Germany,
-- Russia, Czech Republic), Asia 37 (Turkey).
local byCont = countries:find( '[TAB By continent]', 1, true )
check( 'Countries: by continent is the first panel', byCont ~= nil and byCont < az )
local cont = byCont and countries:sub( byCont, az - 1 ) or ''
local function at( needle ) return cont:find( needle, 1, true ) or math.huge end
local function group( label ) return at( 'group-label">' .. label .. '<' ) end
check( 'Countries: continents largest first',
	group( 'North America' ) < group( 'Europe' ) and group( 'Europe' ) < group( 'Asia' ) )
check( 'Countries: ships then elsewhere, after every continent',
	group( 'Asia' ) < group( 'At sea' ) and group( 'At sea' ) < group( 'Elsewhere' ) )
check( 'Countries: no empty continent', not has( cont, '>Africa' ) and not has( cont, '>Oceania' ) )
check( 'Countries: count beside the heading', has( cont, 'Europe</span><span class="cp-country__group-count">3 countries</span>' ) )
check( 'Countries: one country, singular', has( cont, 'Asia</span><span class="cp-country__group-count">1 country</span>' ) )
check( 'Countries: ships uncounted', has( cont, 'At sea</span></div>' ) )
check( 'Countries: group keyed for the filter', has( cont, 'class="cp-country__group" data-continent="europe"' ) )

-- The filter: an empty bar the gadget fills, the switcher slotted into it, the
-- gate category, and every row in every panel keyed by continent.
local bar = countries:find( 'cp-placefilter', 1, true ) or math.huge
check( 'Countries: filter bar above the panels', bar < byCont )
check( 'Countries: switcher slotted into the bar', has( countries, '<SLOT/></div></div>' ) and has( countries, '[SLOTTED]' ) )
check( 'Countries: gadget gate category', has( countries, '[[Category:Pages with a place filter]]' ) )
local _, keyed = countries:sub( az ):gsub( 'class="cp%-country__place" data%-continent="', '' )
check( 'Countries: one-list rows keyed (7)', keyed == 7 )
local _, cats = countries:gsub( 'Category:Pages with a place filter', '' )
check( 'Countries: gate category once', cats == 1 )
check( 'Countries: ship row keyed to sea', has( countries, 'data-continent="sea"' ) )
local _, russias = cont:gsub( '%[%[Russia|Russia%]%]', '' )
check( 'Countries: transcontinental listed once', russias == 1 )
check( 'Countries: Russia under Europe', at( '[[Russia|' ) > group( 'Europe' ) and at( '[[Russia|' ) < group( 'Asia' ) )
check( 'Countries: Turkey under Asia', at( '[[Turkey|' ) > group( 'Asia' ) and at( '[[Turkey|' ) < group( 'At sea' ) )
check( 'Countries: infobox spelling placed', at( '[[Czech Republic|' ) > group( 'Europe' ) and at( '[[Czech Republic|' ) < group( 'Asia' ) )
check( 'Countries: unknown value kept, under Elsewhere', at( '[[Narnia|' ) > group( 'Elsewhere' ) )

check( 'Countries: six countries, no head cards', not has( countries, 'cp-country__leaders' ) )
check( 'Countries: map section, then the list', ( countries:find( '==Map==', 1, true ) or 1e9 ) < ( countries:find( '==All countries==', 1, true ) or 0 ) )
check( 'Countries: map opens on the world', has( countries, 'cp-country__atlas--world' ) and not has( countries, 'data-bounds' ) )
check( 'USA: map opens on the lower 48', has( usa, 'data-bounds="24.4,-124.8,49.4,-66.9"' ) and not has( usa, 'cp-country__atlas--world' ) )

-- ── Countries head: eight cards once there are more than eight ───────────
-- Parkland has the second-biggest total but only 5 attractions, so ranking by
-- total would put it on a card; by attractions it is ninth and off. Tinyland
-- and ships make up the rest. 1000 of the 1110 attractions sit on the cards.
CARGO = function( tbl, fields )
	if not fields:find( '^Country=Value' ) then return {} end
	if tbl == 'Rides' then
		return {
			{ Value = 'USA', N = '600' }, { Value = 'UK', N = '200' }, { Value = 'Germany', N = '60' },
			{ Value = 'France', N = '50' }, { Value = 'Japan', N = '40' }, { Value = 'China', N = '30' },
			{ Value = 'Spain', N = '12' }, { Value = 'Italy', N = '8' }, { Value = 'Parkland', N = '5' },
			{ Value = 'Tinyland', N = '1' }, { Value = 'ship', N = '104' },
		}
	end
	if tbl == 'Amusement_Parks' then
		return { { Value = 'USA', N = '70' }, { Value = 'Parkland', N = '400' }, { Value = 'Italy', N = '1' } }
	end
	return {}
end
CountryPage = fresh()
local head = CountryPage.countries_page( frame_for{} )
local lead = head:sub( 1, ( head:find( '==All countries==', 1, true ) or #head ) )
local _, cards = lead:gsub( 'class="cp%-country__leader"', '' )
check( 'Head: eight cards', cards == 8 )
check( 'Head: share of attractions, ships in the whole', has( lead, 'Eight countries hold 90% of the attractions.' ) )
check( 'Head: ranked by attractions', lead:find( '[[USA|', 1, true ) < lead:find( '[[UK|', 1, true )
	and lead:find( '[[Spain|', 1, true ) < lead:find( '[[Italy|', 1, true ) )
check( 'Head: a big total is not a big card', not has( lead, 'Parkland' ) )
check( 'Head: ships are not a country', not has( lead, 'Cruise ships' ) )
check( 'Head: flag, then the linked name', has( lead, '<span class="cp-country__leader-flag">[[File:USA.svg|32x22px|link=|alt=]]</span>[[USA|United States]]' ) )
check( 'Head: number and word', has( lead, '<span class="cp-country__tile-n">600</span><span class="cp-country__tile-label">attractions</span>' ) )
check( 'Head: parks as the detail', has( lead, 'and 70 parks' ) )
check( 'Head: one park, singular', has( lead, 'and 1 park<' ) )
check( 'Head: no parks, no detail line', select( 2, lead:gsub( 'cp%-country__leader%-detail', '' ) ) == 2 )
check( 'Head: the index follows under its own heading', has( head, '==All countries==\n<div class="cp-placefilter"' ) )

print( failures == 0 and '\nALL PASS' or ( '\n' .. failures .. ' FAILED' ) )
os.exit( failures == 0 and 0 or 1 )
