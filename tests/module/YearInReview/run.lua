-- Offline checks for Module:YearInReview, Module:Provenance and the
-- Milestones options they lean on (inYear, tables, collapsedRows).
--
--   cd Modules/YearInReview-harness && lua5.4 run.lua
--
-- The modules load straight from Modules/, not from copies, so this cannot
-- drift from what gets deployed. Fixtures are real 2023 rows from Cargo,
-- taken 2026-09-24, trimmed to the columns the queries select.

require('env')
local here = '../'
for name, file in pairs{
	['Module:Scope'] = 'Scope.lua', ['Module:CargoUtils'] = 'CargoUtils.lua',
	['Module:SchemaState'] = 'SchemaState.lua', ['Module:FuzzyDate'] = 'FuzzyDate.lua', ['Module:Travelling'] = 'Travelling.lua', ['Module:ProductSchema'] = 'ProductSchema.lua',
	['Module:Records'] = 'Records.lua', ['Module:Status'] = 'Status.lua',
	['Module:RankingsFormat'] = 'RankingsFormat.lua', ['Module:Milestones'] = 'Milestones.lua',
	['Module:Provenance'] = 'Provenance.lua', ['Module:YearInReview'] = 'YearInReview.lua',
	['Module:Infobox/values'] = 'Infobox/values.lua', ['Module:Details'] = 'Details.lua', ['Module:LeadImage'] = 'LeadImage.lua', ['Module:CoasterTracks'] = 'CoasterTracks.lua',
} do package.preload[name] = function() return dofile(here .. file) end end
-- Anything else Module:X loads from ../X.lua, so a new dependency of a real
-- module does not break the harness.
table.insert(package.searchers, 2, function(name)
	local file = name:match('^Module:(.+)$')
	if not file then return nil end
	local path = here .. file .. '.lua'
	local fh = io.open(path)
	if not fh then return nil end
	fh:close()
	return function() return dofile(path) end
end)

-- The gallery fallback LeadImage asks when an article has no Image=: one
-- photo filed against Carowinds, and nothing else.
package.preload['Module:ImageGallery/data'] = function()
	return { leadFilesFor = function(titles)
		local out = {}
		for _, t in ipairs(titles) do
			if t == 'Carowinds' then out[t] = 'File:Carowinds 2023 01.jpg' end
		end
		return out
	end }
end

local pass, fail = 0, 0
local function ok(c, what) if c then pass = pass + 1 else fail = fail + 1; print('  FAIL: ' .. what) end end
local function eq(a, b, what) ok(a == b, what .. ' -- got ' .. tostring(a) .. ', want ' .. tostring(b)) end

--------------------------------------------------------------------------------
-- Fixtures
--------------------------------------------------------------------------------

--- A Milestones row for Rides, keyed by the aliases its SELECT uses.
local function ride(page, park, location, country, date, prec, extra)
	extra = extra or {}
	return {
		PageTitle = page, Name = extra.name or page:gsub(' %(.*%)$', ''), Location = location,
		State = extra.state or '', Country = country, SortDate = date, Prec = prec,
		Image = extra.image or '', Park = park, X_Owner = extra.owner or '',
		X_Manufacturer = extra.maker or '[[Zamperla]]', X_Category1 = extra.type or 'Nebula',
		X_Height_Metric = extra.height or '', X_Status = extra.status or '', OpenedOn = extra.opened,
	}
end

