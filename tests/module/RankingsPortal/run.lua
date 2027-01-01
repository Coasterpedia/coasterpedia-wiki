require('env')
for name, file in pairs{
	['Module:Continents'] = 'Continents.lua', ['Module:RankingsRegistry'] = 'RankingsRegistry.lua',
	['Module:Records'] = 'Records.lua', ['Module:Scope'] = 'Scope.lua',
	['Module:Status'] = 'Status.lua', ['Module:LeadImage'] = 'LeadImage.lua',
	['Module:CargoUtils'] = 'CargoUtils.lua', ['Module:RankingsFormat'] = 'RankingsFormat.lua',
	['Module:CoasterTracks'] = 'CoasterTracks.lua',
} do package.preload[name] = function() return dofile(file) end end
-- Not exercised by the country / propulsion paths; stubbed so Scope loads.
package.preload['Module:SchemaState'] = function() return dofile('../SchemaState.lua') end
package.preload['Module:FuzzyDate'] = function() return dofile('../FuzzyDate.lua') end
package.preload['Module:Travelling'] = function() return { clause = function() return '1=1' end } end
package.preload['Module:ProductSchema'] = function() return { productMatchClause = function() return '1=1' end } end

local pass, fail = 0, 0
local function ok(c, w) if c then pass=pass+1 else fail=fail+1; print('  FAIL: '..w) end end

-- Cargo driver: rows keyed by ALIAS, which is what the modules read.
local HOLDERS = {
	Height_Metric = { Page='Falcon\'s Flight (Six Flags Qiddiya City)', Name="Falcon's Flight",
		Park='[[Six Flags Qiddiya City]]', Country='Saudi Arabia', Status='operating',
		Units='metric', Image="Falcon's Flight 2025 01.jpg", Raw='162', Value='162' },
	Speed_Metric = { Page='Falcon\'s Flight (Six Flags Qiddiya City)', Name="Falcon's Flight",
		Park='[[Six Flags Qiddiya City]]', Country='Saudi Arabia', Status='operating',
		Units='metric', Raw='250', Value='250' },
	Track_Length_Metric = { Page='Falcon\'s Flight (Six Flags Qiddiya City)', Name="Falcon's Flight",
		Park='[[Six Flags Qiddiya City]]', Country='Saudi Arabia', Status='operating',
		Units='metric', Raw='4300', Value='4300' },
	Tallest_Drop_Metric = { Page='Falcon\'s Flight (Six Flags Qiddiya City)', Name="Falcon's Flight",
		Park='[[Six Flags Qiddiya City]]', Country='Saudi Arabia', Status='operating',
		Units='metric', Raw='185', Value='185' },
	Track_Inversions = { Page='The Smiler', Name='The Smiler', Park='[[Alton Towers]]',
		Country='United Kingdom', Status='operating', Units='metric', Raw='14', Value='14' },
	Angle = { Page='TMNT Shellraiser', Name='TMNT Shellraiser', Park='[[Nickelodeon Universe]]',
		Status='operating', Raw='121.5', Value='121.5' },
	GForce = { Page='All American Triple Loop', Name='All American Triple Loop',
		Park='[[Indiana Beach]]', Status='operating', Raw='6.1', Value='6.1' },
	['YEAR(Opened)'] = { Page='Scenic Railway (Luna Park)', Name='Scenic Railway',
		Park='[[Luna Park]]', Status='operating', Raw='1912-12-13', Value='1912' },
}
--- A preset asks the same measure with a different WHERE, so the driver has to
--- read the WHERE to answer it -- otherwise every preset comes back as the
--- parent's holder and the portal looks like one ride holds everything.
local BY_CLAUSE = {
	-- Class is on every coaster query now (roller is the baseline), so these
	-- match the preset's own class, never the bare column name.
	{ needle = 'Class = "alpine"', row = { Page = 'Alpine Coaster Imst', Name = 'Alpine Coaster Imst',
		Park = '[[Imst]]', Country = 'Austria', Status = 'operating',
		Units = 'metric', Raw = '3500', Value = '3500' } },
	{ needle = 'Class = "powered"', row = { Page = 'Powered Test', Name = 'Powered Test',
		Park = '[[P]]', Country = 'Japan', Status = 'operating',
		Units = 'metric', Raw = '900', Value = '900' } },
	{ needle = 'Wooden', row = { Page = 'Monimo RUSH', Name = 'Monimo RUSH',
		Park = '[[Everland]]', Country = 'South Korea', Status = 'operating',
		Units = 'metric', Raw = '56', Value = '56' } },
	-- Parenthesised: that is Scope's compare form. Records' own "IS NOT NULL
	-- AND <metric> > 0" guard is not, so the plain inversions measure is not
	-- mistaken for the inverting preset.
	{ needle = '(Tracks IS NOT NULL', row = { Page = 'Twisted Colossus', Name = 'Twisted Colossus',
		Park = '[[Six Flags Magic Mountain]]', Country = 'USA', Status = 'operating',
		Units = 'imperial', Raw = '121', Value = '36.9' } },
	{ needle = '(Track_Inversions IS NOT NULL', row = { Page = 'Fury 325', Name = 'Fury 325',
		Park = '[[Carowinds]]', Country = 'USA', Status = 'operating',
		Units = 'imperial', Raw = '325', Value = '99.1' } },
}

