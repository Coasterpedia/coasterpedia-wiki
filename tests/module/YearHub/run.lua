-- Offline checks for Module:YearHub and the pieces it adds to Provenance
-- (movedByYear) and OnThisDay (byYear).
--
--   cd Modules/YearHub-harness && lua5.4 run.lua
--
-- The modules load straight from Modules/, so this cannot drift from what gets
-- deployed. counts.lua is real per-year data from 2026-09-24; the 24 September
-- rows below are the real events for that day, trimmed to what the SELECT asks.

require('env')
-- Module:A or an/words is not mirrored; empty exception lists are enough for
-- 'a steel', 'an Intamin'.
-- A or an reaches for mw.ustring; byte patterns do for these ASCII names.
for _, f in ipairs({ 'gsub', 'find', 'match', 'sub', 'gmatch' }) do
	mw.ustring[f] = mw.ustring[f] or string[f]
end
mw.loadData = function(name)
	if name == 'Module:A or an/words' then
		return { vNums = {}, cvAcronyms = {}, vvAcronyms = {}, vcWords = {}, vvWords = {}, cvWordsUS = {}, cvWords = {} }
	end
	return require(name)
end
local here = '../'
for name, file in pairs{
	['Module:Scope'] = 'Scope.lua', ['Module:CargoUtils'] = 'CargoUtils.lua',
	['Module:SchemaState'] = 'SchemaState.lua', ['Module:FuzzyDate'] = 'FuzzyDate.lua', ['Module:Travelling'] = 'Travelling.lua', ['Module:ProductSchema'] = 'ProductSchema.lua',
	['Module:Records'] = 'Records.lua', ['Module:Status'] = 'Status.lua',
	['Module:RankingsFormat'] = 'RankingsFormat.lua', ['Module:Milestones'] = 'Milestones.lua',
	['Module:Provenance'] = 'Provenance.lua', ['Module:YearInReview'] = 'YearInReview.lua', ['Module:Share'] = 'Share.lua',
	['Module:Infobox/values'] = 'Infobox/values.lua', ['Module:TimeSeries'] = 'TimeSeries.lua',
	['Module:OnThisDay'] = 'OnThisDay.lua', ['Module:Tables'] = 'Tables.lua',
	['Module:List'] = 'List.lua', ['Module:A or an'] = 'A or an.lua',
	['Module:TableTools'] = 'TableTools.lua', ['Module:Arguments'] = 'Arguments.lua',
	['Module:YearHub'] = 'YearHub.lua', ['Module:Details'] = 'Details.lua',
	['Module:LeadImage'] = 'LeadImage.lua', ['Module:CoasterTracks'] = 'CoasterTracks.lua',
	['Module:Continents'] = 'Continents.lua', ['Module:Country handler'] = 'Country handler.lua',
} do package.preload[name] = function() return dofile(here .. file) end end

local pass, fail = 0, 0
local function ok(c, what) if c then pass = pass + 1 else fail = fail + 1; print('  FAIL: ' .. what) end end
local function eq(a, b, what) ok(a == b, what .. ' -- got ' .. tostring(a) .. ', want ' .. tostring(b)) end
local function has(s, needle, what) ok(s:find(needle, 1, true) ~= nil, what .. ' -- missing ' .. needle) end
local function hasnt(s, needle, what) ok(s:find(needle, 1, true) == nil, what .. ' -- found ' .. needle) end

--------------------------------------------------------------------------------
-- Fixtures
--------------------------------------------------------------------------------

local C = dofile('counts.lua')

local function row(page, t)
	t.PageTitle, t.Name = page, t.Name or page:gsub(' %(.*%)$', '')
	t.Image, t.State, t.Location = '', t.State or '', t.Location or ''
	return t
end