local OPENED = {
	-- Carowinds: three firm dates and one known only to the year, which must
	-- sort last in its park rather than first as a 1 January.
	ride('Hover & Dodge', '[[Carowinds]]', 'Charlotte', 'USA', '2023-01-01', '3', { state = 'North Carolina', type = 'Dodgems' }),
	ride('Air Racers (Carowinds)', '[[Carowinds]]', 'Charlotte', 'USA', '2023-04-07', '1', { state = 'North Carolina', type = 'Air Race', image = 'Air Racers 2023.jpg' }),
	ride('Air Walker', '[[Carowinds]]', 'Charlotte', 'USA', '2023-04-07', '1', { state = 'North Carolina', type = "Disk'O" }),
	ride('Gear Spin', '[[Carowinds]]', 'Charlotte', 'USA', '2023-04-07', '1', { state = 'North Carolina', image = 'Gear Spin 2023.jpg' }),
	ride('Cargo Loco', '[[Kings Island]]', 'Mason', 'USA', '2023-06-09', '1', { state = 'Ohio', type = 'Teacups' }),
	ride('Sol Spin (Kings Island)', '[[Kings Island]]', 'Mason', 'USA', '2023-06-09', '1', { state = 'Ohio', type = 'Enterprise' }),
	ride('Flip Side', '[[Fun Land of Fredericksburg]]', 'Fredericksburg', 'USA', '2023-01-01', '3', { state = 'Virginia', type = 'Frisbee' }),
	ride('Patriot Plunge', '[[Fun Land of Fredericksburg]]', 'Fredericksburg', 'USA', '2023-01-01', '3', { state = 'Virginia', type = 'Drop Tower' }),
	ride('Forward Pass', '[[Hall of Fame Village]]', 'Canton', 'USA', '2023-01-01', '3', { state = 'Ohio', type = 'Zip Line' }),
	ride('SpikeIt!', '[[Hall of Fame Village]]', 'Canton', 'USA', '2023-01-01', '3', { state = 'Ohio', type = 'Junior Drop Tower' }),
	ride('Serengeti Flyer', '[[Busch Gardens Tampa]]', 'Tampa', 'USA', '2023-02-27', '1', { state = 'Florida', type = "Screamin' Swing", height = '32.003998975872', image = 'Serengeti Flyer 2023.jpg' }),
	ride('Draken Falls', '[[Adventureland (USA-Iowa)|Adventureland]]', 'Altoona', 'USA', '2023-01-01', '3', { state = 'Iowa', type = 'Log Flume', image = 'Draken Falls 2023.jpg' }),
	-- Opened with its park, to the day: the park's news.
	ride('Beach Cruiser', '[[Paradise Pier]]', 'Biloxi', 'USA', '2023-03-03', '1', { state = 'Mississippi', type = 'Junior Whip', image = 'Beach Cruiser 2023.jpg' }),
	ride('Hit the Deck', '[[Paradise Pier]]', 'Biloxi', 'USA', '2023-03-03', '1', { state = 'Mississippi', type = 'Pirate Ship' }),
	-- Same park, but known only to the year: not the park's day, so it stays.
	ride('Storm Surge (Paradise Pier)', '[[Paradise Pier]]', 'Biloxi', 'USA', '2023-01-01', '3', { state = 'Mississippi', type = 'Frisbee' }),
	ride('Tundra Twister', "[[Canada's Wonderland]]", 'Vaughan, Ontario', 'Canada', '2023-06-07', '1', { height = '47', image = 'Tundra Twister Render.jpg' }),
	ride('Dragonwatch', '[[Attractiepark Toverland]]', 'Sevenum, Limburg', 'Netherlands', '2023-07-01', '1', { type = 'Paratower', height = '40' }),
	-- New and travelling.
	ride('Chaos (Denzil Danter)', 'Denzil Danter', 'Travelling', 'UK', '2023-03-03', '1', { type = 'Frisbee', maker = '[[ConFolding Group]]' }),
	-- Moved to a park.
	ride('Break Dance (Ocean Beach Pleasure Park)', '[[Ocean Beach Pleasure Park]]', 'South Shields, Tyne and Wear, England', 'UK', '2023-04-07', '1', { type = 'Breakdance' }),
	ride('Chair-O-Plane (Helter Skelter Fun Park)', '[[Helter Skelter Fun Park]]', 'Weymouth, Dorset, England', 'UK', '2023-01-01', '3', { type = 'Chair-O-Plane' }),
	ride('Aztec Falls (Funland Hayling Island)', '[[Funland Hayling Island]]', 'Hayling Island, Hampshire, England', 'UK', '2023-02-11', '1', { type = 'Junior Miami' }),
	-- Moved on the road: a showman to a showman.
	ride('Asteroid', 'Alan Slater', 'Travelling', 'UK', '2023-01-01', '3', { type = 'Round-Up' }),
	-- Moved, and the tallest ride of the year by metric height: Records must drop it.
	ride('Xtreme Elevation', '[[Big Rivers Waterpark & Adventures]]', 'New Caney', 'USA', '2023-01-01', '3', { state = 'Texas', type = 'Drop Tower', height = '42.671998634496' }),
}

--- Opening in 2027: a year still to come. One known to the month.
local ANNOUNCED = {
	ride('Sky Hawk (Six Flags Great America)', '[[Six Flags Great America]]', 'Gurnee', 'USA', '2027-01-01', '3', { state = 'Illinois', status = 'under construction', maker = '[[Vekoma]]' }),
	ride('Durango', '[[MagicLand]]', 'Valmontone', 'Italy', '2027-03-01', '2', { status = 'Under construction', maker = '[[MV Rides]]' }),
	ride('Werewolf Gorge', '[[Six Flags Fiesta Texas]]', 'San Antonio', 'USA', '2027-01-01', '3', { state = 'Texas', status = 'under construction', maker = '[[Vekoma]]' }),
	ride('Nordmann (Kenneth Schwerin)', 'Kenneth Schwerin (Germany)', 'Travelling', 'Germany', '2027-01-01', '3', { status = 'planned', maker = '[[SBF Visa Group]]' }),
}

--- Opening in 2023, read as the current year: still due.
local DUE = {
	ride('Late Spin', '[[Carowinds]]', 'Charlotte', 'USA', '2023-01-01', '3', { state = 'North Carolina', status = 'under construction' }),
	ride('Later Spin', '[[Kings Island]]', 'Mason', 'USA', '2023-10-01', '2', { state = 'Ohio', status = 'under construction' }),
}

local PARKS_ANNOUNCED = {
	{ PageTitle = 'Epic Park', Name = 'Epic Park', Location = 'Somewhere', State = '',
	  Country = 'USA', SortDate = '2027-01-01', Prec = '3', Image = '' },
}

local PARKS = {
	{ PageTitle = 'Paradise Pier', Name = 'Paradise Pier', Location = 'Biloxi', State = 'Mississippi',
	  Country = 'USA', SortDate = '2023-03-03', Prec = '1', Image = 'Paradise Pier 2023 01.jpg' },
	{ PageTitle = 'SeaWorld Abu Dhabi', Name = 'SeaWorld Abu Dhabi', Location = 'Abu Dhabi, Abu Dhabi',
	  State = '', Country = 'UAE', SortDate = '2023-05-23', Prec = '1', Image = '' },
}