local queries = {}
_G.CARGO_DRIVER = function(tbl, fields, opts)
	table.insert(queries, { table = tbl, fields = fields, where = opts.where, orderBy = opts.orderBy })
	if fields:match('Status=Value') then  -- the distinct-status lookup
		return { { Value = 'operating' }, { Value = 'defunct' }, { Value = 'cancelled' } }
	end
	if tbl == '_pageData' then return {} end  -- LeadImage: no files resolve
	-- Coaster_Tracks (Module:CoasterTracks): empty unless a test sets _G.TRACKS.
	if tbl == 'Coaster_Tracks' then
		local out = {}
		for _, row in ipairs(_G.TRACKS or {}) do
			if (opts.where or ''):find("'" .. row.Page .. "'", 1, true) then table.insert(out, row) end
		end
		return out
	end
	-- Oldest ranks by the uncertain-date bounds (YEAR(IF(Opened_EDTF …))) since
	-- 2026-10-18, so its metric is no longer a plain column to key on.
	if fields:find('Opened = Raw', 1, true) then return { HOLDERS['YEAR(Opened)'] } end

	for _, preset in ipairs(BY_CLAUSE) do
		if opts.where and opts.where:find(preset.needle, 1, true) then return { preset.row } end
	end
	-- The shuttle preset is the height query with the exclusion dropped.
	if fields:find('Height_Metric = Value', 1, true)
		and opts.where and not opts.where:find('Shuttle', 1, true) then
		return { { Page = 'Superman: Escape From Krypton',
			Name = 'Superman: Escape From Krypton', Park = '[[Six Flags Magic Mountain]]',
			Country = 'USA', Status = 'standing but not operating', Units = 'imperial',
			Raw = '415', Value = '126.5' } }
	end
	for metric, row in pairs(HOLDERS) do
		if fields:find(metric .. ' = Raw', 1, true) or fields:find(metric .. ' = Value', 1, true) then
			-- NOT end-anchored: Records appends optional columns (Location,
			-- Manufacturer) after the measure's own aliases, so "= Value" is
			-- no longer the last thing in the field list.
			local m = fields:match('([^,]+) = Value')
			if m and mw.text.trim(m) == metric then return { row } end
		end
	end
	return {}
end

local P = dofile('RankingsPortal.lua')
-- The registry's handWritten flags move with every go-live batch; the harness
-- pins its own so the hero and card tests keep a full set to work on: water
-- slides hand-written, everything else computed.
for _, r in ipairs(require('Module:RankingsRegistry').RECORDS) do
	r.handWritten = r.group == 'slide' or nil
