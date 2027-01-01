require('env')
for name, file in pairs{
	['Module:Continents']='Continents.lua', ['Module:RankingsRegistry']='RankingsRegistry.lua',
	['Module:Records']='Records.lua', ['Module:Scope']='Scope.lua',
	['Module:Status']='Status.lua', ['Module:CargoUtils']='CargoUtils.lua',
	['Module:RankingsFormat']='RankingsFormat.lua', ['Module:LeadImage']='LeadImage.lua',
	['Module:Segmented']='Segmented.lua', ['Module:CoasterTracks']='CoasterTracks.lua',
} do package.preload[name] = function() return dofile(file) end end
package.preload['Module:SchemaState'] = function() return dofile('../SchemaState.lua') end
package.preload['Module:FuzzyDate'] = function() return dofile('../FuzzyDate.lua') end
package.preload['Module:Travelling'] = function() return { clause=function() return '1=1' end } end
package.preload['Module:ProductSchema'] = function() return { productMatchClause=function() return '1=1' end } end

local pass, fail = 0, 0
local function ok(c, w) if c then pass=pass+1 else fail=fail+1; print('  FAIL: '..w) end end

local RANKED = {
	{ Country='Saudi Arabia', Page='Falcon\'s Flight', Name="Falcon's Flight",
	  Park='[[Six Flags Qiddiya City]]', Status='operating', Units='metric',
	  Location='Al Muzahimiyah, Ar Riyadh', Manufacturer='[[Intamin]]',
	  Image="Falcon's Flight 2025 01.jpg", Raw='162', Value='162' },
	{ Country='USA', Page='Top Thrill 2', Name='Top Thrill 2', Park='[[Cedar Point]]', Status='operating',
	  Units='imperial', Location='Ohio, USA', Manufacturer='[[Intamin]]', Raw='420', Value='128' },
	-- A shuttle, so it is in the ranking only while the switch says so. Its
	-- categories are here because Records selects them when the exclusion is
	-- lifted, and the marking is what the toggle hides rows by.
	{ Country='USA', Page='Superman', Name='Superman: Escape From Krypton', Park='[[Six Flags Magic Mountain]]',
	  Status='standing but not operating', Units='imperial', Location='California, USA',
	  Manufacturer='[[Intamin]]', Raw='415', Value='126.49199595226',
	  Category1='Steel', Category2='Launched', Category3='Twin', Category4='Shuttle' },
	{ Country='Spain', Page='Red Force', Name='Red Force', Park='[[Ferrari Land]]', Status='operating',
	  Units='metric', Location='Spain', Manufacturer='[[Intamin]]', Raw='112', Value='112' },
	{ Country='X', Page='Tie A', Name='Tie A', Park='[[P]]', Status='operating', Units='metric',
	  Location='X', Manufacturer='[[M]]', Raw='100', Value='100' },
	{ Country='X', Page='Tie B', Name='Tie B', Park='[[P]]', Status='operating', Units='metric',
	  Location='X', Manufacturer='[[M]]', Raw='100', Value='100' },
	{ Country='X', Page='After Tie', Name='After Tie', Park='[[P]]', Status='operating', Units='metric',
	  Location='X', Manufacturer='[[M]]', Raw='90', Value='90' },
}
--- The real heights and dates of everything that has been, or could have been,
--- the tallest coaster since 1983 — taken from Cargo on 2026-09-22. The point
--- of using real rows is that the wiki's own hand-written succession on
--- Tallest roller coasters is the answer to check against.
local SUCCESSION = {
	{ Page='Moonsault Scramble', Name='Moonsault Scramble', Value='70', Raw='70',
	  Opened='1983-06-24', OpenedPrec='1', Closed='2000-04-01', ClosedPrec='2',
	  Status='defunct', Category1='Steel', Category2='Shuttle' },
	{ Page='Magnum XL-200', Name='Magnum XL-200', Value='62.483998000512', Raw='205',
	  Opened='1989-05-06', OpenedPrec='1', Closed='', Status='operating',
	  Category1='Steel', Category2='Hyper' },
	{ Page='Big One', Name='Big One', Value='64.9', Raw='64.9',
	  Opened='1994-05-28', OpenedPrec='1', Closed='', Status='operating',
	  Category1='Steel', Category2='Hyper' },
	{ Page='Fujiyama', Name='Fujiyama', Value='79', Raw='79',
	  Opened='1996-07-01', OpenedPrec='2', Closed='2026-05-31', ClosedPrec='1',
	  Status='under refurbishment', Category1='Steel', Category2='Hyper' },
	{ Page='Tower of Terror II', Name='Tower of Terror II', Value='115', Raw='115',
	  Opened='1997-01-23', OpenedPrec='1', Closed='2019-11-03', ClosedPrec='1',
	  Status='defunct', Category1='Steel', Category2='Launched', Category3='Shuttle' },
	{ Page='Superman: Escape From Krypton', Name='Superman: Escape From Krypton',
	  Value='126.49199595226', Raw='415', Opened='1997-03-15', OpenedPrec='1',
	  Closed='2024-09-02', ClosedPrec='1', Status='standing but not operating',
	  Category1='Steel', Category2='Launched', Category3='Twin', Category4='Shuttle' },
	{ Page='Millennium Force', Name='Millennium Force', Value='94.487996976384', Raw='310',
	  Opened='2000-05-13', OpenedPrec='1', Closed='', Status='operating',
	  Category1='Steel', Category2='Giga' },
	{ Page='Steel Dragon 2000', Name='Steel Dragon 2000', Value='97', Raw='97',
	  Opened='2000-08-01', OpenedPrec='1', Closed='', Status='operating',
	  Category1='Steel', Category2='Giga' },
	{ Page='Top Thrill 2', Name='Top Thrill 2', Value='128.01599590349', Raw='420',
	  Opened='2003-05-04', OpenedPrec='1', Closed='', Status='operating',
	  Category1='Steel', Category2='Launched', Category3='Strata' },
	{ Page='Kingda Ka', Name='Kingda Ka', Value='138.98879555236', Raw='456',
	  Opened='2005-05-21', OpenedPrec='1', Closed='2024-11-10', ClosedPrec='1',
	  Status='defunct', Category1='Steel', Category2='Launched', Category3='Strata' },
	{ Page='Red Force', Name='Red Force', Value='112', Raw='112',
	  Opened='2017-04-07', OpenedPrec='1', Closed='', Status='operating',
	  Category1='Steel', Category2='Launched', Category3='Giga' },
	{ Page="Falcon's Flight", Name="Falcon's Flight", Value='162', Raw='162',
	  Opened='2025-12-31', OpenedPrec='1', Closed='', Status='operating',
	  Category1='Steel', Category2='Launched' },
	-- Ended, with no closing date: cannot be placed on a timeline at all.
	{ Page='Lost Coaster', Name='Lost Coaster', Value='25', Raw='25',
	  Opened='1970-01-01', OpenedPrec='1', Closed='', Status='defunct',
	  Category1='Steel' },
}

--- Inversions, counted two ways. Eejanaika's track has three and its riders
--- take fourteen, so it is on one list and not the other.
TRACK = {
	{ Page='The Smiler', Name='The Smiler', Park='[[Alton Towers]]', Status='operating',
	  Units='metric', Country='UK', Raw='14', Value='14', Image="Falcon's Flight 2025 01.jpg" },
	{ Page='Colossus', Name='Colossus', Park='[[Thorpe Park]]', Status='operating',
	  Units='metric', Country='UK', Raw='10', Value='10' },
}
RIDER = {
	{ Page='Eejanaika', Name='Eejanaika', Park='[[Fuji-Q Highland]]', Status='operating',
	  Units='metric', Country='Japan', Raw='3', Value='14' },
	{ Page='The Smiler', Name='The Smiler', Park='[[Alton Towers]]', Status='operating',
	  Units='metric', Country='UK', Raw='14', Value='14' },
}

--- The tallest row the lifecycle guard drops: taller than anything ever built,
--- and never built.
local NEVER_BUILT = { Page='Stratosphere Tower Fishhook Coaster',
	Name='Stratosphere Tower Fishhook Coaster', Value='225.6', Status='cancelled',
	Category1='Steel', Category2='Shuttle' }