local CLOSED_PARKS = {
	{ PageTitle = 'Coney Island (Ohio)', Name = 'Coney Island', Location = 'Cincinnati', State = 'Ohio',
	  Country = 'USA', SortDate = '2023-12-31', Prec = '1', OpenedOn = '1886-06-21', Image = 'Coney Island 2012-0601.jpg' },
	{ PageTitle = 'Sega World Oe', Name = 'Sega World Oe', Location = 'Taoyuan', State = '',
	  Country = 'Taiwan', SortDate = '2023-10-01', Prec = '2', OpenedOn = '', Image = '',
	  -- "2000 or earlier": no exact opening, but it ran at least 23 years.
	  OpenedEdtf = '[..2000]', OpenedLatest = '2000-12-31' },
	{ PageTitle = "Uncle Bernie's", Name = "Uncle Bernie's Amusement Park", Location = 'Fort Lauderdale, Florida, USA', State = '',
	  Country = 'USA', SortDate = '2023-10-01', Prec = '2', OpenedOn = '1995-01-01', Image = '' },
}

local PARK_STAMPS = {
	['Paradise Pier'] = { '2023-03-03', '1' },
}

--- Past locations. The Chair-O-Plane's latest is at Ordering 2, not 1.
local STINTS = {
	{ Page = 'Break Dance (Ocean Beach Pleasure Park)', Ordering = '1', Name = '', Park = '[[Toshimaen]]',
	  Owner = '', Location = 'Mukouyama, Nerima, Tokyo', State = '', Country = 'Japan', Closed = '2020-08-31', Prec = '1' },
	{ Page = 'Chair-O-Plane (Helter Skelter Fun Park)', Ordering = '1', Name = '', Park = '[[Golden Sands Holiday Park]] (loan)',
	  Owner = '', Location = 'Mablethorpe, Lincolnshire, England', State = '', Country = 'UK', Closed = '2020-01-01', Prec = '3' },
	{ Page = 'Chair-O-Plane (Helter Skelter Fun Park)', Ordering = '2', Name = '', Park = 'Raymond Richmond',
	  Owner = '', Location = 'Travelling', State = '', Country = 'UK', Closed = '2022-01-01', Prec = '3' },
	{ Page = 'Chair-O-Plane (Helter Skelter Fun Park)', Ordering = '8', Name = '', Park = "Henry O'Brien",
	  Owner = '', Location = 'Travelling', State = '', Country = 'UK', Closed = '', Prec = '' },
	{ Page = 'Aztec Falls (Funland Hayling Island)', Ordering = '1', Name = 'Temple Heights', Park = '[[Paultons Park]]',
	  Owner = '', Location = 'Romsey, Hampshire, England', State = '', Country = 'UK', Closed = '2022-01-01', Prec = '3' },
	{ Page = 'Asteroid', Ordering = '1', Name = '', Park = 'Martin Slater',
	  Owner = '', Location = 'Travelling', State = '', Country = 'UK', Closed = '2023-01-01', Prec = '3' },
	{ Page = 'Asteroid', Ordering = '2', Name = '', Park = "''Unknown''",
	  Owner = '', Location = "''Unknown''", State = '', Country = '', Closed = '', Prec = '' },
	{ Page = 'Xtreme Elevation', Ordering = '1', Name = 'Xtreme Elevation', Park = "[[Santa's Village (Illinois)|Santa's Village]]",
	  Owner = '', Location = 'East Dundee', State = '', Country = 'USA', Closed = '2022-01-01', Prec = '3' },
}

local RECORDS = {
	Height_Metric = {
		{ Page = 'Tundra Twister', Name = 'Tundra Twister', Park = "[[Canada's Wonderland]]", Status = 'operating', Units = 'metric', Image = '', Raw = '47', Value = '47' },
		{ Page = 'Xtreme Elevation', Name = 'Xtreme Elevation', Park = '[[Big Rivers Waterpark & Adventures]]', Status = 'operating', Units = 'imperial', Image = '', Raw = '140', Value = '42.671998634496' },
		{ Page = 'Dragonwatch', Name = 'Dragonwatch', Park = '[[Attractiepark Toverland]]', Status = 'operating', Units = 'metric', Image = '', Raw = '40', Value = '40' },
		{ Page = 'Serengeti Flyer', Name = 'Serengeti Flyer', Park = '[[Busch Gardens Tampa]]', Status = 'operating', Units = 'imperial', Image = '', Raw = '105', Value = '32.003998975872' },
	},
	Speed_Metric = {
		{ Page = 'Tundra Twister', Name = 'Tundra Twister', Park = "[[Canada's Wonderland]]", Status = 'operating', Units = 'metric', Image = '', Raw = '74', Value = '74' },
	},
}

local HISTORY_NOW = {
	{ ID = '18102', Page = 'Fossilvaskeren', Name = 'Fossilvaskeren', Start = '2023-01-01', Prec = '3' },
	-- A working name before it opened: not a rename.
	{ ID = '45439', Page = 'Hyperia', Name = 'Hyperia', Start = '2023-01-01', Prec = '3' },
	-- No previous name at this location: a move, not a rename.
	{ ID = '999', Page = 'Nameless', Name = 'Nameless', Start = '2023-01-01', Prec = '3' },
}
local HISTORY_BEFORE = {
	{ ID = '18102', Name = 'Kannibal Gryderne', Start = '2001-01-01', StartPrec = '3', Finish = '2022-01-01', FinishPrec = '3' },
	{ ID = '45439', Name = 'Project Exodus', Start = '2022-01-01', StartPrec = '3', Finish = '2023-01-01', FinishPrec = '3' },
}
local RENAMED_ROWS = {
	{ ID = '18102', Page = 'Fossilvaskeren', Name = 'Fossilvaskeren', Park = '[[Djurs Sommerland]]',
	  Location = 'Nimtofte, Midtjylland', State = '', Country = 'Denmark', Opened = '2001-01-01', OpenedPrec = '3', Owner = '' },
	{ ID = '45439', Page = 'Hyperia', Name = 'Hyperia', Park = '[[Thorpe Park]]',
	  Location = 'Chertsey, Surrey, England', State = '', Country = 'UK', Opened = '2024-05-24', OpenedPrec = '1', Owner = '' },
	{ ID = '999', Page = 'Nameless', Name = 'Nameless', Park = '[[P]]', Location = 'X', State = '', Country = 'UK',
	  Opened = '1999-01-01', OpenedPrec = '3', Owner = '' },
}