end
local I = P._internal

---------------------------------------------------------------- pure helpers
local F = dofile('RankingsFormat.lua')
ok(F.trim(126.49199595226) == '126.5', 'trim rounds to 1dp')
ok(F.trim(162) == '162', 'trim drops .0')
ok(F.trim(4300) == '4,300', 'trim separates thousands')
ok(F.system{} == 'metric', 'the portal is metric by default')

---------------------------------------------------------------- scope
local s1 = I.scopeFor(nil)
ok(s1:isEmpty(), 'no region is an empty scope')
local s2, r2 = I.scopeFor('europe')
ok(r2 and r2.label == 'Europe', 'europe resolves')
ok(s2:label() == 'Europe', 'scope label is the continent, not 49 names; got ' .. s2:label())
local w = s2:where('Roller_Coasters')
ok(w and w:find('Country', 1, true) ~= nil, 'europe scope filters on Country')
ok(w and select(2, w:gsub(' OR ', '')) > 40, 'europe ORs many countries')
local s3 = I.scopeFor('atlantis')
ok(s3:isEmpty(), 'unknown region falls back to worldwide')

---------------------------------------------------------------- propulsion
local sp = require('Module:Scope').new{ propulsion = 'roller' }
local wp = sp:where('Roller_Coasters')
ok(wp and wp:find('Class', 1, true) ~= nil, 'propulsion filters on Class, got ' .. tostring(wp))
ok(sp:appliesTo('Roller_Coasters'), 'propulsion applies to coasters')
ok(not sp:appliesTo('Water_Slides'), 'propulsion does NOT apply to slides')
ok(not sp:appliesTo('Rides'), 'propulsion does NOT apply to rides')