--- 24 September, by `table:event`.
local DAY = {
	['Roller_Coasters:closed'] = {
		row('Looping Thunder', { Park = '[[Oaks Amusement Park]]', Location = 'Portland, Oregon', State = 'Oregon',
			Country = 'USA', SortDate = '2017-09-24', Prec = '1', OpenedOn = '1996-05-25',
			X_Category1 = 'Steel', X_Manufacturer = '[[Pinfari]]' }),
	},
	['Roller_Coasters:opened'] = {},
	['Rides:opened'] = {
		row('Doomsday Destroyer', { Park = '[[Warner Bros. Movie World]]', Location = 'Gold Coast, Queensland',
			State = 'Queensland', Country = 'Australia', SortDate = '2016-09-24', Prec = '1',
			X_Category1 = 'Ranger', X_Manufacturer = '[[Intamin]]' }),
	},
	['Rides:closed'] = {},
	['Amusement_Parks:opened'] = {
		row('Hefei Sunac Land', { Location = 'Baohe, Hefei, Anhui', Country = 'China',
			SortDate = '2016-09-24', Prec = '1' }),
	},
	['Amusement_Parks:closed'] = {
		row('PokéPark (Taiwan)', { Name = 'PokéPark', Location = 'Taipei', Country = 'Taiwan',
			SortDate = '2006-09-24', Prec = '1', OpenedOn = '2006-06-23' }),
		row('Fukuoka Joypolis', { Location = 'Fukuoka', Country = 'Japan',
			SortDate = '2001-09-24', Prec = '1', OpenedOn = '1996-04-20' }),
	},
}
-- Hefei Sunac Land's four coasters and Fukuoka Joypolis's five rides share
-- their park's day, so they fold into its line.
for _, name in ipairs({ 'Battle of Jungle King', 'Crazy Jars', 'Soaring with Dragon', 'Worm Coaster (Hefei Sunac Land)' }) do
	table.insert(DAY['Roller_Coasters:opened'], row(name, { Park = '[[Hefei Sunac Land]]',
		Location = 'Baohe, Hefei, Anhui', Country = 'China', SortDate = '2016-09-24', Prec = '1' }))
end
for _, name in ipairs({ 'Aqua Nova (Fukuoka Joypolis)', 'Drift Cart (Fukuoka Joypolis)',
		'Fortune Museum (Fukuoka Joypolis)', 'Ghost Hunters II (Fukuoka Joypolis)', 'Wild River (Fukuoka Joypolis)' }) do
	table.insert(DAY['Rides:closed'], row(name, { Park = '[[Fukuoka Joypolis]]', Location = 'Fukuoka',
		Country = 'Japan', SortDate = '2001-09-24', Prec = '1', OpenedOn = '1996-04-20' }))
end

local PARK_DAYS = {
	opened = { ['Hefei Sunac Land'] = '2016-09-24', ['Warner Bros. Movie World'] = '1991-06-03',
		['Oaks Amusement Park'] = '1905-05-30' },
	closed = { ['Fukuoka Joypolis'] = '2001-09-24' },
}

local calls = { moved = {}, series = {} }
_G.CARGO_DRIVER = function(tables, fields, args)
	args = args or {}
	local where = args.where or ''
	-- YEAR(Opened_Earliest) where the table has bounds: the column is the stem.
	local col = fields:match('^YEAR%((%w+)[_%w]*%)=Period')
	if col and not tables:find(',', 1, true) then
		table.insert(calls.series, { table = tables, fields = fields, where = where })
		local src = ({ Opened = C.opened, Closed = C.closed, Opening = C.opening })[col][tables] or {}
		local out = {}
		for year, n in pairs(src) do table.insert(out, { Period = tostring(year), N = tostring(n) }) end
		return out
	end
	local joined = tables:match('^([%w_]+)=A,Roller_Coaster_Past_Locations=P$')
	if joined then
		table.insert(calls.moved, { table = joined, join = args.join, where = where })
		local out = {}
		for year, n in pairs(C.moved[joined] or {}) do table.insert(out, { Period = tostring(year), N = tostring(n) }) end
		return out
	end
	if fields:find('=SortDate', 1, true) and where:find('DAYOFMONTH', 1, true) then
		local event = fields:find('.Closed=SortDate', 1, true) and 'closed' or 'opened'
		return DAY[tables .. ':' .. event] or {}
	end
	if tables == 'Amusement_Parks' and fields:find('^_pageTitle=PageTitle') then
		local event = fields:find('Closed=SortDate', 1, true) and 'closed' or 'opened'
		local out = {}
		for title, date in pairs(PARK_DAYS[event]) do
			if where:find("'" .. title .. "'", 1, true) then
				table.insert(out, { PageTitle = title, SortDate = date, Prec = '1' })
			end
		end
		return out
	end
	return {}