local CLOSED = {
	ride('Seabreeze Flyers', '[[Seabreeze Amusement Park]]', 'Rochester', 'USA', '2023-01-01', '3', { state = 'New York', type = 'Flying Scooters', opened = '1940-01-01' }),
	ride('Kleine Zweefmolen (1951)', '[[Efteling]]', 'Kaatsheuvel, North Brabant', 'Netherlands', '2023-01-01', '3', { type = 'Junior Chair-O-Plane', opened = '1951-01-01' }),
	ride('Mäch Tower', '[[Busch Gardens Williamsburg]]', 'Williamsburg, Virginia, USA', 'USA', '2023-01-07', '1', { type = 'Drop Tower', opened = '2011-08-19' }),
	ride('Eagle Tower (MarineLand)', '[[MarineLand]]', 'Niagara Falls, Ontario', 'Canada', '2023-01-01', '3', { type = 'Junior Drop Tower', opened = '' }),
}
for i, name in ipairs({ 'Sky Screamer (MarineLand)', 'Sky Hawk (MarineLand)', 'Boat Carousel (MarineLand)', 'Tivoli Wheel' }) do
	table.insert(CLOSED, ride(name, '[[MarineLand]]', 'Niagara Falls, Ontario', 'Canada', '2023-01-01', '3',
		{ type = 'Ferris Wheel', opened = (1981 + i) .. '-01-01' }))
end

--------------------------------------------------------------------------------
-- Driver
--------------------------------------------------------------------------------

local CALLS = {}

local function namesIn(where)
	local out = {}
	local list = where:match('_pageName IN %((.-)%) AND') or ''
	-- CargoUtils.quoteList single-quotes and backslash-escapes.
	for name in list:gmatch("'(.-[^\\])'") do out[(name:gsub('\\(.)', '%1'))] = true end
	return out
end

-- Milestones' inYear, either way it can be written: YEAR(col) on a Date column
-- alone, or the certain-date bounds where the table has them (A9).
local function yearIs(where, col, y)
	return where:find('YEAR(' .. col .. ') = ' .. y, 1, true)
		or (where:find('YEAR(' .. col .. '_Earliest) >= ' .. y, 1, true)
			and where:find('YEAR(' .. col .. '_Latest) <= ' .. y, 1, true))
		or (where:find('YEAR(' .. col .. ') >= ' .. y, 1, true)
			and where:find('YEAR(' .. col .. ') <= ' .. y, 1, true))
end

_G.CARGO_DRIVER = function(tables, fields, args)
	args = args or {}
	local where = args.where or ''
	table.insert(CALLS, { tables = tables, fields = fields, where = where, args = args })

	if tables == 'Rides' and fields:find('Rides._pageTitle=PageTitle', 1, true) then
		if yearIs(where, 'Rides.Opened', 2023) then return OPENED end
		if yearIs(where, 'Rides.Closed', 2023) then return CLOSED end
		if yearIs(where, 'Rides.Opening', 2027) then return ANNOUNCED end
		if yearIs(where, 'Rides.Opening', 2023) then return DUE end
		return {}
	end
	if tables == 'Amusement_Parks' and fields:find('Amusement_Parks._pageTitle=PageTitle', 1, true) then
		if yearIs(where, 'Amusement_Parks.Opened', 2023) then return PARKS end
		if yearIs(where, 'Amusement_Parks.Closed', 2023) then return CLOSED_PARKS end
		if yearIs(where, 'Amusement_Parks.Opening', 2027) then return PARKS_ANNOUNCED end
		return {}
	end
	if tables == 'Amusement_Parks' and fields:find('^_pageTitle=PageTitle,Opened=SortDate') then
		local out = {}
		for title, stamp in pairs(PARK_STAMPS) do
			if where:find("'" .. title .. "'", 1, true) then
				table.insert(out, { PageTitle = title, SortDate = stamp[1], Prec = stamp[2] })
			end
		end
		return out
	end
	if tables == 'Roller_Coaster_Past_Locations' then
		local wanted, out = namesIn(where), {}
		for _, s in ipairs(STINTS) do if wanted[s.Page] then table.insert(out, s) end end
		return out
	end
	if fields == 'Status=Value' then
		return { { Value = 'operating' }, { Value = 'defunct' }, { Value = 'cancelled' } }
	end
	if tables == 'Rides' and fields:find('= Value', 1, true) then
		for column, rows in pairs(RECORDS) do
			if fields:find(column .. ' = Value', 1, true) then return rows end
		end
		return {}
	end
	if tables == 'History' then
		if where:find('Position = 1', 1, true) then return HISTORY_NOW end
		if where:find('Position = 2', 1, true) then return HISTORY_BEFORE end
	end
	if tables == 'Rides' and fields:find('^_pageID=ID') then return RENAMED_ROWS end
	if tables == '_pageData' then
		local out = {}
		for t in where:gmatch("'(.-[^\\])'") do
			local title = t:gsub('\\(.)', '%1')
			table.insert(out, { PageTitle = title, PageName = 'File:' .. title })
		end
		return out
	end
	return {}