local queries = {}
_G.CARGO_DRIVER = function(tbl, fields, opts)
	table.insert(queries, { table=tbl, fields=fields, where=opts.where, orderBy=opts.orderBy, limit=opts.limit })
	-- Coaster_Tracks (Module:CoasterTracks): empty unless a test sets _G.TRACKS.
	if tbl == 'Coaster_Tracks' then
		local out = {}
		for _, row in ipairs(_G.TRACKS or {}) do
			if (opts.where or ''):find("'" .. row.Page .. "'", 1, true) then table.insert(out, row) end
		end
		return out
	end
	if fields:match('Status=Value') then
		return { {Value='operating'}, {Value='standing but not operating'}, {Value='defunct'}, {Value='cancelled'} }
	end
	-- Renames at the current location. Empty unless a test sets _G.HISTORY.
	if tbl == 'History' then
		local out = {}
		for _, row in ipairs(_G.HISTORY or {}) do
			if (opts.where or ''):find('"' .. row.Page .. '"', 1, true) then table.insert(out, row) end
		end
		return out
	end
	-- ORDER MATTERS. The SUCCESSION query selects "Height_Metric = Value" as
	-- the ranking query does, so it must come before the measure branch — it
	-- is recognised by the precision column, which nothing else selects. Getting this wrong is
	-- silent: the sweep receives eight ranking rows with no dates on them and
	-- reports a succession of one.
	-- Past stints: the join to Roller_Coaster_Past_Locations. Empty unless a
	-- test sets _G.PAST_STINTS, so the real-data succession above is untouched.
	-- As Scribunto answers: the join carries no precision at all, and the
	-- unjoined read of the stint table is the only place it comes from.
	if tbl == 'Roller_Coaster_Past_Locations' then
		local out = {}
		for _, row in ipairs(_G.PAST_STINTS or {}) do
			if (opts.where or ''):find('"' .. row.Page .. '"', 1, true) then
				table.insert(out, { Page = row.Page, Ordering = row.Ordering,
					OpenedPrec = row.Opened__precision, ClosedPrec = row.Closed__precision })
			end
		end
		return out
	end
	if tbl:find('Past_Locations', 1, true) then
		local out = {}
		local excluding = (opts.where or ''):find('NOT LIKE', 1, true) ~= nil
		for _, row in ipairs(_G.PAST_STINTS or {}) do
			local shuttle = (row.Category2 == 'Shuttle') or (row.Category3 == 'Shuttle')
			if not excluding or not shuttle then
				local copy = {}
				for k, v in pairs(row) do
					if not k:find('__precision', 1, true) then copy[k] = v end
				end
				table.insert(out, copy)
			end
		end
		return out
	end
	if fields:find('OpenedPrec', 1, true) then
		local out = {}
		for _, row in ipairs(_G.CURRENT_STINTS or SUCCESSION) do
			local shuttle = (row.Category2 == 'Shuttle') or (row.Category3 == 'Shuttle')
				or (row.Category4 == 'Shuttle')
			-- The succession now carries the measure's own exclusion unless a
			-- page lifts it, so the driver has to honour the clause.
			local excluding = (opts.where or ''):find('NOT LIKE', 1, true) ~= nil
			local onlyShuttles = (opts.where or ''):find('Category1 LIKE "%Shuttle%"', 1, true) ~= nil
			if onlyShuttles then
				if shuttle then table.insert(out, row) end
			elseif not excluding or not shuttle then
				table.insert(out, row)
			end
		end
		return out
	end
	if (opts.where or ''):find('AND NOT (', 1, true) then return { NEVER_BUILT } end

	if fields:find('Height_Metric = Value', 1, true) then
		local source = _G.RANKED_ROWS or RANKED
		local out = {}
		for i = 1, math.min(#source, tonumber(opts.limit) or #source) do out[i] = source[i] end
		return out
	end
	-- Rider before track: the rider expression mentions Track_Inversions too.
	if fields:find('IF(Rider_Inversions', 1, true) then return RIDER end
	if fields:find('Track_Inversions = Value', 1, true) then return TRACK end
	-- Module:LeadImage resolving the top row's Image= to a File page.
	if tbl == '_pageData' then
		return { { PageTitle = "Falcon's Flight 2025 01.jpg",
			PageName = "File:Falcon's Flight 2025 01.jpg" } }
	end
	return {}
end

_G.FRAME.expandTemplate = function( _, o )
	local v = tostring( o.args[ 1 ] )
	table.insert( _G.EXPANDED, { title = o.title, value = v } )
	-- {{Flag}} builds [[File:<country>.svg]] and returns an image, not a word.
	if o.title == 'Flag' then
		return ('<span class="flag-icon">[[File:%s.svg|x18px|link=]]</span>'):format( v )
	end
	local word = ({ Metres='metres', Feet='feet', ['Km/h']='km/h', Mph='mph' })[ o.title ] or '?'
	return ('<span class="convertable-length">%s %s</span>'):format( v, word )
end

local T = dofile('RankingsTable.lua')
local I = T._internal
local F = dofile('RankingsFormat.lua')

---------------------------------------------------------------- units policy
ok(F.system{} == 'metric', 'no scope is metric')
ok(F.system{ country = 'USA' } == 'imperial', 'USA is imperial')
ok(F.system{ country = 'United States' } == 'imperial', 'spelled-out USA is imperial')
ok(F.system{ country = 'UK' } == 'metric', 'UK is metric')
ok(F.system{ country = { 'USA' } } == 'imperial', 'a one-country US list is imperial')
ok(F.system{ country = { 'USA', 'Canada' } } == 'metric', 'North America is NOT a US page')
ok(F.system{ country = 'USA', units = 'metric' } == 'metric', 'explicit override wins')
ok(F.system{ units = 'nonsense' } == 'metric', 'a bad override falls back')

-- conversion matches the live pages
_G.EXPANDED = {}
ok(F.figure(_G.FRAME, 162, 'length', 'imperial'):find('531.5 feet', 1, true),
	'162 m renders 531.5 ft as the live history says')
ok(F.figure(_G.FRAME, 138.98879555236, 'length', 'imperial'):find('456 feet', 1, true),
	"Kingda Ka's 456 ft round-trips")
ok(F.figure(_G.FRAME, 4300, 'length', 'metric'):find('4,300 metres', 1, true), 'metric separates thousands')
ok(F.figure(_G.FRAME, 4300, 'length', 'imperial'):find('14,107.6 feet', 1, true),
	'imperial separates thousands too')
ok(F.figure(_G.FRAME, 193.12133974711, 'speed', 'imperial'):find('120 mph', 1, true), 'speed converts')
ok(F.figure(_G.FRAME, 121.5, 'angle', 'imperial') == '121.5°', 'an angle is the same in both')
ok(F.figure(_G.FRAME, 1912, 'year', 'imperial') == '1912', 'a year is never separated or converted')
ok(F.figure(_G.FRAME, nil, 'length', 'metric') == '—', 'no value, no figure')
local usedFeet = false
for _, e in ipairs(_G.EXPANDED) do if e.title == 'Feet' then usedFeet = true end end
ok(usedFeet, 'imperial lengths expand {{Feet}}, not {{Metres}}')

---------------------------------------------------------------- ranking
-- The position goes into a NAMED field: a page whose exclusion is a toggle
-- ranks the same rows twice and both answers sit on the row together.
local rows = I.rank({
	{ value=162, status='operating' }, { value=128, status='operating' },
	{ value=126, status='standing but not operating' }, { value=112, status='operating' },
	{ value=100, status='operating' }, { value=100, status='operating' },
	{ value=90, status='operating' },
}, 'rankOn')
ok(rows[1].rankOn == 1, 'first is 1st')
ok(rows[2].rankOn == 2, 'second is 2nd')
ok(rows[3].rankOn == nil and not rows[3].ranked, 'a non-operating row takes no rank')
ok(rows[4].rankOn == 3, 'ranking skips the unranked row, got ' .. tostring(rows[4].rankOn))
ok(rows[5].rankOn == 4 and rows[6].rankOn == 4, 'a tie shares a rank')
ok(rows[7].rankOn == 6, 'after a two-way tie the next is 6th, got ' .. tostring(rows[7].rankOn))

-- Ranked twice, into two fields, without either answer disturbing the other.
I.rank(rows, 'rankOff')
ok(rows[7].rankOn == 6 and rows[7].rankOff == 6, 'a second ranking leaves the first alone')

---------------------------------------------------------------- render
-- Everything exists except one flag file, so the "no flag, no red link" branch
-- is exercised by the main render. Module:RankingsTable memoises the lookup for
-- the life of the module, so this has to be set before the first call.
_G.TITLE_EXISTS = function(t) return t ~= 'File:X.svg' end

_G.FRAME.args = { record = 'coaster-height' }
local html = T.ranking(_G.FRAME)
ok(html:find('cp%-rk__lede'), 'renders a lede')
ok(html:find('The tallest roller coaster in the world is', 1, true), 'lede states the answer, and where')
ok(html:find('standing <span class="convertable%-length">162 metres</span> tall'),
	'lede phrases the figure per measure and keeps the conversion hook')
ok(html:find('cp%-rk__table'), 'renders the table')
ok(html:find('cp%-rk__row%-%-current'), 'marks the current holder')
ok(html:find('cp%-rk__row%-%-unranked'), 'marks the unranked row')
ok(html:find('cp%-rk__state%-%-transit'),
	'standing-but-not-operating groups as transit, not ended')
ok(html:find('standing but not operating', 1, true), 'in words, not an asterisk')
ok(not html:find('rankings%-notoperating'), 'no legacy asterisk classes')
-- A cell is Format.measurement's two spans, not a conversion template: the
-- unit recedes and UnitSelect rewrites each span in place. The lede above is
-- still the template, because prose wants one text node.
ok(html:find('126.5', 1, true), 'converted figure is rounded')
ok(html:find('cp%-rk__c%-%-value"><span class="convertable%-length" data%-unit="metric">'),
	'a value cell offers the converter its wrapper')
ok(html:find('<span class="cp%-value">162</span><span class="cp%-unit">&nbsp;m</span>'),
	'the cell splits number from unit')
ok(html:find('[[Intamin]]', 1, true), 'manufacturer column populated')
-- Where the figures come from is said once, by the feedback lines at the
-- foot; the line under the switchers that repeated it is gone.
ok(not html:find('cp%-rk__source'), 'no source line above the table')
ok(not html:find('Built from the infobox', 1, true), 'nor its words')

-- The way back, first thing on the page.
ok(html:find('cp-rk__back', 1, true) < html:find('cp-rk__lede', 1, true),
	'a link back to the portal, above the answer')
ok(html:find('[[Rankings portal|All rankings]]', 1, true), 'to the worldwide portal')

-- Several makers are one span each, so a phone can run them on one line.
local split = I.makers('[[Zamperla]] <br> [[Intamin]]')
ok(#split == 2 and split[1] == '[[Zamperla]]' and split[2] == '[[Intamin]]',
	'Cargo\'s <br> splits into makers')
ok(#I.makers('[[Intamin]]<br/>') == 1, 'a trailing break adds no empty maker')
ok(#I.makers(nil) == 0, 'no maker, no spans')
ok(html:find('<span class="cp-rk__maker">[[Intamin]]</span>', 1, true), 'each maker is a span')

-- The caption is the name, linked, and nothing more.
ok(html:find('cp-rk__figure-caption">[[Falcon\'s Flight|Falcon\'s Flight]]<', 1, true),
	'the photograph is captioned with the coaster\'s name')
ok(not html:find('cp%-rk__gaps'), 'no "Not yet ranked" block')
ok(not html:find('nil', 1, true), 'no stray nils')

-- optional columns were actually requested
local askedLocation = false
for _, q in ipairs(queries) do
	if q.fields and q.fields:find('Location = Location', 1, true) then askedLocation = true end
end
ok(askedLocation, 'Records asked for Location')

-- No query for what is missing: the page no longer counts it.
local gapQueries = 0
for _, q in ipairs(queries) do
	if q.where and q.where:find('Height_Metric IS NULL OR Height_Metric = 0', 1, true) then
		gapQueries = gapQueries + 1
	end
end
ok(gapQueries == 0, 'no gap count query; got ' .. gapQueries)

---------------------------------------------------------------- sanitiser
-- MediaWiki allows table, caption, tr, td and th inside a table and nothing
-- else. A <thead> is escaped to text and then foster-parented OUT of the table
-- by the HTML parser, which is how "<thead></thead><tbody></tbody>" came to be
-- printed above the table as words.
ok(not html:find('<thead', 1, true), 'no <thead>: the sanitiser would escape it')
ok(not html:find('<tbody', 1, true), 'no <tbody> either')
ok(html:find('cp%-rk__row%-%-head'), 'the header row is a classed <tr>')
-- Seven on the ranking -- the photo column has an empty one -- and six on the
-- history, which has no maker; each panel is both: the switch is two whole
-- answers, not one table with rows hidden.
ok(select(2, html:gsub('scope="col"', '')) == 26, 'seven headers on a ranking, six on a history, per panel')

---------------------------------------------------------------- the cut
-- A row that takes no rank still takes a row, so a limit of N used to end at
-- rank N-minus-the-unranked and look arbitrarily truncated.
local function row(n, ranked)
	return { value = n, ranked = ranked, rank = ranked and n or nil }
end
local kept = I.cut({ row(9,true), row(8,false), row(7,true), row(6,true), row(5,true) }, 3)
ok(#kept == 4, 'the cut counts ranked rows, not rows; got ' .. #kept)
ok(not kept[#kept].ranked == false, 'it ends on a ranked row')
ok(#I.cut({ row(9,true), row(8,true) }, 25) == 2, 'fewer rows than the limit is fine')
ok(#I.cut({}, 25) == 0, 'no rows, no cut')

---------------------------------------------------------------- country
ok(html:find('cp%-rk__c%-%-place'), 'the place column is still there')
ok(html:find('>Country<', 1, true), 'and it is headed Country, not Location')
ok(html:find('Saudi Arabia', 1, true), 'the country reaches the cell')
ok(html:find('cp%-rk__flag'), 'and carries its flag')
-- One lookup per distinct country, not per row: four of these rows are in the
-- USA or in a country with no flag file, and mw.title is an expensive call.
-- Three, not four: both panels carry Top Thrill 2 and only the including one
-- carries Superman, which is the shuttle. The count is the assertion that the
-- panels differ by exactly that row.
ok(select(2, html:gsub('File:USA%.svg', '')) == 3,
	'the flag is drawn per row, and the panels differ by the shuttle')
ok(not html:find('File:X%.svg'), 'a country with no flag file is skipped, not red-linked')
ok(not html:find('Al Muzahimiyah', 1, true) and not html:find('Ohio, USA', 1, true),
	'free-text Location does not')

---------------------------------------------------------------- the photograph
-- The hand-written pages open with a floated [[File:…|thumb]], which cannot
-- work inside .cp-rk: it is a flex column, and a float neither enters a flex
-- container nor lets one wrap round it. So it is a column of the head.
ok(html:find('cp%-rk__figure'), 'the record holder gets a photograph')

-- The "Showing" bar was counted on whether its targets EXISTED, so it stayed
-- invisible until someone wrote one of them -- which is the exact thing it is
-- there to prevent. It is counted on what is offered now.
ok(html:find('Showing', 1, true), 'the preset bar renders before its pages exist')
ok(html:find('Tallest wooden', 1, true), 'and names the cuts on offer')
-- Neither "Tallest shuttle roller coasters" nor "…including shuttles" is a
-- page. The first is a set nobody wants a page for; the second names no set at
-- all. Shuttles are a toggle on this page instead.
-- Neither "Tallest shuttle roller coasters" nor "…including shuttles" is a
-- page. Shuttles are a switch on THIS page.
ok(not html:find('Tallest shuttle', 1, true), 'no shuttle subclass page')
ok(not html:find('Including shuttles', 1, true), 'and no "including shuttles" page')

-- The control is Gadget:Segmented's, built in JS, because the sanitiser
-- strips <button> from wikitext — the same list that strips <thead>. Emitting
-- one from Lua is what broke the first attempt.
ok(not html:find('<button', 1, true), 'no <button>: the sanitiser would escape it')
ok(html:find('cp%-segmented__slot'), 'an empty slot for the gadget to fill')
ok(html:find('cp%-segmented__panel'), 'and the answers as panels')
ok(select(2, html:gsub('cp%-segmented__panel', '')) == 2, 'exactly two of them')

-- The feedback lines: once, after both panels, never inside one.
ok(select(2, html:gsub('cp%-rk__feedback', '')) == 1, 'one feedback block on a page with a switch')
local lastPanel, at = nil, 0
repeat lastPanel = at; at = html:find('cp-segmented__panel', at + 1, true) until not at
ok(html:find('cp-rk__feedback', 1, true) > lastPanel, 'and it follows the last panel')
ok(html:find('Spotted a wrong figure? Correct it on the attraction’s page', 1, true), 'says where data is fixed')
ok(html:find('[[Talk:Rankings portal|talk page]]', 1, true), 'and links this page\'s talk page')
do
	local saved = _G.FRAME.args
	_G.FRAME.args = { record = 'coaster-speed' }
	local plain = T.ranking(_G.FRAME)
	_G.FRAME.args = saved
	ok(not plain:find('cp%-segmented__panel') and select(2, plain:gsub('cp%-rk__feedback', '')) == 1,
		'a page without a switch carries it too')
end
ok(html:find('>Exclude<', 1, true) and html:find('>Include<', 1, true),
	'each under its own label, which is the no-JS reading order')
-- The row is labelled like the pill rows above it. The label follows the slot
-- so CSS can hide it with `:empty ~` while there is no control -- no :has().
local slotAt = html:find('cp-segmented__slot', 1, true)
local labelAt = html:find('cp-rk__toggle-label', 1, true)
ok(labelAt and slotAt < labelAt, 'the switch row is labelled, after its slot')
ok(html:find('aria-hidden="true">Shuttle coasters<', 1, true),
	'hidden from assistive tech, which has the tablist\'s own name')
ok(html:find('Superman: Escape From Krypton', 1, true), 'the shuttle is in one of them')
ok(html:find("File:Falcon's Flight 2025 01.jpg", 1, true), 'resolved through Module:LeadImage')
ok(html:find('the tallest roller coaster', 1, true), 'and a caption saying what it is')
ok(not html:find('|thumb', 1, true), 'not a floated thumb')

---------------------------------------------------------------- presets
-- A preset is the same record with a qualifier fixed. The renderer never knows
-- that material lives in Category1 or that shuttles are a Records option.
queries = {}
_G.FRAME.args = { record = 'coaster-height-wooden' }
local wooden = T.ranking(_G.FRAME)
ok(not wooden:find('is not computed from a column', 1, true), 'a preset renders a table')
local sawWooden = false
for _, q in ipairs(queries) do
	if q.where and q.where:find('Wooden', 1, true) then sawWooden = true end
end
ok(sawWooden, 'the wooden preset reaches the WHERE clause')
ok(wooden:find('The tallest wooden roller coaster in the world is', 1, true),
	'a preset\'s sentence names its own set')

-- "Roller coasters" is Class = roller, on every query the page makes; alpine
-- and powered are pages of their own that set the class over it.
local function classes(qs)
	local roller, other, bare = false, false, false
	for _, q in ipairs(qs) do
		if q.table == 'Roller_Coasters' and q.where and q.fields
			and (q.fields:find('= Value', 1, true)) then
			if q.where:find('Class = "roller"', 1, true) then roller = true
			elseif q.where:find('Class = "', 1, true) then other = true
			else bare = true end
		end
	end
	return roller, other, bare
end
local roller, other, bare = classes(queries)
ok(roller and not other and not bare, 'a wooden page is still roller coasters only')

queries = {}
_G.FRAME.args = { record = 'coaster-length-alpine' }
local alpine = T.ranking(_G.FRAME)
roller, other, bare = classes(queries)
ok(other and not roller and not bare, 'the alpine page asks for alpine, not roller')
-- The driver answers height queries only, so this is the empty sentence.
ok(alpine:find('alpine coaster in the world', 1, true), 'and calls them alpine coasters')
ok(alpine:find('Longest powered', 1, true), 'the powered page is offered beside it')

queries = {}
_G.FRAME.args = { record = 'coaster-height-shuttles' }
T.ranking(_G.FRAME)
local shuttleArm = false
for _, q in ipairs(queries) do
	if q.where and q.where:find('Shuttle', 1, true) then shuttleArm = true end
end
ok(not shuttleArm, 'the shuttles preset drops the measure exclusion')

-- The parent keeps it. Its page offers the toggle, so the rows are read once
-- with the exclusion lifted and it is applied in Lua -- the first panel, the
-- page's default, is the one without shuttles, table and history alike.
queries = {}
_G.FRAME.args = { record = 'coaster-height' }
local parent = T.ranking(_G.FRAME)
local firstAt = parent:find('cp-segmented__panel', 1, true)
local secondAt = firstAt and parent:find('cp-segmented__panel', firstAt + 1, true)
local defaultPanel = firstAt and secondAt and parent:sub(firstAt, secondAt) or ''
ok(defaultPanel:find('>Exclude<', 1, true), 'the default panel is the excluding one')
ok(not defaultPanel:find('Superman', 1, true) and not defaultPanel:find('Tower of Terror', 1, true),
	'and the parent record keeps the exclusion, in its table and its history')
_G.FRAME.args = { record = 'coaster-height' }

---------------------------------------------------------------- history render
ok(html:find('cp%-rk__history'), 'the page tells the succession')
ok(html:find('>History<', 1, true), 'under its own heading')
ok(select(2, html:gsub('cp%-rk__c%-%-held', '')) >= 8, 'one row per reign')
ok(html:find('May 1989 – May 1994', 1, true), 'dates read as month and year')
ok(html:find('– present', 1, true), 'and the current reign runs to the present')
ok((html:match('cp%-rk__table%-%-history.-</table>') or ''):find('cp%-rk__row%-%-current'),
	'the current holder is marked in the history')

-- Heading and list, nothing else. Every paragraph that used to sit around it
-- explained why the list counted what the table did not, and the list now uses
-- the page's own definition.
ok(not html:find('The succession counts', 1, true), 'no note about what it counts')
ok(not html:find('cp%-rk__aside'), 'no aside')
ok(not html:find('closed with no recorded closing date', 1, true), 'no footnote')
ok(not html:find('· shuttle', 1, true), 'nothing is marked; the panel says which list you are on')

-- One succession per panel, so both are in the markup and neither explains
-- itself: a toggle cannot go back to the database, and the page is
-- parser-cached anyway.
ok(select(2, html:gsub('cp%-rk__table%-%-history', '')) == 2, 'one succession per panel')
ok(html:find('Tower of Terror', 1, true), 'the shuttle-inclusive one names them')

---------------------------------------------------------------- succession
-- Module:Records.succession against real heights and dates. The answer to
-- check against is the wiki's own hand-written list on Tallest roller coasters.
local R = dofile('Records.lua')
local Scope = require('Module:Scope')
-- includeExcluded, because the fixture's known answer is the shuttle-inclusive
-- one the wiki's hand-written page carries. The DEFAULT is now the other way.
local reigns, meta = R.succession(Scope.new{},
	{ table = 'Roller_Coasters', measure = 'height', includeExcluded = true })

local function names(list)
	local out = {}
	for _, r in ipairs(list) do table.insert(out, r.name) end
	return table.concat(out, ' → ')
end

local EXPECTED = 'Moonsault Scramble → Fujiyama → Tower of Terror II → '
	.. 'Superman: Escape From Krypton → Top Thrill 2 → Kingda Ka → Top Thrill 2 → '
	.. "Falcon's Flight"
ok(names(reigns) == EXPECTED, 'the succession matches the hand-written one\n    got: ' .. names(reigns))

-- The reclaim is the whole reason this is a sweep over closings and not a
-- running maximum over opening dates: Kingda Ka was demolished in Nov 2024 and
-- Top Thrill 2 held the record again for thirteen months.
local reclaim = reigns[7]
ok(reclaim and reclaim.name == 'Top Thrill 2', 'Top Thrill 2 takes the record back')
ok(reclaim and reclaim.from.date == '2024-11-10', "on the day Kingda Ka's closure is recorded")
ok(reclaim and reclaim.to and reclaim.to.date == '2025-12-31', 'until Falcon\'s Flight opens')
ok(reigns[6] and reigns[6].to and reigns[6].to.date == '2024-11-10',
	"and Kingda Ka's reign ends there, not when Falcon's Flight opened")

ok(reigns[#reigns].current == true, 'the last reign is the current one')
ok(reigns[#reigns].to == nil, 'and has no end date')
ok(reigns[1].from.date == '1983-06-24', 'the first reign starts when it opened')

-- A year-only date must never print as a January, so precision rides along.
ok(reigns[2].from.precision == 2, "Fujiyama's month-only opening keeps its precision")

-- Ended with no closing date cannot be placed on a timeline.
ok(meta.unplaceable == 1, 'the undateable row is set aside and counted')
ok(not names(reigns):find('Lost Coaster'), 'and never reaches the list')

-- THE DEFAULT is the page's own definition, which excludes shuttles: a page
-- that ranks by one definition of "tallest" and tells the history of another
-- contradicts itself. A rider never reaches the top of a shuttle's spike.
local standard = R.succession(Scope.new{}, { table = 'Roller_Coasters', measure = 'height' })
ok(not names(standard):find('Tower of Terror'), 'the default succession drops shuttles')
ok(not names(standard):find('Moonsault'), 'all of them, not just the famous two')
ok(names(standard):find('Magnum XL%-200'), 'and promotes whoever was behind them')
ok(names(standard):find("Falcon's Flight"), 'the current holder is unchanged')
ok(#standard ~= #reigns, 'so it is a different succession, not the same one shorter')

---------------------------------------------------------------- past stints
-- An attraction's own Opened and Closed are its CURRENT stint's. Earlier parks
-- live in Roller_Coaster_Past_Locations, and a coaster could hold a record at
-- one of them: this one stood 75 m at its first park from 1990 to mid-1995.
local function stintQueries(qs)
	local out = {}
	for _, q in ipairs(qs) do
		if q.table and q.table:find('Past_Locations', 1, true) then table.insert(out, q) end
	end
	return out
end

queries = {}
_G.PAST_STINTS = {
	{ Page = 'Wanderer', Name = 'Wanderer', StintName = 'Big Traveller', Ordering = '1',
	  Value = '75', Raw = '75', Units = 'metric', Opened = '1990-01-01', Opened__precision = '3',
	  Closed = '1995-06-01', Closed__precision = '1', Category1 = 'Steel' },
	-- Closed on a year-only 1 January before a dated opening: no timeline.
	{ Page = 'Muddled', Name = 'Muddled', StintName = '', Ordering = '1',
	  Value = '300', Raw = '300', Units = 'metric', Opened = '2022-01-21', Opened__precision = '1',
	  Closed = '2022-01-01', Closed__precision = '3', Category1 = 'Steel' },
	-- Over, but nobody recorded when: set aside, as an ended row is.
	{ Page = 'Unknown End', Name = 'Unknown End', StintName = '', Ordering = '1',
	  Value = '300', Raw = '300', Units = 'metric', Opened = '1985-01-01', Opened__precision = '3',
	  Closed = '', Category1 = 'Steel' },
}
local moved, movedMeta = R.succession(Scope.new{},
	{ table = 'Roller_Coasters', measure = 'height', includeExcluded = true })
-- The join, then one unjoined read for the precisions it cannot carry.
ok(#stintQueries(queries) == 2, 'past stints are asked for, and their precisions')
ok(names(moved):find('Moonsault Scramble → Big Traveller → Moonsault Scramble → Fujiyama', 1, true),
	'a past stint takes the record and hands it back when it closes\n    got: ' .. names(moved))
ok(moved[2] and moved[2].page == 'Wanderer', 'under the name it had there, linking to the article')
ok(moved[2] and moved[2].from.precision == 3, 'a year-only stint opening keeps its precision')
ok(not names(moved):find('Muddled', 1, true), 'a stint that closes before it opens never reigns')
ok(not names(moved):find('Unknown End', 1, true), 'nor does a past stint with no closing date')
ok(movedMeta.unplaceable == 3, 'both are set aside and counted; got ' .. tostring(movedMeta.unplaceable))

local q = stintQueries(queries)[1]
local precisionRead = stintQueries(queries)[2]
ok(precisionRead and precisionRead.table == 'Roller_Coaster_Past_Locations'
	and precisionRead.fields:find('Opened__precision = OpenedPrec', 1, true)
	and precisionRead.where:find('"Wanderer"', 1, true),
	'precisions come from the stint table alone, for the pages the join found')
ok(q and q.where:find('P._pageNamespace = 0', 1, true) and q.where:find('R._pageNamespace = 0', 1, true),
	'both sides of the join carry the namespace guard')
ok(q and q.fields:find('P.Opened = Opened', 1, true) and q.fields:find('R.Name = Name', 1, true),
	'columns both tables carry are qualified')
ok(q and not q.fields:find('__precision', 1, true),
	'no precision field is asked for: Cargo refuses one through an alias')

-- Where and when come from the stint: a European scope asks the stint's
-- Country, not the country the coaster is in now.
queries = {}
R.succession(Scope.new{ country = { 'UK', 'France' }, label = 'Europe' },
	{ table = 'Roller_Coasters', measure = 'height' })
q = stintQueries(queries)[1]
ok(q and q.where:find('P.Country = "UK"', 1, true), 'a region filters the stint\'s own country')
ok(q and not q.where:find('R.Country', 1, true), 'not the current one')
-- What it is comes from the attraction.
queries = {}
R.succession(Scope.new{ propulsion = 'roller' }, { table = 'Roller_Coasters', measure = 'height' })
q = stintQueries(queries)[1]
ok(q and q.where:find('R.Class = "roller"', 1, true), 'class is the attraction\'s')
-- A stint has no status of its own, so a status scope cannot be asked of one.
queries = {}
R.succession(Scope.new{ status = 'operating' }, { table = 'Roller_Coasters', measure = 'height' })
ok(#stintQueries(queries) == 0, 'a scope a stint cannot answer asks no stint query')

-- One coaster moving straight from one park to the next, still the tallest
-- thing standing, is one reign and not two.
_G.CURRENT_STINTS = {
	{ Page = 'Mover', Name = 'Mover', Value = '50', Raw = '50', Opened = '2001-05-01',
	  OpenedPrec = '1', Closed = '', Status = 'operating', Category1 = 'Steel' },
	{ Page = 'Other', Name = 'Other', Value = '40', Raw = '40', Opened = '1990-01-01',
	  OpenedPrec = '3', Closed = '', Status = 'operating', Category1 = 'Steel' },
}
_G.PAST_STINTS = {
	{ Page = 'Mover', Name = 'Mover', StintName = '', Ordering = '1', Value = '50', Raw = '50',
	  Opened = '1995-04-01', Opened__precision = '1', Closed = '2001-05-01', Closed__precision = '1',
	  Category1 = 'Steel' },
}
local onward = R.succession(Scope.new{}, { table = 'Roller_Coasters', measure = 'height' })
ok(names(onward) == 'Other → Mover', 'a move straight to the next park is one reign; got ' .. names(onward))
ok(onward[2] and onward[2].from.date == '1995-04-01' and onward[2].current,
	'running from its first opening to the present')

-- A scope whose last holder has gone has no incumbent.
_G.CURRENT_STINTS = {}
_G.PAST_STINTS = {
	{ Page = 'Gone', Name = 'Gone', StintName = '', Ordering = '1', Value = '50', Raw = '50',
	  Opened = '1995-04-01', Opened__precision = '1', Closed = '2001-05-01', Closed__precision = '1',
	  Category1 = 'Steel' },
}
local gone = R.succession(Scope.new{}, { table = 'Roller_Coasters', measure = 'height' })
ok(#gone == 1 and not gone[1].current, 'a holder that left the scope is not current')
_G.CURRENT_STINTS, _G.PAST_STINTS = nil, nil

-- Both answers to the shuttle toggle come from ONE read of each table.
queries = {}
local both = R.successions(Scope.new{}, { table = 'Roller_Coasters', measure = 'height' })
local reads = 0
for _, one in ipairs(queries) do
	if one.fields and one.fields:find('Opened = Opened', 1, true) then reads = reads + 1 end
end
ok(reads == 2, 'one current read and one stint read for both answers; got ' .. reads)
ok(names(both[true]) == EXPECTED, 'the shuttle-inclusive answer is unchanged')
ok(names(both[false]) == names(standard), 'and so is the default one')

-- Oldest-in-operation orders ascending; a succession of it is meaningless.
local none = R.succession(Scope.new{}, { table = 'Roller_Coasters', measure = 'opened' })
ok(#none == 0, 'an ascending measure has no succession')

---------------------------------------------------------------- switchers
_G.TITLE_EXISTS = function(t) return t == 'Tallest roller coasters (Europe)'
	or t == 'Tallest roller coasters (North America)' or t == 'Tallest roller coasters' end
queries = {}
_G.FRAME.args = { record = 'coaster-height', region = 'europe' }
local euro = T.ranking(_G.FRAME)
ok(euro:find('cp%-rk__nav'), 'regional page has a region nav')
-- A segmented track IS on this page now — the shuttle toggle — so the check is
-- that the REGION nav is not one. Separate pills navigate, a joined track
-- changes the page under you, and the shapes are what say which.
ok(euro:find('t%-pagenav__list'), 'the region nav is separate pills')
ok(not euro:find('t%-segmented'), 'no segmented track in the markup at all')
ok(euro:find('cp%-segmented__slot'), 'the one switch on the page is a slot the gadget fills')
ok(euro:find('t%-pagenav__opt%-%-current'), 'current region marked')
ok(euro:find('aria%-current'), 'and marked for assistive tech')
ok(euro:find('[[Tallest roller coasters (Oceania)|Oceania]]', 1, true), 'a region with no article links anyway; MediaWiki reds it')
ok(not euro:find('t%-pagenav__opt%-%-absent'), 'no existence lookup decides the pill')
ok(euro:find('Oceania', 1, true), 'the missing region is still named')
ok(not euro:find('Albania', 1, true), 'no copy recites the continent\'s countries')
ok(euro:find('The tallest roller coaster in Europe is', 1, true), 'the lede names the region')
-- Straight to the regional portal, whether or not it exists yet.
ok(euro:find('[[Rankings portal (Europe)|All rankings in Europe]]', 1, true), 'back to the regional portal, no existence lookup')
local scoped = false
for _, q in ipairs(queries) do
	if q.where and q.where:find('Country', 1, true) then scoped = true end
end
ok(scoped, 'regional page scopes its query')

---------------------------------------------------------------- units on a page
_G.TITLE_EXISTS = function() return true end
_G.EXPANDED = {}
_G.FRAME.args = { record = 'coaster-height', country = 'USA' }
local us = T.ranking(_G.FRAME)
ok(us:find('The tallest roller coaster in the United States is', 1, true), 'a known country is named in full, with "the"')
local sawFeet, sawMetres = false, false
for _, e in ipairs(_G.EXPANDED) do
	if e.title == 'Feet' then sawFeet = true end
	if e.title == 'Metres' then sawMetres = true end
end
ok(sawFeet and not sawMetres, 'a USA page is written in feet throughout')
_G.FRAME.args = { record = 'coaster-height', region = 'europe' }
ok(T.ranking(_G.FRAME):find('[[Rankings portal (Europe)|All rankings in Europe]]', 1, true),
	'a regional page links to its own portal once that exists')
_G.FRAME.args = { record = 'coaster-height', country = 'USA' }
ok(us:find('in USA', 1, true) or us:find('USA', 1, true), 'US page names its scope')

_G.EXPANDED = {}
_G.FRAME.args = { record = 'coaster-height', region = 'north-america' }
T.ranking(_G.FRAME)
local naMetres = false
for _, e in ipairs(_G.EXPANDED) do if e.title == 'Metres' then naMetres = true end end
ok(naMetres, 'North America is metric -- a continent is not a country')


---------------------------------------------------------------- countries
-- A country is a tier below the continents: its own pages, titled
-- "<page> in <name>", reached from a Country bar.
local Reg = dofile('RankingsRegistry.lua')
ok(Reg.countryPageFor('coaster-height', 'united-states') == 'Tallest roller coasters in the United States',
	'a country page is titled "<page> in the <country>"')
ok(Reg.countryPageFor('coaster-height-wooden', 'united-kingdom') == 'Tallest wooden roller coasters in the United Kingdom',
	'a preset takes its parent\'s countries')
ok(Reg.countryPageFor('coaster-drop', 'united-kingdom') == nil, 'drops have no UK page: 10 figures is not a ranking')
ok(Reg.countryPageFor('coaster-drop', 'united-states') ~= nil, 'drops have a US page')
ok(Reg.countryPageFor('coaster-gforce', 'united-states') == nil, 'a record with no countries has no country pages')
ok(Reg.country('UK') and Reg.country('UK').key == 'united-kingdom', 'a country is found by its Cargo value too')
ok(Reg.country('Germany') == nil, 'a country without pages is unknown to the registry')

local function bar(html, label)
	local s = html:find('<span class="t-pagenav__label">' .. label .. '</span>', 1, true)
	if not s then return nil end
	return html:sub(s, (html:find('</div>', s, true) or #html))
end

_G.TITLE_EXISTS = function() return true end
queries = {}
_G.FRAME.args = { record = 'coaster-height', country = 'united-kingdom' }
local uk = T.ranking(_G.FRAME)
ok(uk:find('The tallest roller coaster in the United Kingdom is', 1, true), 'the UK page names its scope')
-- The first query is the ranking; the succession's reads after it take every row.
local rankingQuery = queries[1] or {}
local ukScoped = (rankingQuery.where or ''):find('Country = "UK"', 1, true) ~= nil
	and tonumber(rankingQuery.limit) == 2 * T._internal.REGIONAL_LIMIT
ok(ukScoped, 'a country page filters on the Cargo value and keeps the regional row limit')
local countries = bar(uk, 'Country')
ok(countries and countries:find('aria-current="page">United Kingdom', 1, true)
	and not countries:find('United States', 1, true),
	'the Country row marks this country and offers only its continent\'s countries')
local regions = bar(uk, 'Region')
ok(regions and not regions:find('aria-current', 1, true)
	and regions:find('[[Tallest roller coasters|Worldwide]]', 1, true),
	'on a country page no region is the page, and Worldwide links back')
ok(regions and regions:find('t-pagenav__opt cp-rk__opt--within">[[Tallest roller coasters (Europe)|Europe]]', 1, true),
	'its continent is marked as the place that holds it, and still links up')
ok(uk:find('Region</span>', 1, true) < uk:find('Country</span>', 1, true),
	'the Country row sits under the Region bar')
local showing = bar(uk, 'Showing')
ok(showing and showing:find('[[Tallest wooden roller coasters in the United Kingdom|Wooden]]', 1, true),
	'the preset bar stays in the country')
ok(showing and not showing:find('duelling', 1, true),
	'a preset absent in the country is not offered there')
_G.FRAME.args = { record = 'coaster-height', country = 'united-states' }
local usShowing = bar(T.ranking(_G.FRAME), 'Showing')
ok(usShowing and usShowing:find('[[Tallest duelling roller coasters in the United States|Duelling]]', 1, true),
	'the same preset is still offered where it is not absent')

_G.FRAME.args = { record = 'coaster-height', region = 'europe' }
local euroBar = bar(T.ranking(_G.FRAME), 'Country')
ok(euroBar and euroBar:find('United Kingdom', 1, true) and not euroBar:find('United States', 1, true),
	'a continent offers only its own countries')
_G.FRAME.args = { record = 'coaster-height', region = 'asia' }
ok(bar(T.ranking(_G.FRAME), 'Country') == nil, 'a continent with no country pages has no Country bar')
_G.FRAME.args = { record = 'coaster-height' }
local world = T.ranking(_G.FRAME)
ok(bar(world, 'Country') == nil, 'worldwide has no Country row: countries sit under their continent')
local worldRegions = bar(world, 'Region')
ok(worldRegions and not worldRegions:find('cp-rk__opt--within', 1, true), 'worldwide marks no continent as holding it')
_G.FRAME.args = { record = 'coaster-height', region = 'north-america' }
local naBar = bar(T.ranking(_G.FRAME), 'Country')
ok(naBar and naBar:find('[[Tallest roller coasters in the United States|United States]]', 1, true)
	and not naBar:find('aria-current', 1, true),
	'North America offers the United States, with nothing current')

-------------------------------------------------------------- ranking bar
-- Sideways between records, staying in the place.
_G.FRAME.args = { record = 'coaster-height', country = 'united-states' }
local usHtml = T.ranking(_G.FRAME)
local usRank = bar(usHtml, 'Ranking')
ok(usRank and usRank:find('aria-current="page">Tallest', 1, true)
	and usRank:find('[[Fastest roller coasters in the United States|Fastest]]', 1, true)
	and usRank:find('[[Steepest roller coaster drops in the United States|Steepest drop]]', 1, true),
	'a country page links its other records in the same country')
ok(usHtml:find('Ranking</span>', 1, true) < usHtml:find('Region</span>', 1, true),
	'the Ranking bar comes first')
ok(usRank and not usRank:find('g-force', 1, true), 'a record with no page in this place is not offered')
local ukRank = bar(uk, 'Ranking')
ok(ukRank and ukRank:find('[[Oldest roller coasters in operation in the United Kingdom|Oldest]]', 1, true)
	and not ukRank:find('Biggest drop', 1, true) and not ukRank:find('Steepest', 1, true),
	'the UK is offered only the records it has pages for')
_G.FRAME.args = { record = 'coaster-height', region = 'europe' }
local euRank = bar(T.ranking(_G.FRAME), 'Ranking')
ok(euRank and euRank:find('[[Tallest roller coaster drops (Europe)|Biggest drop]]', 1, true),
	'a continent page stays in the continent')
_G.FRAME.args = { record = 'coaster-height' }
local wRank = bar(T.ranking(_G.FRAME), 'Ranking')
ok(wRank and wRank:find('[[Highest g-force on a roller coaster|Highest g-force]]', 1, true)
	and not wRank:find('vertical loop', 1, true),
	'worldwide offers every computed record, and no hand-written one')
_G.FRAME.args = { record = 'coaster-height-wooden', country = 'united-kingdom' }
local cutRank = bar(T.ranking(_G.FRAME), 'Ranking')
ok(cutRank and cutRank:find('aria-current="true">Tallest', 1, true)
	and cutRank:find('[[Fastest wooden roller coasters in the United Kingdom|Fastest]]', 1, true)
	and cutRank:find('[[Most inversions on a roller coaster in the United Kingdom|Most inversions]]', 1, true),
	'a preset keeps its cut where one exists here, and falls back to the whole list where it is absent')
_G.FRAME.args = { record = 'coaster-length-alpine', region = 'europe' }
local alpRank = bar(T.ranking(_G.FRAME), 'Ranking')
ok(alpRank and alpRank:find('[[Tallest roller coasters (Europe)|Tallest]]', 1, true),
	'a cut nothing else has falls back to the whole list')
_G.FRAME.args = { record = 'coaster-drop', country = 'united-states' }
local dropBar = bar(T.ranking(_G.FRAME), 'Country')
ok(dropBar and dropBar:find('aria-current="page">United States', 1, true),
	'a record in one country still shows where the reader is')

_G.FRAME.args = { record = 'coaster-height', country = 'Spain' }
ok(T.ranking(_G.FRAME):find('The tallest roller coaster in Spain is', 1, true),
	'a country the registry does not know still filters and reads as entered')

---------------------------------------------------------------- the holder
-- The sentence and the photograph name the first row that takes a rank. Kingda
-- Ka tops North America at 139 m and was demolished in 2024; the page said it
-- was the tallest roller coaster there, beside its photograph.
_G.TITLE_EXISTS = function() return true end
_G.RANKED_ROWS = {
	{ Country='USA', Page='Kingda Ka', Name='Kingda Ka', Park='[[Six Flags Great Adventure]]',
	  Status='defunct', Units='imperial', Manufacturer='[[Intamin]]', Raw='456', Value='138.98879555236' },
	{ Country='USA', Page='Top Thrill 2', Name='Top Thrill 2', Park='[[Cedar Point]]',
	  Status='operating', Units='imperial', Manufacturer='[[Intamin]]', Raw='420', Value='128',
	  Image="Falcon's Flight 2025 01.jpg" },
}
_G.FRAME.args = { record = 'coaster-height', region = 'north-america' }
local na = T.ranking(_G.FRAME)
ok(na:find('is [[Top Thrill 2|Top Thrill 2]] at', 1, true), 'the lede names the first RANKED row')
ok(not na:find('is [[Kingda Ka', 1, true), 'not a demolished one above it')
ok(na:find('cp-rk__figure-caption">[[Top Thrill 2|Top Thrill 2]]<', 1, true),
	'and so does the photograph')
ok(na:find('Kingda Ka', 1, true) and na:find('cp%-rk__row%-%-unranked'),
	'the demolished row is still in the table, unranked')

_G.RANKED_ROWS = { _G.RANKED_ROWS[1] }
local nobody = T.ranking(_G.FRAME)
ok(nobody:find('No operating roller coaster in North America has a recorded figure', 1, true),
	'a list with no operating row says so rather than naming a defunct one')
ok(not nobody:find('cp-rk__figure', 1, true), 'and has no photograph')
_G.RANKED_ROWS = nil

---------------------------------------------------------------- the sentence
-- The label is a card heading. "The most inversions roller coaster" is what
-- using it as an adjective produced.
queries = {}
_G.FRAME.args = { record = 'coaster-inversions' }
local inv = T.ranking(_G.FRAME)
ok(inv:find('The roller coaster with the most inversions in the world is [[The Smiler', 1, true),
	'the inversions sentence is English')
ok(not inv:find('most inversions roller coaster', 1, true), 'not the label as an adjective')
ok(inv:find('the roller coaster with the most inversions', 1, true),
	'the photograph\'s alt text says the same')

-- Track or rider is an argument about the measure, so it switches in place.
ok(select(2, inv:gsub('cp%-segmented__panel', '')) == 2, 'two answers, one per way of counting')
ok(inv:find('>Track<', 1, true) and inv:find('>Rider<', 1, true), 'labelled Track and Rider')
ok(inv:find('aria-hidden="true">Counted by<', 1, true), 'the switch row is labelled')
local cut1 = inv:find('cp-segmented__panel', 1, true)
local cut2 = cut1 and inv:find('cp-segmented__panel', cut1 + 1, true)
ok(cut2 and not inv:sub(cut1, cut2):find('Eejanaika', 1, true),
	'the default panel counts the track, where Eejanaika has three')
ok(cut2 and inv:sub(cut2):find('Eejanaika', 1, true), 'the rider panel has it at fourteen')
local riderAsked = false
for _, q in ipairs(queries) do
	if q.fields and q.fields:find('IF(Rider_Inversions', 1, true) then riderAsked = true end
end
ok(riderAsked, 'the rider panel orders on the rider expression')

-- Fixed by the page, it is not offered.
_G.FRAME.args = { record = 'coaster-inversions', inversionsCounted = 'rider' }
local riderOnly = T.ranking(_G.FRAME)
ok(not riderOnly:find('cp-segmented__panel', 1, true), 'a page that fixes the count offers no switch')
ok(riderOnly:find('inverting its riders', 1, true), 'and says how it counted')

-- Figures are never preceded by an article: UnitSelect rewrites the number.
ok(not T.ranking({ args = { record = 'coaster-drop' }, expandTemplate = _G.FRAME.expandTemplate,
	extensionTag = _G.FRAME.extensionTag }):find('with a ', 1, true), 'no "with a <figure> drop"')

---------------------------------------------------------------- oldest
-- "In operation" is the title's promise. At every lifecycle the oldest fifty
-- ever built are defunct, and the page ranked none of them.
queries = {}
_G.FRAME.args = { record = 'coaster-oldest' }
T.ranking(_G.FRAME)
-- Standing but not operating is asked for too, and shown unranked.
local oldestWhere
for _, q in ipairs(queries) do
	if q.fields and q.fields:find('Opened = Raw', 1, true) then oldestWhere = q.where end
end
ok(oldestWhere and oldestWhere:find('"operating"', 1, true), 'the oldest page asks for operating coasters')
ok(oldestWhere and oldestWhere:find('"standing but not operating"', 1, true), 'and standing but not operating ones')
ok(oldestWhere and not oldestWhere:find('"defunct"', 1, true), 'but never defunct ones')
-- Split by continent: the region bar appears, and a continent keeps the same
-- standing-only promise.
_G.FRAME.args = { record = 'coaster-oldest' }
ok(T.ranking(_G.FRAME):find('(Asia)|Asia]]', 1, true), 'the oldest page offers its continents')
queries = {}
_G.FRAME.args = { record = 'coaster-oldest', region = 'europe' }
T.ranking(_G.FRAME)
local europeWhere
for _, q in ipairs(queries) do
	if q.fields and q.fields:find('Opened = Raw', 1, true) then europeWhere = q.where end
end
ok(europeWhere and europeWhere:find('"standing but not operating"', 1, true)
	and not europeWhere:find('"defunct"', 1, true), 'a continent asks for standing coasters only')

---------------------------------------------------------------- water slides
queries = {}
_G.FRAME.args = { record = 'slide-height' }
T.ranking(_G.FRAME)
local slideLimit
for _, q in ipairs(queries) do
	if q.table == 'Water_Slides' and q.fields and q.fields:find('= Value', 1, true)
		and not q.fields:find('Opened', 1, true) then
		slideLimit = q.limit
	end
end
ok(slideLimit == '20', 'water slides show ten, over-fetched to twenty; got ' .. tostring(slideLimit))
_G.FRAME.args = { record = 'slide-height', limit = '5' }
queries = {}
T.ranking(_G.FRAME)
slideLimit = nil
for _, q in ipairs(queries) do
	if q.table == 'Water_Slides' and q.fields and q.fields:find('= Value', 1, true)
		and not q.fields:find('Opened', 1, true) then
		slideLimit = q.limit
	end
end
ok(slideLimit == '10', '|limit= still overrides; got ' .. tostring(slideLimit))

---------------------------------------------------------------- regional cap
-- A continent's ranking stops at ten; a page's own |limit= still wins, and a
-- record's smaller limit is never raised. Over-fetched twice, as above.
local function fetched(args, tbl)
	_G.FRAME.args = args
	queries = {}
	T.ranking(_G.FRAME)
	local got
	for _, q in ipairs(queries) do
		if q.table == tbl and q.fields and q.fields:find('= Value', 1, true)
			and not q.fields:find('Opened', 1, true) then
			got = q.limit
		end
	end
	return got
end
local got = fetched({ record = 'coaster-height' }, 'Roller_Coasters')
ok(got == '50', 'worldwide shows twenty-five; got ' .. tostring(got))
got = fetched({ record = 'coaster-height', region = 'europe' }, 'Roller_Coasters')
ok(got == '20', 'a continent shows ten; got ' .. tostring(got))
got = fetched({ record = 'coaster-height-wooden', region = 'europe' }, 'Roller_Coasters')
ok(got == '20', 'so does a preset\'s continent; got ' .. tostring(got))
got = fetched({ record = 'coaster-height', region = 'europe', limit = '15' }, 'Roller_Coasters')
ok(got == '30', '|limit= overrides the cap; got ' .. tostring(got))
got = fetched({ record = 'slide-height', region = 'europe' }, 'Water_Slides')
ok(got == '20', 'slides stay at ten in a continent; got ' .. tostring(got))
ok(T._internal.REGIONAL_LIMIT == 10, 'the cap is ten')

---------------------------------------------------------------- qualifier arguments
-- |material=wooden on the parent is the wooden preset's page, switchers and all.
local function whereHas(qs, text)
	for _, q in ipairs(qs) do
		if q.where and q.where:find(text, 1, true) then return true end
	end
	return false
end

queries = {}
_G.FRAME.args = { record = 'coaster-speed', material = 'wooden' }
local fastWood = T.ranking(_G.FRAME)
ok(whereHas(queries, 'Wooden'), '|material=wooden reaches the WHERE clause')
ok(fastWood:find('aria-current="page">Wooden<', 1, true),
	'and the page is the Fastest wooden preset, marked current')
ok(fastWood:find('wooden roller coaster in the world', 1, true), 'in the preset\'s noun')

_G.FRAME.args = { record = 'coaster-height', material = 'wooden', region = 'europe' }
local tallWood = T.ranking(_G.FRAME)
ok(tallWood:find('aria-current="page">Wooden<', 1, true),
	'record=coaster-height|material=wooden is the same page as the preset')
ok(tallWood:find('[[Tallest wooden roller coasters (Asia)|Asia]]', 1, true),
	'its region switcher offers the preset\'s regions, not the parent\'s')
ok(not tallWood:find('[[Tallest roller coasters (Asia)|Asia]]', 1, true), 'and not the parent\'s')

queries = {}
_G.FRAME.args = { record = 'coaster-height', material = 'steel' }
local steel = T.ranking(_G.FRAME)
ok(whereHas(queries, 'Steel'), 'a cut no preset names still reaches the query')
ok(steel:find('The tallest steel roller coaster in the world is', 1, true), 'and is named from its qualifier')
ok(not steel:find('t-pagenav__list', 1, true), 'with no pages to switch between, no switchers')

queries = {}
_G.FRAME.args = { record = 'coaster-height', material = 'granite', inversions = 'some' }
T.ranking(_G.FRAME)
ok(not whereHas(queries, 'granite') and not whereHas(queries, 'Granite'), 'an unknown option is ignored')
ok(not whereHas(queries, 'Track_Inversions >'), 'as is a qualifier the record does not list')

---------------------------------------------------------------- ties
-- Equalling a record is not taking it. Each 97° coaster used to take steepest
-- from the last, in alphabetical order of their titles.
_G.CURRENT_STINTS = {
	{ Page='Vild-Svinet', Name='Vild-Svinet', Value='97', Raw='97', Opened='2003-05-16', OpenedPrec='1',
	  Closed='2008-07-04', ClosedPrec='1', Status='defunct', Category1='Steel' },
	{ Page='Typhoon', Name='Typhoon', Value='97', Raw='97', Opened='2004-04-10', OpenedPrec='1',
	  Closed='', Status='operating', Category1='Steel' },
	{ Page='Rage', Name='Rage', Value='97', Raw='97', Opened='2007-02-10', OpenedPrec='1',
	  Closed='', Status='operating', Category1='Steel' },
	{ Page='Steel Hawg', Name='Steel Hawg', Value='111', Raw='111', Opened='2008-07-05', OpenedPrec='1',
	  Closed='', Status='operating', Category1='Steel' },
}
_G.PAST_STINTS = {}
local tied = R.succession(Scope.new{}, { table = 'Roller_Coasters', measure = 'height' })
ok(names(tied) == 'Vild-Svinet → Typhoon → Steel Hawg',
	'a tie never takes the record; the longest-standing equal inherits it\n    got: ' .. names(tied))
ok(tied[2] and tied[2].from.date == '2008-07-04', 'on the day the holder left')
_G.CURRENT_STINTS, _G.PAST_STINTS = nil, nil

---------------------------------------------------------------- notes
-- Keyed by page name, never by rank, and written in the row: the footnote
-- marker the hand-written pages use is the asterisk-and-key again.
_G.TITLE_EXISTS = function() return true end
_G.WARNINGS = {}
_G.FRAME.args = { record = 'coaster-height',
	['note-Red Force'] = 'Measured to the top of the tower.',
	['note-superman'] = 'Riders never reach the top of the spike.' }
local noted = T.ranking(_G.FRAME)
ok(noted:find('<span class="cp-rk__note">Measured to the top of the tower.</span>', 1, true),
	'a note is written in its row')
ok(select(2, noted:gsub('Measured to the top of the tower', '')) == 2,
	'in every panel the row appears in')
ok(noted:find('Riders never reach the top of the spike.', 1, true),
	'a note matches however the page name was typed, and in the panel that has the row')
ok(#_G.WARNINGS == 0 and not noted:find('unmatched notes', 1, true), 'nothing to report when every note lands')

_G.FRAME.args = { record = 'coaster-height', ['note-Red Forse'] = 'A typo.' }
local typo = T.ranking(_G.FRAME)
ok(not typo:find('A typo.', 1, true), 'a note with no row is not shown')
ok(typo:find('[[Category:Ranking pages with unmatched notes]]', 1, true),
	'but the page is categorised, so a note gone stale is findable')
ok(_G.WARNINGS[1] and _G.WARNINGS[1]:find('Red Forse', 1, true), 'and the preview warns, naming it')
_G.FRAME.args = { record = 'coaster-height', ['note-Red Force'] = '   ' }
ok(not T.ranking(_G.FRAME):find('cp-rk__note', 1, true), 'a blank note is no note')

---------------------------------------------------------------- equal as printed
-- Behemoth is entered as 70.1 m, Diamondback and Nitro as 230 ft (70.104 m).
-- All three print 70.1, so all three are 1st, in title order -- and a tie on
-- the last rank is kept whole rather than cut after its first member.
local function coaster(page, value, status, units)
	return { Country='X', Page=page, Name=page, Park='[[P]]', Status=status or 'operating',
		Units=units or 'metric', Location='X', Manufacturer='[[M]]', Raw=value, Value=value }
end
_G.RANKED_ROWS = {
	coaster('Diamondback', '70.103997756672', nil, 'imperial'),
	coaster('Nitro', '70.103997756672', nil, 'imperial'),
	coaster('Behemoth', '70.1'),
	coaster('Lower', '60'),
}
_G.FRAME.args = { record = 'coaster-height', limit = '2' }
local printed = T.ranking(_G.FRAME)
local firsts = select(2, printed:gsub('cp%-rk__c%-%-rank"[^>]*>1<', ''))
ok(firsts == 6, 'three equal figures are three 1sts, in both panels; got ' .. firsts)
ok(not printed:find('[[Lower|Lower]]', 1, true), 'and the cut keeps the whole tie, then stops')
local b, d = printed:find('[[Behemoth|', 1, true), printed:find('[[Diamondback|', 1, true)
ok(b and d and b < d, 'a tie as printed is in title order, not stored-value order')
ok(not printed:find('cp%-rk__c%-%-rank"[^>]*>3<'), 'nobody is 3rd behind two equal 1sts')

-- Still distinct where the figures print differently.
local internal = T._internal
local split = internal.rank({ { value = 70.1, status = 'operating', page = 'A' },
	{ value = 69.9, status = 'operating', page = 'B' } }, 'r',
	function(v) return string.format('%.1f', v) end)
ok(split[2].r == 2, 'figures that print differently rank apart')

---------------------------------------------------------------- state in lower case
_G.RANKED_ROWS = { coaster('Up', '50'), coaster('Thunderbolt', '40', 'Defunct') }
_G.FRAME.args = { record = 'coaster-height' }
local lowered = T.ranking(_G.FRAME)
ok(lowered:find('cp-rk__state--ended">defunct<', 1, true), '"Defunct" in Cargo reads "defunct" in the row')
ok(not lowered:find('>Defunct<', 1, true), 'and never capitalised')
_G.RANKED_ROWS = nil

---------------------------------------------------------------- rank- overrides
-- A shuttle the page counts anyway: in the default panel, with its reason as
-- the row's note.
_G.WARNINGS = {}
_G.FRAME.args = { record = 'coaster-height',
	['rank-Superman'] = 'Its recorded height is the top hat, which riders cross.' }
local kept = T.ranking(_G.FRAME)
ok(select(2, kept:gsub('which riders cross', '')) == 2,
	'the overridden shuttle is in both panels, with its reason as a note')
ok(#_G.WARNINGS == 0 and not kept:find('unmatched notes', 1, true), 'a used override reports nothing')

_G.FRAME.args = { record = 'coaster-height',
	['rank-Superman'] = 'Top hat.', ['note-Superman'] = 'Closed in 2024.' }
ok(T.ranking(_G.FRAME):find('Top hat. Closed in 2024.', 1, true), 'an override and a note share the row')

_G.WARNINGS = {}
_G.FRAME.args = { record = 'coaster-height', ['rank-Red Force'] = 'Not a shuttle at all.' }
local idle = T.ranking(_G.FRAME)
ok(_G.WARNINGS[1] and _G.WARNINGS[1]:find('rank-Red Force', 1, true),
	'an override that keeps nothing back warns, naming it')
ok(#_G.WARNINGS == 1, 'once, as an override, not again as an unmatched note')
ok(idle:find('[[Category:Ranking pages with unmatched notes]]', 1, true), 'and is categorised')

_G.FRAME.args = { record = 'coaster-height', ['rank-Superman'] = '  ' }
ok(not T.ranking(_G.FRAME):find('cp-rk__note', 1, true), 'an override with no reason is no override')

-- The history follows the table's definition.
local kept2 = R.successions(Scope.new{}, { table = 'Roller_Coasters', measure = 'height',
	keep = { ['Tower of Terror II'] = true } })
ok(names(kept2[false]):find('Tower of Terror II', 1, true),
	'a kept shuttle can hold the record in the history too\n    got: ' .. names(kept2[false]))
ok(not names(kept2[false]):find('Superman', 1, true), 'and only the one kept')

---------------------------------------------------------------- the name at the time
-- Top Thrill 2 took the record in 2003 as Top Thrill Dragster.
_G.HISTORY = {
	{ Page='Top Thrill 2', Name='Top Thrill 2', Start='2024-01-01', StartPrec='3', Finish='', FinishPrec='' },
	{ Page='Top Thrill 2', Name='Top Thrill Dragster', Start='2003-01-01', StartPrec='3',
	  Finish='2021-01-01', FinishPrec='3' },
}
local named = R.succession(Scope.new{}, { table = 'Roller_Coasters', measure = 'height' })
local seen = {}
for _, reign in ipairs(named) do
	if reign.page == 'Top Thrill 2' then table.insert(seen, reign.name) end
end
ok(seen[1] == 'Top Thrill Dragster', 'the 2003 reign carries the 2003 name; got ' .. tostring(seen[1]))
ok(seen[2] == 'Top Thrill 2', 'the 2024 reign the current one; got ' .. tostring(seen[2]))
ok(names(named):find('Kingda Ka', 1, true), 'a page with no name history keeps its name')
_G.HISTORY = nil

---------------------------------------------------------------- one continent per country
queries = {}
_G.FRAME.args = { record = 'coaster-height', region = 'asia' }
T.ranking(_G.FRAME)
ok(not whereHas(queries, '"Russia"'), 'Russia is Europe\'s, so not on the Asia page')
ok(whereHas(queries, '"Turkey"'), 'Turkey is Asia\'s')
queries = {}
_G.FRAME.args = { record = 'coaster-height', region = 'europe' }
T.ranking(_G.FRAME)
ok(whereHas(queries, '"Russia"') and not whereHas(queries, '"Turkey"'), 'and the reverse on the Europe page')

---------------------------------------------------------------- history as a table, with photos
_G.TITLE_EXISTS = function() return true end
queries = {}
_G.FRAME.args = { record = 'coaster-height' }
local paged = T.ranking(_G.FRAME)
local told = paged:match('cp%-rk__table%-%-history.-</table>') or ''
ok(told:find('>Held<', 1, true) and told:find('>Country<', 1, true),
	'the history has the ranking\'s columns, dates where the rank was')
ok(not told:find('Manufacturer', 1, true) and not told:find('cp-rk__c--maker', 1, true),
	'and no maker: a rebuilt ride would credit its rebuilder with an earlier reign')
local function firstCell(tbl)
	return (tbl:match('<tr[^>]*>%s*<t[hd][^>]*class="([^"]*)"', (tbl:find('</tr>', 1, true))))
end
ok((firstCell(told) or ''):find('cp-rk__c--thumb', 1, true), 'the photo leads a history row')
ok((firstCell(paged:match('<table class="cp%-rk__table wikitable.-</table>') or '') or ''):find('cp-rk__c--thumb', 1, true),
	'and a ranking row')
local newest, oldest = told:find("Falcon's Flight", 1, true), told:find('Magnum XL-200', 1, true)
ok(newest and oldest and newest < oldest, 'newest first')

local pageData = 0
for _, q in ipairs(queries) do if q.table == '_pageData' then pageData = pageData + 1 end end
ok(pageData == 1, 'every photo on the page in one LeadImage read; got ' .. pageData)
ok(paged:find("[[File:Falcon's Flight 2025 01.jpg|link=Falcon's Flight|alt=Falcon's Flight|x96px]]", 1, true),
	'a row with a photo shows it, linked to its article')
ok(paged:find('cp-rk__thumb cp-rk__thumb--empty t-photo-placeholder', 1, true),
	'a row without one keeps the column, with the placeholder')
ok(select(2, paged:gsub('cp%-rk__c%-%-thumb', '')) == select(2, paged:gsub('<tr', '')) - 4,
	'every body row has a photo cell')

-- Where it stood WHILE it held the record: a past stint's park, not today's.
_G.CURRENT_STINTS = {
	{ Page='Mover', Name='Mover', Value='80', Raw='80', Opened='2001-05-01', OpenedPrec='1',
	  Closed='', Status='operating', Category1='Steel', Park='[[New Park]]', Country='Spain',
	  Manufacturer='[[Intamin]]', Image='' },
}
_G.PAST_STINTS = {
	{ Page='Mover', Name='Mover', StintName='Old Mover', Ordering='1', Value='80', Raw='80',
	  Units='metric', Opened='1990-05-01', Opened__precision='1', Closed='2000-09-01',
	  Closed__precision='1', Category1='Steel', Park='[[Old Park]]', Country='UK',
	  Manufacturer='[[Intamin]]', Image='' },
	{ Page='Other', Name='Other', StintName='', Ordering='1', Value='70', Raw='70',
	  Units='metric', Opened='1985-05-01', Opened__precision='1', Closed='2010-01-01',
	  Closed__precision='1', Category1='Steel', Park='[[Elsewhere]]', Country='France' },
}
local placed = R.succession(Scope.new{}, { table = 'Roller_Coasters', measure = 'height' })
local first, second
for _, reign in ipairs(placed) do
	if reign.name == 'Old Mover' then first = reign elseif reign.name == 'Mover' then second = reign end
end
ok(first and first.park == '[[Old Park]]' and first.country == 'UK',
	'a past stint\'s reign is at the park it stood in then')
ok(second and second.park == '[[New Park]]' and second.country == 'Spain'
	and second.manufacturer == '[[Intamin]]', 'the current stint\'s at today\'s, with its maker')
_G.CURRENT_STINTS, _G.PAST_STINTS = nil, nil

---------------------------------------------------------------- the units slot
-- An empty place for Gadget:UnitSelect's track, only where the figures
-- convert, in one row with the shuttle switch.
_G.FRAME.args = { record = 'coaster-height' }
local unitsPage = T.ranking(_G.FRAME)
ok(unitsPage:find('class="cp-units__slot"', 1, true), 'a height ranking carries the units slot')
ok(unitsPage:find('>Units</span>', 1, true), 'labelled')
local row = unitsPage:match('<div class="cp%-rk__switches">(.-)cp%-segmented__panel') or ''
ok(row:find('cp-segmented__slot', 1, true) and row:find('cp-units__slot', 1, true),
	'the shuttle and units switches share one row')
_G.FRAME.args = { record = 'coaster-inversions' }
local countPage = T.ranking(_G.FRAME)
ok(not countPage:find('cp-units__slot', 1, true), 'an inversion count has no units to switch')

---------------------------------------------------------------- errors
_G.FRAME.args = { record = 'nonsense' }
ok(T.ranking(_G.FRAME):find('no record named', 1, true), 'unknown record explains itself')
_G.FRAME.args = { record = 'coaster-loop-height' }
ok(T.ranking(_G.FRAME):find('not computed from a column', 1, true), 'declared record explains itself')
_G.FRAME.args = {}
ok(T.ranking(_G.FRAME):find('no record named', 1, true), 'missing arg explains itself')

---------------------------------------------------------------- absences, the foot
-- No "Help complete this ranking" list: removed 6 Oct 2026, the banner and the
-- foot carry the message. A continent asks Cargo for no missing-figure count.
queries = {}
_G.FRAME.args = { record = 'coaster-drop', region = 'africa' }
local africa = T.ranking(_G.FRAME)
ok(not africa:find('Help complete this ranking', 1, true) and not africa:find('cp-rk__gaps', 1, true),
	'no gap list on a continent page')
local counted = false
for _, q in ipairs(queries) do if q.fields == 'COUNT(*)=N' then counted = true end end
ok(not counted, 'and no query for one')

-- Absent: no page, no link, no query.
queries = {}
_G.FRAME.args = { record = 'coaster-height-wooden', region = 'africa' }
local none = T.ranking(_G.FRAME)
ok(none:find('No wooden roller coasters standing in Africa as of 6 Oct 2026.', 1, true), 'an absent set says so')
ok(#queries == 0, 'and asks Cargo nothing; got ' .. #queries)
ok(none:find('cp-rk__feedback', 1, true), 'but keeps the feedback lines')
_G.FRAME.args = { record = 'coaster-height-wooden', region = 'europe' }
local woodEurope = T.ranking(_G.FRAME)
ok(woodEurope:find('(Asia)|Asia]]', 1, true), 'other continents still offered')
ok(not woodEurope:find('>Africa<', 1, true) and not woodEurope:find('|Africa]]', 1, true), 'Africa is not offered for wooden')
_G.FRAME.args = { record = 'coaster-height', region = 'europe' }
ok(T.ranking(_G.FRAME):find('(Africa)|Africa]]', 1, true), 'but is for roller coasters as a whole')

-- The preset bar stays in the region it was opened from: Longest alpine from
-- Longest roller coasters (Africa) went to the worldwide alpine page.
_G.FRAME.args = { record = 'coaster-length', region = 'africa' }
local lengthAfrica = T.ranking(_G.FRAME)
ok(lengthAfrica:find('(Africa)|Alpine]]', 1, true), 'a preset links to its page in the same region')
ok(not lengthAfrica:find('[[Longest alpine coasters|Alpine]]', 1, true), 'not to its worldwide page')
ok(not lengthAfrica:find('Longest wooden roller coasters (Africa)', 1, true), 'a preset absent from the region is not offered')
_G.FRAME.args = { record = 'coaster-length-alpine', region = 'africa' }
ok(T.ranking(_G.FRAME):find('(Africa)|Roller coasters]]', 1, true), '"Roller coasters" goes back to the same region')
ok(not T.ranking(_G.FRAME):find('|All]]', 1, true), 'the parent is not called "All": alpine is not in it')
_G.FRAME.args = { record = 'coaster-length' }
ok(T.ranking(_G.FRAME):find('[[Longest alpine coasters|Alpine]]', 1, true), 'the worldwide page still links worldwide')

-- Known-incomplete coverage: a note under the answer, before the switchers.
_G.FRAME.args = { record = 'coaster-length-alpine' }
local alpine = T.ranking(_G.FRAME)
ok(alpine:find('This ranking is incomplete.', 1, true), 'alpine says it is incomplete')
ok(alpine:find('Most alpine coasters have no article here yet, as of 6 Oct 2026.', 1, true), 'and why, dated')
ok(alpine:find('cp-rk__lede', 1, true) < alpine:find('cp-rk__incomplete', 1, true), 'under the answer')
ok(not alpine:find('cp-rk__navs', 1, true) or alpine:find('cp-rk__incomplete', 1, true) < alpine:find('cp-rk__navs', 1, true),
	'above the switchers')
ok(alpine:find('[[Coasterpedia:CreateArticleAlpineCoaster|Create its article]]', 1, true), 'inviting the missing one')
_G.FRAME.args = { record = 'coaster-drop', region = 'africa' }
ok(T.ranking(_G.FRAME):find('Most roller coasters in Africa have no article here yet', 1, true), 'Africa says so')
_G.FRAME.args = { record = 'coaster-height', region = 'africa' }
ok(not T.ranking(_G.FRAME):find('cp-rk__incomplete', 1, true), 'except where a record opted out')
_G.FRAME.args = { record = 'coaster-height', region = 'europe' }
ok(not T.ranking(_G.FRAME):find('cp-rk__incomplete', 1, true), 'Europe does not')
_G.FRAME.args = { record = 'coaster-height' }
ok(not T.ranking(_G.FRAME):find('cp-rk__incomplete', 1, true), 'nor does the worldwide page')

-- The third foot line creates the right kind of article.
ok(woodEurope:find('Missing a wooden roller coaster? [[Coasterpedia:CreateArticleRollerCoaster|Create its article]] and it will appear here.', 1, true),
	'missing a coaster: the roller coaster creator')
_G.FRAME.args = { record = 'coaster-length-alpine' }
ok(T.ranking(_G.FRAME):find('Missing an alpine coaster? [[Coasterpedia:CreateArticleAlpineCoaster|', 1, true),
	'an alpine page sends to the alpine creator, with "an"')

---------------------------------------------------------------- tracks
-- A duelling coaster ranks by its tallest track, and the row says which. A
-- figure both tracks share belongs to the coaster, so it names neither.
_G.FRAME.args = { record = 'coaster-height' }
_G.RANKED_ROWS = {
	{ Country='X', Page='Duel', Name='Duel', Park='[[P]]', Status='operating', Units='metric',
	  Location='X', Manufacturer='[[M]]', Raw='60', Value='60' },
	{ Country='X', Page='Twins', Name='Twins', Park='[[P]]', Status='operating', Units='metric',
	  Location='X', Manufacturer='[[M]]', Raw='50', Value='50' },
	{ Country='X', Page='Single', Name='Single', Park='[[P]]', Status='operating', Units='metric',
	  Location='X', Manufacturer='[[M]]', Raw='40', Value='40' },
}
_G.TRACKS = {
	{ Page='Duel', Ordering='1', Name='Fire', Height_Metric='55' },
	{ Page='Duel', Ordering='2', Name='Ice', Height_Metric='60' },
	{ Page='Twins', Ordering='1', Name='', Height_Metric='50' },
	{ Page='Twins', Ordering='2', Name='', Height_Metric='50' },
}
local tracked = T.ranking(_G.FRAME)
ok(tracked:find('<span class="cp-rk__track">(Ice track)</span>', 1, true), 'the taller track is named beside the name')
ok(not tracked:find('Fire track', 1, true), 'the other track is not')
-- Once per panel: the shuttle switch draws the table twice.
ok(select(2, tracked:gsub('cp%-rk__track', '')) == select(2, tracked:gsub('%(Ice track%)', '')),
	'a figure both tracks share, and a single track, name none')
local readsTracks = 0
for _, q in ipairs(queries) do if q.table == 'Coaster_Tracks' then readsTracks = readsTracks + 1 end end
ok(readsTracks >= 1, 'tracks are read in one batch')
_G.RANKED_ROWS, _G.TRACKS = nil, nil

print(string.format('%d passed, %d failed', pass, fail))
os.exit(fail == 0 and 0 or 1)