---------------------------------------------------------------- sweep
local rows = {
	{ record = { key = 'a' }, entry = { page = 'X' } },
	{ record = { key = 'b' }, entry = { page = 'X' } },
	{ record = { key = 'c' }, entry = { page = 'Y' } },
}
ok(I.findSweep(rows) == nil, 'two records is not a sweep')
table.insert(rows, { record = { key = 'd' }, entry = { page = 'X' } })
local page, held = I.findSweep(rows)
ok(page == 'X' and #held == 3, 'three records is a sweep')
ok(I.findSweep({}) == nil, 'no rows, no sweep')
ok(I.findSweep({ { record = { key='z' }, entry = nil } }) == nil, 'entryless rows ignored')

-- The hero goes to whoever holds the most, not to whoever appears first. Y is
-- second in registry order and holds four; X is first and holds three.
local contested = {}
for i = 1, 3 do table.insert(contested, { record = { key = 'x'..i }, entry = { page = 'X' } }) end
for i = 1, 4 do table.insert(contested, { record = { key = 'y'..i }, entry = { page = 'Y' } }) end
local cPage, cHeld = I.findSweep(contested)
ok(cPage == 'Y' and #cHeld == 4, 'the hero goes to the biggest sweep, got ' .. tostring(cPage))

-- Level sweeps keep registry order, so the page does not shuffle between parses.
local level = {}
for i = 1, 3 do table.insert(level, { record = { key = 'p'..i }, entry = { page = 'P' } }) end
for i = 1, 3 do table.insert(level, { record = { key = 'q'..i }, entry = { page = 'Q' } }) end
ok(I.findSweep(level) == 'P', 'a tie breaks on registry order')

---------------------------------------------------------------- render
local html = P.portal(_G.FRAME)
ok(html:find('templatestyles', 1, true) or html:find('ts:Module:RankingsPortal', 1, true),
	'emits its stylesheet')
ok(html:find('cp%-rank__section'), 'renders sections')
ok(select(2, html:gsub('cp%-rank__feedback', '')) == 1, 'the portal carries the feedback lines once')
ok(html:find('cp-rank__feedback', 1, true) > select(1, html:find('cp-rank__section', 1, true)),
	'below the sections')
ok(html:find('[[Talk:Rankings portal|talk page]]', 1, true), 'linking the portal\'s talk page')
ok(html:find('cp%-rank__mark%-%-coaster'), 'coaster mark')
ok(html:find('cp%-rank__mark%-%-slide'), 'slide mark')
ok(html:find('cp%-rank__mark%-%-park'), 'park mark')
ok(html:find('Roller coasters', 1, true), 'section word beside the mark')
ok(html:find('cp%-rank__hero'), 'Falcon\'s Flight gets the hero')
ok(select(2, html:gsub('cp%-rank__hero%-name', '')) == 1, 'exactly one hero')
ok(select(2, html:gsub("Falcon's Flight", '')) <= 4, 'holder is not repeated as four cards')
ok(html:find('Holds 4 of the roller coaster records', 1, true), 'hero states the count')
ok(html:find('The Smiler', 1, true), 'a non-sweep record still gets a card')
ok(html:find('t%-photo%-placeholder'), 'missing photos use the placeholder primitive')
-- Declared and tallied records have no figure the portal can compute: one line
-- of links, not a card per record saying so.
ok(html:find('cp%-rank__also'), 'records the portal cannot compute get a line')
ok(select(2, html:gsub('Also ranked:', '')) == 4, 'one line each for coasters, slides, rides and parks')
ok(html:find('cp%-rank__mark%-%-ride'), 'ride mark')
ok(html:find('[[Largest carousels|Largest carousels]]', 1, true), 'the carousel ranking is linked')

-- A record whose pages are still hand-written is linked, never stated: a figure
-- here could disagree with the page it links to. The slides are flagged.
local slideQueries = 0
for _, q in ipairs(queries) do if q.table == 'Water_Slides' then slideQueries = slideQueries + 1 end end
ok(slideQueries == 0, 'a hand-written record costs no query, got ' .. slideQueries)
ok(html:find('|Tallest]] · [[Tallest water slide drops|Biggest drop]]', 1, true),
	'hand-written slide records are links on the line')
ok(not html:find('cp%-rank__row%-%-slide') and not html:find('cp%-rank__card%-%-slide'),
	'and no slide holder is drawn')
do
	local flagged = {}
	for _, r in ipairs(require('Module:RankingsRegistry').RECORDS) do if r.handWritten then flagged[r] = true; r.handWritten = nil end end
	queries = {}
	local generated = P.portal(_G.FRAME)
	for r in pairs(flagged) do r.handWritten = true end
	local asked = 0
	for _, q in ipairs(queries) do if q.table == 'Water_Slides' then asked = asked + 1 end end
	ok(asked > 0, 'lifting the flag computes the slide records again')
	ok(select(2, generated:gsub('Also ranked:', '')) == 3, 'and takes them off the line')
end
ok(html:find('|Tallest vertical loop]]', 1, true), 'a declared record is a link on that line')
ok(html:find('|Most roller coasters]]', 1, true), 'so is a tally')
ok(not html:find('Kept on the ranking page', 1, true), 'no card apologises for a declared record')
-- A preset is a cut of a record, not another record: counting it would give
-- the hero to a ride holding one record under three names.
ok(html:find('Holds 4 of the roller coaster records', 1, true), 'presets do not inflate a sweep')
ok(not html:find('nil', 1, true), 'no stray nils in the output')

-- Presets are computed, not apologised for. All three used to render "Nothing
-- recorded yet" about records the wiki holds good data for.
ok(html:find('Monimo RUSH', 1, true), 'the wooden preset finds its holder')
ok(html:find('Twisted Colossus', 1, true), 'the multi-track preset finds its holder')
ok(not html:find('Nothing recorded yet', 1, true), 'nothing claims an empty column falsely')

-- A card says where, not just which park.
ok(html:find('Saudi Arabia', 1, true), 'the card names the country')
ok(html:find('Six Flags Qiddiya City', 1, true), 'and still the park')

-- The way to the ranking is a line of its own, at reading size.
-- Roller coasters are Class = roller; alpine and powered rank on their own.
local coasterQueries, rollerOnly = 0, true
for _, q in ipairs(queries) do
	if q.table == 'Roller_Coasters' and q.fields and q.fields:find('= Value', 1, true) then
		coasterQueries = coasterQueries + 1
		if not q.where or not q.where:find('Class = "', 1, true) then rollerOnly = false end
	end
end
ok(coasterQueries > 0 and rollerOnly, 'every coaster card is asked for one class')
ok(html:find('Alpine Coaster Imst', 1, true), 'the alpine preset is its own card')

-- The record name is the way to its ranking, in every tier.
ok(not html:find('Full ranking', 1, true), 'no separate full-ranking line anywhere')
ok(html:find('cp-rank__record">[[Most inversions on a roller coaster|Most inversions]]', 1, true),
	'a card names its record as the link')
ok(html:find('cp-rank__hero-record">[[Tallest roller coasters|Tallest]]', 1, true),
	'a hero row names its record as the link')

-- Tiers: the four plain records left after the hero are cards; every preset is
-- a row; the slides, declared cards = false, are rows too.
ok(select(2, html:gsub('class="cp%-rank__card cp%-rank__card%-%-coaster"', '')) == 4,
	'four coaster cards, got ' .. select(2, html:gsub('class="cp%-rank__card cp%-rank__card%-%-coaster"', '')))
ok(not html:find('cp%-rank__card%-%-slide'), 'slides are rows, not cards')
ok(html:find('cp-rank__row-holder">[[Monimo RUSH|Monimo RUSH]]', 1, true), 'a preset holder is a row')

-- Shelves: presets sharing a cut are named for the set, rows by the record cut.
local wooden = html:find('cp-rank__shelf-label">Wooden roller coasters', 1, true)
local lone = html:find('cp-rank__shelf-label">By type', 1, true)
ok(wooden, 'the wooden presets share a shelf named for the set')
ok(lone and wooden and lone > wooden, 'the lone shelf comes after the named ones')
ok(html:find('[[Tallest wooden roller coasters|Tallest]]', 1, true),
	'a row on a named shelf drops the word the heading says')
ok(html:find('[[Tallest roller coasters with inversions|Tallest with inversions]]', 1, true),
	'a row on the lone shelf keeps its full name')

-- Every row has its thumbnail box, a placeholder where there is no photo, so
-- the record names line up down the list.
local rowsN = select(2, html:gsub('class="cp%-rank__row"', ''))
local thumbsN = select(2, html:gsub('cp%-rank__thumb', '')) -- class and its --empty twin
ok(rowsN > 0, 'rows render')
ok(select(2, html:gsub('class="cp%-rank__thumb cp%-rank__thumb%-%-empty t%-photo%-placeholder"', '')) == rowsN,
	'every row draws its thumbnail box, placeholder included')
ok(thumbsN >= rowsN, 'no row without a thumbnail column')

-- The portal's own navigation, rendered even where the pages do not exist yet.
ok(html:find('t%-pagenav'), 'the portal has a region nav')
ok(html:find('t%-pagenav__opt%-%-current'), 'worldwide is marked as current')
ok(html:find('Rankings portal %(Europe%)') or html:find('t%-pagenav__opt%-%-absent'),
	'a region with no portal page yet is shown as a gap')

-- Figures are the infobox's two spans, so a stylesheet can size the number and
-- the unit apart and UnitSelect can rewrite each in place. NOT the conversion
-- templates: those emit one text node, and a card cannot style half of one.
ok(#_G.EXPANDED == 0, 'a card expands no conversion template')
ok(html:find('convertable%-length'), 'UnitSelect hook survives into the output')
ok(html:find('class="cp%-value">162<'), 'the number is its own span')
ok(html:find('class="cp%-unit">&nbsp;m<'), 'the unit is its own span, short register')
ok(html:find('class="cp%-unit">&nbsp;km/h<'), 'speed gets km/h')
ok(html:find('data%-unit="metric"'), 'the wrapper names the system it is in')
ok(html:find('4,300', 1, true), 'lengths are thousands-separated')
ok(html:find('121.5°', 1, true), 'angle is tight against the number, not a unit span')
ok(html:find('class="cp%-unit">&nbsp;g<'), 'g-force recedes as a word')
ok(not html:find('convertable%-length" data%-unit="metric"><span class="cp%-value">121.5'),
	'an angle is not offered to the converter')
ok(html:find('>1912<', 1, true), 'year prints as a year')
ok(not html:find('1,912', 1, true), 'year is not thousands-separated')

-- The stylesheet frames the card; the class it used to lean on is defined in
-- Module:Card's TemplateStyles, which never reaches this page.
ok(not html:find('t%-card'), 'no borrowed .t-card class')

-- ordering: the ascending measure asked for ASC
local sawAsc = false
for _, q in ipairs(queries) do
	if q.orderBy and q.fields:find('Opened = Raw', 1, true) and q.orderBy:find(' ASC', 1, true) then sawAsc = true end
end
ok(sawAsc, 'opened orders ascending')

-- the regional portal scopes its queries
queries = {}
_G.FRAME.args = { region = 'europe' }
local euro = P.portal(_G.FRAME)
_G.FRAME.args = { region = 'africa' }
local africaPortal = P.portal(_G.FRAME)
_G.FRAME.args = { region = 'europe' }
ok(euro:find('[[Tallest wooden roller coasters (Europe)|', 1, true), 'the Europe portal has its wooden record')
ok(not africaPortal:find('wooden roller coaster', 1, true), 'the Africa portal leaves every absent wooden record out')
ok(africaPortal:find('[[Tallest roller coasters (Africa)|', 1, true), 'but keeps the records that are there')
ok(africaPortal:find('Missing an attraction? [[Coasterpedia:Article Creator|Create its article]]', 1, true),
	'the portal sends to the general Article Creator')
-- "Also ranked" on a regional portal holds only records with a page there:
-- the declared records and park tallies are worldwide only, the hand-written
-- slides are split by continent.
ok(not euro:find('Tallest vertical loop', 1, true), 'no worldwide-only declared record on a regional portal')
ok(not euro:find('cp%-rank__mark%-%-ride'), 'a group with only worldwide records is left out regionally')
ok(not euro:find('Most roller coasters', 1, true), 'nor a park tally')
ok(not euro:find('cp-rank__mark--park', 1, true), 'so the parks section is left out entirely')
ok(euro:find('[[Tallest water slides (Europe)|Tallest]]', 1, true), 'a regional hand-written record stays, linked regionally')
_G.FRAME.args = {}
local scoped = false
for _, q in ipairs(queries) do
	if q.where and q.where:find('Country', 1, true) then scoped = true end
end
ok(scoped, 'regional portal filters by country')
ok(euro:find('cp%-rank'), 'regional portal renders')
-- A card links the ranking for the scope it states the holder of.
ok(euro:find('[[Tallest roller coasters (Europe)|', 1, true), 'regional card links the regional ranking')
ok(euro:find('[[Tallest wooden roller coasters (Europe)|', 1, true), 'a preset links its regional page too')
ok(euro:find('[[Highest g-force on a roller coaster|', 1, true), 'a record not split by region links worldwide')
ok(not euro:find('[[Tallest roller coasters|', 1, true), 'no worldwide ranking link on a regional portal')
local again = P.portal(_G.FRAME)
ok(again:find('[[Tallest roller coasters|', 1, true), 'the worldwide portal still links worldwide')

---------------------------------------------------------------- ties
local tie = I.holderOf({ entries = { { page = 'A', value = 76.35 }, { page = 'B', value = 76.35 } } })
ok(tie.joint and tie.joint[1].page == 'B', 'equal figures make a joint holder')
ok(I.holderLinks(tie, {}) == '[[A|A]] and [[B|B]]', 'two holders read "A and B"')

-- South America's most inversions: three at five. Two rows named two of them.
local three = I.holderOf({ entries = {
	{ page = 'Desafío', value = 5, park = '[[Parque de la Costa]]', country = 'Argentina' },
	{ page = 'Firewhip', value = 5, park = '[[Beto Carrero World]]', country = 'Brazil' },
	{ page = 'Raptor (Fantasilandia)', name = 'Raptor', value = 5, park = '[[Fantasilandia]]', country = 'Chile' },
	{ page = 'D', value = 4 },
} })
ok(#three.joint == 2 and not three.jointMore, 'a three-way tie names all three')
ok(I.holderLinks(three, {}) == '[[Desafío|Desafío]], [[Firewhip|Firewhip]] and [[Raptor (Fantasilandia)|Raptor]]',
	'three holders read "A, B and C"')
ok(select(2, I.placeOf(three):gsub('; ', '')) == 2, 'each tied holder\'s place is stated')

local four = I.holderOf({ entries = {
	{ page = 'A', value = 5 }, { page = 'B', value = 5 }, { page = 'C', value = 5 }, { page = 'D', value = 5 },
} })
ok(#four.joint == 2 and four.jointMore, 'past three, the rest are "others"')
local fourLinks = I.holderLinks(four, { key = 'coaster-inversions', label = 'Most inversions' })
ok(fourLinks:find(', [[C|C]] and [[', 1, true) and fourLinks:find('|others]]', 1, true),
	'"others" links the ranking')
local clear = I.holderOf({ entries = { { page = 'A', value = 76.4 }, { page = 'B', value = 76.35 } } })
ok(clear.joint == nil, 'a clear winner holds alone')
ok(I.holderOf(nil) == nil, 'no result, no holder')

---------------------------------------------------------------- shelves
local R = require('Module:RankingsRegistry')
local presetRows = {}
for _, record in ipairs(R.group('coaster')) do
	if record.source == 'preset' then table.insert(presetRows, { record = record }) end
end
local shelves = I.shelvesFor(presetRows, { noun = { one = 'roller coaster', many = 'roller coasters' } })
ok(shelves[1].title == 'Wooden roller coasters', 'first shelf is the wooden set, got ' .. tostring(shelves[1].title))
ok(#shelves[1].items == 6, 'all six wooden presets on it')
ok(shelves[#shelves].title == 'By type', 'the lone shelf is last')
ok(#shelves[#shelves].items == 4, 'inverting, alpine, powered and duelling share it')

-- tracks: a duelling coaster's record names the track whose figure it is.
local falcon = HOLDERS.Track_Length_Metric
HOLDERS.Track_Length_Metric = { Page='Duel', Name='Duel', Park='[[P]]', Country='X', Status='operating',
	Units='metric', Raw='465', Value='465' }
_G.TRACKS = {
	{ Page='Duel', Ordering='1', Name='Force', Track_Length_Metric='410' },
	{ Page='Duel', Ordering='2', Name='Fear', Track_Length_Metric='465' },
}
_G.FRAME.args = {}
local tracked = P.portal(_G.FRAME)
ok(tracked:find('[[Duel|Duel]] (Fear track)', 1, true), 'the holder names the track the figure is')
ok(not tracked:find('Force track', 1, true), 'and not the other one')
HOLDERS.Track_Length_Metric, _G.TRACKS = falcon, nil

print(string.format('%d passed, %d failed', pass, fail))
os.exit(fail == 0 and 0 or 1)