end

-- Every year page exists but 2026; [[2023]] exists.
_G.TITLE_EXISTS = function(t) return t ~= '2026 in rides' end

local YIR = require('Module:YearInReview')
local Milestones = require('Module:Milestones')
local Provenance = require('Module:Provenance')
local Scope = require('Module:Scope')

--------------------------------------------------------------------------------
print('Milestones options')
--------------------------------------------------------------------------------
CALLS = {}
local rows = Milestones.forScope(Scope.new(), {
	event = 'opened', inYear = 2023, tables = { 'Rides', 'Amusement_Parks' },
	collapseIntoPark = true, fetch = 5000,
})
local asked = {}
for _, c in ipairs(CALLS) do asked[c.tables] = true end
ok(not asked.Roller_Coasters and not asked.Water_Slides, 'tables limits the tables asked')
ok(yearIs(CALLS[1].where, 'Amusement_Parks.Opened', 2023), 'inYear reaches the park WHERE')
local pier
for _, r in ipairs(rows) do if r.page == 'Paradise Pier' then pier = r end end
eq(pier and pier.collapsed, 2, 'two Paradise Pier rides collapse on the day')
eq(pier and #pier.collapsedRows, 2, 'and are kept as collapsedRows')
local stayed = false
for _, r in ipairs(rows) do if r.page == 'Storm Surge (Paradise Pier)' then stayed = true end end
ok(stayed, 'a year-only ride at a new park does not collapse')

-- A ride linking its park through a redirect, in underscores and lower case,
-- still folds into the park's opening day.
do
	local driver = _G.CARGO_DRIVER
	_G.CARGO_DRIVER = function(tables, fields, opts)
		if tables == '_pageData' and fields:find('^_pageTitle=Title') then
			return { { Title = 'Paradise Pier old', PageName = 'Paradise Pier' } }
		end
		local out = driver(tables, fields, opts)
		if tables == 'Rides' then
			local copied = {}
			for i, r in ipairs(out) do
				local copy = {}
				for k, v in pairs(r) do copy[k] = v end
				if copy.PageTitle == 'Beach Cruiser' then copy.Park = '[[paradise_Pier_old|Paradise Pier]]' end
				copied[i] = copy
			end
			return copied
		end
		return out
	end
	local redirected = Milestones.forScope(Scope.new(), {
		event = 'opened', inYear = 2023, tables = { 'Rides', 'Amusement_Parks' },
		collapseIntoPark = true, fetch = 5000,
	})
	_G.CARGO_DRIVER = driver
	local folded, cruiser = nil, false
	for _, r in ipairs(redirected) do
		if r.page == 'Paradise Pier' then folded = r end
		if r.page == 'Beach Cruiser' then cruiser = true end
	end
	eq(folded and folded.collapsed, 2, 'a ride linking its park through a redirect still collapses')
	ok(not cruiser, 'and is not listed on its own')
end

CALLS = {}
Milestones.forScope(Scope.new(), { event = 'closed', inYear = 2023, tables = { 'Rides' } })
eq(#CALLS, 1, 'closed asks one table')
ok(yearIs(CALLS[1].where, 'Rides.Closed', 2023), 'inYear reads the event column')

--------------------------------------------------------------------------------
print('Provenance')
--------------------------------------------------------------------------------
local prev = Provenance.previousLocations({ 'Chair-O-Plane (Helter Skelter Fun Park)', 'Gear Spin', 'Break Dance (Ocean Beach Pleasure Park)' })
eq(prev['Chair-O-Plane (Helter Skelter Fun Park)'].latest.park, 'Raymond Richmond', 'latest stint is the latest Closed, not Ordering 1')
eq(prev['Chair-O-Plane (Helter Skelter Fun Park)'].stints[3].park, "Henry O'Brien", 'undated stints come last')
eq(prev['Chair-O-Plane (Helter Skelter Fun Park)'].count, 3, 'count holds every stint')
ok(prev['Gear Spin'] == nil, 'a page with no stints is absent')

CALLS = {}
local many = {}
for i = 1, 250 do table.insert(many, 'Page ' .. i) end
Provenance.previousLocations(many)
eq(#CALLS, 3, '250 pages go in three batches')

local renames = Provenance.renames({ year = 2023, table = 'Rides' })
eq(#renames, 1, 'only the real rename survives')
eq(renames[1] and renames[1].previous.name, 'Kannibal Gryderne', 'the previous name at the same location')
local sawPosition2 = false
for _, c in ipairs(CALLS) do
	if c.tables == 'History' and c.where:find('Position = 2 AND _pageID IN (18102,45439,999)', 1, true) then sawPosition2 = true end
end
ok(sawPosition2, 'previous names are asked by page ID at LocationOrdering 0')

--------------------------------------------------------------------------------
print('Model')
--------------------------------------------------------------------------------
local m = YIR.model(2023, 'rides')
eq(m.counts.moved, 5, 'five rides moved')
eq(m.counts.movedOnRoad, 1, 'one on the road')
eq(m.counts.movedToPark, 4, 'four to a park')
eq(m.counts.opened, #OPENED - 5, 'everything else opened for the first time, opening-day rides included')
eq(m.counts.travelling, 1, 'one new travelling ride')
eq(m.counts.closed, #CLOSED, 'every closure counted')
ok(m.parkList == nil and m.counts.parks == nil, 'the type page carries no parks')

local asked = {}
for _, c in ipairs(CALLS) do asked[c.tables] = true end

local function find(list, page)
	for _, item in ipairs(list) do if item.page == page then return item end end
end
ok(not find(m.fresh, 'Break Dance (Ocean Beach Pleasure Park)'), 'a moved ride is not new')
ok(find(m.fresh, 'Beach Cruiser'), 'a ride that opened with its park is simply new')
local cop = find(m.movedIn, 'Chair-O-Plane (Helter Skelter Fun Park)')
eq(cop and cop.from.text, 'Raymond Richmond', 'came from the showman it left last')
ok(find(m.road, 'Chaos (Denzil Danter)'), 'new and travelling is on the road list')

local tallest = m.records[1]
eq(tallest and tallest.entries[2].page, 'Dragonwatch', 'a moved ride is not the second-tallest new one')
eq(m.mostAtPark[1] and m.mostAtPark[1].n, 4, 'Carowinds leads most at one park')
eq(m.closed[1].page, 'Seabreeze Flyers', 'closed, longest-running first')
eq(m.closureCluster and m.closureCluster.n, 5, 'MarineLand removed five')
eq(#m.renames, 1, 'one rename')
eq(m.months[4], 3, 'April holds the three Carowinds rides known to the day')
eq(m.yearOnly, 7, 'the year-only openings are counted apart')

local stripPages = {}
for _, item in ipairs(m.strip) do table.insert(stripPages, item.page) end
eq(table.concat(stripPages, ','), 'Serengeti Flyer,Beach Cruiser,Air Racers (Carowinds),Tundra Twister,Draken Falls',
	'one per month, first known to the day with a photo, one per park; a thin year fills from the rest')

--------------------------------------------------------------------------------
print('Summary')
--------------------------------------------------------------------------------
local html = YIR.render(m)
local BASE = '//coasterpedia.net/wiki/Rides?'
ok(html:find('[' .. BASE .. 'moved=no&opened_max=2023&opened_min=2023&sort=opened-asc Browse all 18 →]', 1, true),
	'the Opened tile links to the browser: this year, never moved')
ok(html:find('[' .. BASE .. 'moved=yes&opened_max=2023&opened_min=2023&sort=opened-asc Browse all 5 →]', 1, true),
	'the Moved tile: this year, has moved')
ok(html:find('[' .. BASE .. 'closed_max=2023&closed_min=2023&sort=closed-asc Browse all 8 →]', 1, true),
	'the Closed tile: closed this year')
ok(html:find('[[#Also in 2023|See them below]]', 1, true), 'renamed points down the page')
ok(not html:find('New parks', 1, true), 'no parks on a type page')
ok(not html:find('cp-yir__table', 1, true), 'no tables: the browser lists')
ok(html:find('== In pictures ==', 1, true), 'the strip')
ok(html:find('== When they opened ==', 1, true), 'the chart')
ok(html:find('== The new rides ==', 1, true), 'the ranked lists')
ok(html:find('== Biggest new rides ==', 1, true), 'biggest')
ok(html:find('== Also in 2023 ==', 1, true), 'moved, closed, renamed')

-- Where: the United States leads, its count links to the browser filtered to it.
ok(html:find('[[USA|United States]]', 1, true), 'a country names its page')
ok(html:find('[' .. BASE .. 'country=USA&moved=no&opened_max=2023&opened_min=2023&sort=opened-asc 15]', 1, true),
	'its count is the browser, filtered to the country')
ok(html:find('<span class="cp-yir__flag"><span class="flag-icon">[[File:USA.svg', 1, true), 'with its flag')
ok(html:find('[' .. BASE .. 'moved=no&opened_max=2023&opened_min=2023&sort=opened-asc&travelling=1 1]', 1, true),
	'the road count links to travelling rides')
-- Makers: Zamperla leads, the name to its article, the count to the browser.
ok(html:find('[[Zamperla|Zamperla]]', 1, true), 'a manufacturer names its article')
ok(html:find('manufacturer=Zamperla&moved=no', 1, true), 'and its count filters by it')
ok(html:find('type=Frisbee', 1, true), 'a ride type filters by type')
ok(html:find('cp-yir__rank-fill cp-yir__rank-fill--ride" style="width:100.0%', 1, true), 'the leader is the full bar')

-- Also in 2023.
ok(html:find('went out with a new showman', 1, true), 'moved on the road, in words')
ok(html:find('moved=yes&opened_max=2023&opened_min=2023&sort=opened-asc&travelling=1 Browse them →', 1, true),
	'and a link to them')
ok(html:find('83 years', 1, true) and html:find('Seabreeze Flyers', 1, true), 'the longest-running closure')
ok(html:find('All 8 closures →', 1, true), 'closures end on the browser')
ok(html:find('was Kannibal Gryderne, 2001–2022', 1, true), 'a rename with its old name and years')

--------------------------------------------------------------------------------
print('Year page')
--------------------------------------------------------------------------------
_G.CURRENT_TITLE = '2023'
local y = YIR.yearModel(2023)
local rides
for _, t in ipairs(y.types) do if t.key == 'rides' then rides = t end end
eq(rides.new, #OPENED - 5, 'the year page counts new rides as the rides page does')
eq(rides.moved, 5, 'and moved')
eq(rides.closed, #CLOSED, 'and closed')
eq(#y.parks, 2, 'two parks opened')
eq(y.byPark['Paradise Pier'] and y.byPark['Paradise Pier'].rides, 3, 'Paradise Pier: three new rides that year')

-- A ride linking its park through a redirect, in underscores and lower case,
-- still counts on the park's card.
do
	local driver = _G.CARGO_DRIVER
	_G.CARGO_DRIVER = function(tables, fields, opts)
		if tables == '_pageData' and fields:find('^_pageTitle=Title') then
			return { { Title = 'Paradise Pier old', PageName = 'Paradise Pier' } }
		end
		local rows = driver(tables, fields, opts)
		if tables == 'Rides' then
			local out = {}
			for i, r in ipairs(rows) do
				local copy = {}
				for k, v in pairs(r) do copy[k] = v end
				if copy.PageTitle == 'Beach Cruiser' then copy.Park = '[[paradise_Pier_old|Paradise Pier]]' end
				out[i] = copy
			end
			return out
		end
		return rows
	end
	local ry = YIR.yearModel(2023)
	_G.CARGO_DRIVER = driver
	eq(ry.byPark['Paradise Pier'] and ry.byPark['Paradise Pier'].rides, 3,
		'a ride linking its park through a redirect counts on the park card')
	eq(ry.byPark['Paradise Pier old'], nil, 'and not under the redirect')
end
eq(y.closedParks[1].page, 'Coney Island (Ohio)', 'closed parks, longest-running first')
eq(y.closedParks[1].ran, 137, 'Coney Island ran 137 years')
eq(y.closedParks[#y.closedParks].page, 'Sega World Oe', 'an unknown opening sorts last')
local yh = YIR.yearRender(y)
ok(yh:find('[[2023 in rides|New rides]]', 1, true), 'each type tile leads to its page')
ok(yh:find('== New parks ==', 1, true), 'the parks live here')
ok(yh:find('[[File:Paradise Pier 2023 01.jpg|480px|alt=|link=Paradise Pier]]', 1, true), 'a park card leads with its photo')
ok(yh:find('cp-yir__with-mark cp-yir__with-mark--ride"></span>3 rides', 1, true), 'what else opened there: a mark and its words')
ok(yh:find('== Parks that closed ==', 1, true), 'closed parks')
ok(yh:find('137 years', 1, true), 'with how long they ran')
ok(yh:find('23+ years', 1, true), 'an uncertain opening gives the least it ran')
do
	local sega
	for _, p in ipairs(y.closedParks) do if p.page == 'Sega World Oe' then sega = p end end
	eq(sega and sega.ran, 23, 'Sega World Oe ran at least 23 years')
	eq(sega and sega.ranAtLeast, true, 'and says it is the least')
end
ok(yh:find('[[Attractions by year|All years]]', 1, true), 'the switcher ends on all years')
ok(yh:find('== When they opened ==', 1, true), 'the year page charts its months')
ok(yh:find('cp-yir__chart-name">[[2023 in rides|Rides]]<', 1, true), 'a row names its type and leads to its page')
local monthsTotal = rides.yearOnly
for i = 1, 12 do monthsTotal = monthsTotal + rides.months[i] end
eq(monthsTotal, rides.new, 'every new ride is in a month or counted as year-only')
eq(rides.months[4], 3, 'April holds the three Carowinds rides, as on the rides page')

--------------------------------------------------------------------------------
print('Entry')
--------------------------------------------------------------------------------
local yr, t = YIR._resolve({}, '2023 in water slides')
eq(yr, 2023, 'year from the title')
eq(t, 'water slides', 'type from the title')
_G.FRAME.args = {}
_G.FRAME.getParent = function() return { args = {} } end
_G.CURRENT_TITLE = '2023'
local out = YIR.year(_G.FRAME)
ok(out:find('<div class="cp-yir cp-module-page">', 1, true) and out:find('== New parks ==', 1, true), 'the year page from its title')
ok(out:find('<p>Counted from attraction and park articles. Edit one to change a number.</p>', 1, true), 'a module writes the year page, and it says what to edit')
_G.CURRENT_TITLE = 'Template:Ride In Year'
_G.FRAME.getParent = function() return { args = { '2023' } } end
ok(YIR.main(_G.FRAME):find('give a year and a type', 1, true), 'no type is an error, not a crash')

--------------------------------------------------------------------------------
print('A year still to come')
--------------------------------------------------------------------------------
local fm = YIR.model(2027, 'rides', { today = 2026 })
ok(fm.future, '2027 read in 2026 is to come')
eq(fm.counts.announced, #ANNOUNCED, 'every Opening row is announced')
eq(fm.counts.travelling, 1, 'one on the road')
eq(fm.statuses[1].label, 'under construction', 'statuses counted raw, lower-cased, largest first')
eq(fm.statuses[1].n, 3, 'three under construction, however they are capitalised')
eq(#fm.dated, 1, 'one known to the month')
local fh = YIR.render(fm)
ok(fh:find('Announced to open', 1, true), 'the tile says announced')
ok(not fh:find('Opened for the first time', 1, true), 'never opened')
ok(fh:find('3 under construction · 1 planned', 1, true), 'by status')
ok(fh:find('[' .. BASE .. 'opening_max=2027&opening_min=2027&sort=opening-asc Browse all 4 →]', 1, true),
	'the browser, filtered by Opening')
ok(fh:find('[[Durango]], Mar', 1, true), 'the one with a date')
ok(fh:find('== Announced rides ==', 1, true), 'where and who')
ok(fh:find('country=USA&opening_max=2027&opening_min=2027&sort=opening-asc 2]', 1, true),
	'a country count filters announced, not opened')
ok(fh:find('manufacturer=Vekoma&opening_max=2027', 1, true), 'and a maker count')
eq(fm.due[3], 1, 'Durango is due in March')
eq(fm.dueYearOnly, 3, 'the rest have no month')
ok(fh:find('== When they open ==', 1, true), 'a year to come charts its months')
ok(fh:find('cp-yir__bar-fill--due', 1, true), 'hatched, as not yet open')
ok(not fh:find('cp-yir__bar-fill cp-yir__bar-fill--ride"', 1, true), 'and nothing solid')
ok(fh:find('>Announced</span>', 1, true), 'the key says announced')
ok(not fh:find('>Opened</span>', 1, true), 'and names no opened fill it does not draw')
ok(fh:find('with no month announced', 1, true), 'the year-only ones beside it')
for _, gone in ipairs({ 'In pictures', 'When they opened', 'Biggest new', 'Also in 2027' }) do
	ok(not fh:find(gone, 1, true), 'nothing has happened yet: no ' .. gone)
end
local none = YIR.render(YIR.model(2029, 'rides', { today = 2026 }))
ok(none:find('Nothing is announced for rides in 2029 yet.', 1, true), 'an empty year to come says announced')

local fy = YIR.yearRender(YIR.yearModel(2027, { today = 2026 }))
ok(fy:find('[[2027 in rides|Rides announced]]', 1, true), 'the year page counts announced too')
ok(fy:find('== Parks announced to open ==', 1, true), 'and its parks')
ok(not fy:find('Parks that closed', 1, true), 'no closures in a year to come')
ok(fy:find('== When they open ==', 1, true), 'the year page charts what is announced')
ok(fy:find('3 with no month announced', 1, true), 'a row counts its unplaced ones')

--------------------------------------------------------------------------------
print('The current year')
--------------------------------------------------------------------------------
local cm = YIR.model(2023, 'rides', { today = 2023 })
eq(cm.counts.due, #DUE, 'this year\'s Opening rows are still due')
ok(YIR.render(cm):find('[' .. BASE .. 'opening_max=2023&opening_min=2023&sort=opening-asc 2 still due this year]', 1, true),
	'on the Opened tile, into the browser')
ok(not YIR.render(m):find('still due', 1, true), 'a past year has nothing due')
ok(not YIR.render(m):find('cp-yir__chart-key', 1, true), 'nor a key to tell it apart')
eq(cm.due[10], 1, 'Later Spin is due in October')
eq(cm.dueYearOnly, 1, 'Late Spin has no month')
eq(cm.months[4], 3, 'what opened is charted as before')
local ch = YIR.render(cm)
ok(ch:find('by month, and what is still due', 1, true), 'the heading says the chart holds both')
ok(ch:find('cp-yir__bar-n cp-yir__bar-n--due">1<', 1, true), 'the due count is its own, lighter number')
ok(ch:find('>Opened</span>', 1, true) and ch:find('>Still due</span>', 1, true), 'a key names both fills')
ok(ch:find('still due, with no month announced', 1, true), 'the year-only one beside the bars')
-- Stacked: in a month with both, the due fill sits above the opened fill.
local cy = YIR.yearModel(2023, { today = 2023 })
local cr
for _, t in ipairs(cy.types) do if t.key == 'rides' then cr = t end end
eq(cr.dueMonths[10], 1, 'the year page stacks the same due month')
cy.types[2].months[10] = 2
local stacked = YIR.yearRender(cy)
ok(stacked:find('cp%-yir__bar%-fill%-%-due cp%-yir__bar%-fill%-%-ride"[^<]*></span><span class="cp%-yir__bar%-fill cp%-yir__bar%-fill%-%-ride"'),
	'due is stacked on top of opened')
print(stacked:match("bar%-fill%-%-due.-</div>")) ok(stacked:find('1 still due with no month announced', 1, true), 'the row aside counts it')
ok(YIR.yearRender(YIR.yearModel(2023, { today = 2023 })):find('2 still due this year', 1, true),
	'the year page says it too')

--------------------------------------------------------------------------------
print('Empty year')
--------------------------------------------------------------------------------
OPENED, CLOSED, PARKS, HISTORY_NOW = {}, {}, {}, {}
local empty = YIR.render(YIR.model(2023, 'rides'))
ok(empty:find('Nothing is recorded for rides in 2023 yet.', 1, true), 'an empty year says so once')
ok(not empty:find('cp-yir__tiles', 1, true), 'and draws nothing else')

-- A2026-10-18: a date certainly in the year counts there though it has no
-- exact date; an approximate one never does.
do
	local saved, seen = _G.CARGO_DRIVER, {}
	_G.CARGO_DRIVER = function(tables, fields, args)
		table.insert(seen, { tables = tables, fields = fields, where = (args or {}).where or '' })
		return { { PageTitle = 'Summer Ride', Name = 'Summer Ride', Edtf = '2023-22', Earliest = '2023-01-01' } }
	end
	local rows = Milestones.forScope(Scope.new(), { event = 'opened', inYear = 2023, tables = { 'Rides' } })
	_G.CARGO_DRIVER = saved
	local q = seen[1] or { fields = '', where = '' }
	ok(q.fields:find('Rides.Opened_EDTF=Edtf', 1, true), 'inYear reads the date as written')
	ok(q.where:find('Rides.Opened_EDTF NOT LIKE "%~%"', 1, true), 'an approximate date is in no year')
	ok(not q.where:find('Rides.Opened IS NOT NULL', 1, true), 'an uncertain date is not ruled out for lacking an exact one')
	eq(rows[1] and rows[1].date, '2023-01-01', 'it reads as its earliest day')
	eq(rows[1] and rows[1].precision, '3', 'at year precision')
	eq(rows[1] and rows[1].edtf, '2023-22', 'with the date as written beside it')
end

print(('%d passed, %d failed'):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