end

local titleChecks = 0
_G.TITLE_EXISTS = function() titleChecks = titleChecks + 1; return true end

local Scope = require('Module:Scope')
local Provenance = require('Module:Provenance')
local YearHub = require('Module:YearHub')

--------------------------------------------------------------------------------
-- Provenance.movedByYear
--------------------------------------------------------------------------------

print('Provenance.movedByYear')
local moved = Provenance.movedByYear(Scope.new())
eq(moved.Rides[2023], 119, 'rides moved in 2023')
eq(#calls.moved, 3, 'one query per attraction table')
eq(calls.moved[1].join, 'A._pageID = P._pageID', 'joined on the page ID, never the name')
has(calls.moved[1].where, 'A._pageNamespace = 0', 'namespace guard is qualified')
has(calls.moved[1].where, 'P._pageID IS NOT NULL', 'the outer join\'s empty rows are dropped')
-- A2026-10-18: a date counts in a year only when it certainly falls there.
has(calls.moved[1].where, 'A.Opened_EDTF NOT LIKE "%~%"', 'an approximate opening is in no year')
has(calls.moved[1].where, 'YEAR(A.Opened_Earliest) = YEAR(A.Opened_Latest)', 'and the whole range sits in one year')
ok(not pcall(Provenance.movedByYear, Scope.new({ country = 'UK' })), 'a scoped call refuses rather than miscounting')

--------------------------------------------------------------------------------
-- Model
--------------------------------------------------------------------------------

print('YearHub.model')
local m = YearHub.model({ year = 2026, month = 9, day = 24 })
do
	local opened, opening
	for _, q in ipairs(calls.series) do
		if q.table == 'Rides' and q.fields:find('Opened_Earliest', 1, true) then opened = q end
		if q.table == 'Rides' and q.fields:find('YEAR(Opening)', 1, true) then opening = q end
	end
	ok(opened ~= nil, 'openings are counted by their bounds')
	has(opened and opened.where or '', 'Opened_EDTF NOT LIKE "%?%"', 'an uncertain "1993?" is in no year')
	ok(opening ~= nil, 'Opening, with no bounds, is still counted by its year')
	has(opening and opening.where or '', 'Opening IS NOT NULL', 'from the Date column')
end
local c23 = m.cells[2023]
eq(c23.coasters.new, 73, '2023 coasters new')
eq(c23.coasters.moved, 31, '2023 coasters moved')
eq(c23.rides.new, 134, '2023 rides new: the year page\'s tile')
eq(c23.rides.moved, 119, '2023 rides moved: the year page\'s tile')
eq(c23['water slides'].new, 141, '2023 water slides new')
eq(m.years[1], 2026, 'newest year is this year')
eq(m.cells[2027], nil, 'Opened dates after this year are not rows')
eq(m.announced.coasters, 30, 'coasters announced for 2027')
eq(m.announced['water slides'], 9, 'water slides announced for 2027')
-- 1780 is a ride's Opened: a data issue, reported rather than built around.
eq(m.years[#m.years], 1780, 'oldest year, whatever the data says')

--------------------------------------------------------------------------------
-- Rendering
--------------------------------------------------------------------------------

print('YearHub.render')
local html = YearHub.render(m)
eq(titleChecks, 0, 'no existence checks: a missing page is a red link')

-- This year
has(html, '== 2026 so far ==', 'this year is a heading')
has(html, 'cp-yh__head cp-yh__head--first', 'every heading is wrapped, the first marked')
has(html, '[[2026|Everything in 2026]]', 'this year links its general page')
has(html, '[[2026 in coasters|New roller coasters]]', 'a tile links its type page, as the year page\'s do')
hasnt(html, 'cp-yh__lead', 'no lead paragraph: the tiles say it')
has(html, '[[2027 in coasters|30 coasters]]', 'announced counts link next year\'s pages')

-- No By day: the day pages and the main page's card show the day block.
hasnt(html, '== By day ==', 'no By day section')
hasnt(html, 'cp-otd', 'no day block')

-- Every year
has(html, '== Every year ==', 'every year is a heading')
has(html, '[[2023]]', 'a year links its general page')
has(html, '[[2023 in rides|134]]', 'a count links that year\'s type page')
has(html, '[[1842]]', 'the oldest coaster year has a row')
local open, shut = 0, 0
for attrs in html:gmatch('<details class="cp%-yh__decade"([^>]*)>') do
	if attrs:find('open', 1, true) then open = open + 1 else shut = shut + 1 end
end
eq(open, 2, 'the current and previous decade are open')
ok(shut >= 10, 'older decades are collapsed (' .. shut .. ')')
has(html, 'Before 1900', 'everything before 1900 is one group')
has(html, '[[2027]]<span class="cp-yh__sub">announced', 'next year is an announced row')
has(html, '>announced<', 'announced cells say so')

-- A new decade with nothing opened or closed in it yet still holds next year's
-- announced row: early January 2030, before any 2030 row exists.
local rollover = {}
for k, v in pairs(m) do rollover[k] = v end
rollover.today = { year = 2030, month = 1, day = 2 }
local rolled = YearHub.render(rollover)
has(rolled, '[[2031]]<span class="cp-yh__sub">announced', 'a decade with no rows yet keeps the announced row')
has(rolled, 'cp-yh__decade-label">2030s<', 'under its own decade')
has(html, '16&nbsp;moved · 29&nbsp;closed · 29&nbsp;due', 'a tile\'s detail is one line, what is still due included')
-- 2026 is 54 + 119 + 60 = 233 new; 2025 was 315; 29 + 22 + 8 are due.
has(html, 'cp-yh__figure-number">233<', 'the year\'s total is the display figure')
has(html, '82 short of 2025, with 59 still due.', 'one sentence on how it stands')
has(html, '>Nearly a quarter of all new attractions<', 'a tile says its share in words')
has(html, '>Half of all new attractions<', 'rides are half')
has(html, '[[2026|Everything in 2026]]</p>', 'the year page link sits under the figure, not beside the heading')
has(html, 'Peaked at 476 attractions opened in 2017.', 'the chart opens with its finding')
hasnt(html, 'Scroll back for earlier years', 'the chart foot is one sentence')
has(html, 'Moved and closed count all types together.', 'the note says what the last columns count')
has(html, '>Total new<', 'the total is headed as new')
has(html, '[[2023 in coasters|73]]<span class="cp-yh__num-word"> coasters</span>',
	'a number carries its word for the narrow layout')
has(html, '[[2027 in coasters|30]]<span class="cp-yh__num-word"> coasters</span>',
	'announced counts link next year\'s pages')
-- 2023: 73 + 134 + 141 new, 31 + 119 + 0 moved, 36 + 86 + 10 closed.
has(html, 'cp-yh__num cp-yh__num--total">348<', '2023 total new')
has(html, 'cp-yh__num">150<', '2023 moved, all types')
has(html, 'cp-yh__num">132<', '2023 closed, all types')
hasnt(html, 'cp-yh__decade-label">2020s<span', 'the decade label stands alone: the year row says so far')
hasnt(html, 'width:0.00%', 'no empty segments')
-- 2017: 95 + 235 + 146 = 476 new, the busiest year of all.
eq(m.maxNew, 476, 'one scale for every bar: the busiest year\'s new total')
has(html, 'cp-yh__bar-fill" style="width:100.00%', 'the busiest year fills its bar')
has(html, 'cp-yh__seg--divided', 'touching type fills are divided')
local announcedRow = html:match('%[%[2027%]%].-</div>') or ''
hasnt(announcedRow, 'cp-yh__bar', 'an announced year has no bar to measure')
hasnt(html, '<table', 'no table: rows sit inside <details>')
hasnt(html, 'open=""', 'decades come from Extension:Details, not mw.html (escaped on the wiki)')

-- Year by year
has(html, '== Year by year ==', 'the recent years are charted')
local chart = html:match('<div class="cp%-yir__chart.-</p>')
ok(chart ~= nil, 'the chart is drawn')
chart = chart or ''
has(chart, 'cp-yir__chart--rows', 'a row per type')
has(chart, 'cp-yir__chart-name">Coasters<', 'each row names its type in words')
has(chart, 'cp-yir__chart--scroll', 'a strip that scrolls back')
has(chart, 'tabindex="0" role="region" aria-label="New attractions each year, 1900 to 2026"',
	'which the keyboard can scroll, and which says what it is')
has(chart, '<span class="cp-yir__axis-major">1900</span>', 'from 1900, decades marked')
hasnt(chart, '1899</span>', 'and no further: the table has the rest')
has(chart, '<span>2019</span>', 'every year in between')
has(chart, '<span class="cp-yir__axis-major">2020</span>', '')
has(chart, '2026<span class="cp-yir__axis-note">so far', 'the running year says so far')
has(chart, 'cp-yir__bar-n">235<', 'a bar carries its new count: 2017 rides, 417 opened less 182 moved')
hasnt(chart, 'cp-yir__bar-n">417<', 'never the opened count')
hasnt(chart, '[[2015]]', 'axis years are labels, not links')

-- The first decade's summary totals equal the sum of its rows.
local total = 0
for y = 2020, 2026 do total = total + m.cells[y].coasters.new end
has(html, '<summary class="cp-yh__row cp-yh__row--decade"><span class="cp-yh__decade-label">2020s</span><span></span>'
	.. '<span class="cp-yh__num">' .. mw.language.getContentLanguage():formatNum(total) .. '<',
	'2020s coaster total, first after the label and the bar\'s empty slot')

-- The invocation: a module writes this page, so it says what to edit instead.
local page = YearHub.main(setmetatable({ args = { year = '2026', month = '9', day = '24' } }, { __index = _G.FRAME }))
has(page, '<div class="cp-yh cp-module-page">', 'the root opts in to the module-page chrome')
has(page, 'Counted from attraction articles. Edit one to change a number.', 'and says where the numbers come from')
io.open('out-page.wikitext', 'w'):write(page)

--------------------------------------------------------------------------------
-- The day page and the main page's card
--------------------------------------------------------------------------------

print('OnThisDay.render_onthisday')
local OnThisDay = require('Module:OnThisDay')
local getCurrentTitle = mw.title.getCurrentTitle
mw.text.split = mw.text.split or function(str, sep)
	local out = {}
	for part in (str .. ' '):gmatch('(.-)' .. sep) do table.insert(out, part) end
	return out
end
mw.title.getCurrentTitle = function()
	return { rootText = 'On this day', subpageText = '09 24', text = 'On this day/09 24' }
end
local function invoke(args)
	return OnThisDay.render_onthisday(setmetatable({ args = args }, { __index = _G.FRAME }))
end

local page = invoke({ page = 'yes' })
has(page, '<!--ts:Module:OnThisDay/styles.css-->', 'the day page brings its stylesheet')
has(page, 'aria-current="page">24<', 'the calendar marks the page\'s own day as the page')
hasnt(page, '>today<', 'a day page never says today: it is cached past midnight')
hasnt(page, 'Everything on', 'a day page lists everything, so links nowhere further')
has(page, 'Fukuoka Joypolis', 'the oldest event is listed')
has(page, 'cp-otd__calendar', 'the calendar')

local card = invoke({})
has(card, '<!--ts:Module:OnThisDay/styles.css-->', 'the card brings the stylesheet too')
has(card, 'cp-otd__event-item', 'the card lists the events')
hasnt(card, 'cp-otd__calendar', 'the card has no calendar')
hasnt(card, 'cp-otd__date', 'the card heads itself')
hasnt(card, 'class="timeline"', 'the old timeline table is gone')

-- A state with a hyphen is still folded out of the location, not repeated.
table.insert(DAY['Rides:closed'], row('Crazy Surf', { Park = '[[Movie Park Germany]]',
	Location = 'Bottrop, Nordrhein-Westfalen', State = 'Nordrhein-Westfalen', Country = 'Germany',
	SortDate = '2010-09-24', Prec = '1', OpenedOn = '2004-04-01' }))
local hyphen = invoke({})
table.remove(DAY['Rides:closed'])
has(hyphen, 'in Bottrop, [[Nordrhein-Westfalen]], [[Germany]]', 'a hyphenated state is folded into its link')
hasnt(hyphen, 'Nordrhein-Westfalen, [[Nordrhein-Westfalen]]', 'and not said twice')
mw.title.getCurrentTitle = getCurrentTitle

io.open('out.html', 'w'):write(html)
print(('%d passed, %d failed'):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
