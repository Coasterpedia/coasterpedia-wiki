-- Offline test batteries. Run: lua5.4 tests/run_tests.lua (from harness/)

local H = require('bootstrap')
local cargo = H.cargo

local CargoUtils   = require('Module:CargoUtils')
local ParkRoster   = require('Module:ParkRoster')
local ImageSubjects = require('Module:ImageSubjects')
local ImageGallery = require('Module:ImageGallery')

--------------------------------------------------------------------------------
-- tiny assert framework
--------------------------------------------------------------------------------

local passed, failed = 0, 0
local function ok(cond, msg)
	if cond then passed = passed + 1
	else failed = failed + 1; print('  FAIL: ' .. tostring(msg)) end
end
local function eq(a, b, msg)
	if a == b then passed = passed + 1
	else failed = failed + 1
		print(string.format('  FAIL: %s\n    expected: %s\n    got:      %s',
			tostring(msg), tostring(b), tostring(a)))
	end
end
local function battery(name, fn)
	print('== ' .. name)
	fn()
end

-- Every ImageGallery gather projects two columns beyond the photo's own: Via,
-- the _pageData title the row was reached through, and Target, the page that
-- title resolves to. Together with the Images value that was joined against Via
-- they are what the collation guard re-checks in Lua, the SQL being unable to
-- tell "SpinOsaurus" from "Spinosaurus".
--
-- They are filled in here rather than fixture by fixture because they are not
-- facts about a photo — they are what the join did with it, and the join is the
-- mock's job. Defaults describe the ordinary row: a photo tagged with the page's
-- own title, reached through the page's own _pageData row. A fixture that means
-- something else — a redirect, or a row the collation only pretended to match —
-- states the fields itself and keeps them.
local IMAGES_JOIN_TABLES = 'Images=I,_pageData=PD'
local function fillJoinColumns(tables, args, rows)
	if tables ~= IMAGES_JOIN_TABLES or type(rows) ~= 'table' then return rows end
	-- Per-page gathers name one title in the WHERE; the batch names many and
	-- carries the answer per row, in Subject.
	local page = ((args or {}).where or ''):match('PD._pageNameOrRedirect = "(.-)"')
	for _, row in ipairs(rows) do
		local reached = page or row.Subject
		if row.Target == nil then row.Target = reached end
		if row.Via    == nil then row.Via    = reached end
		if row.Attraction == nil then row.Attraction = row.Via end
	end
	return rows
end

-- Build a cargo responder from a list of {match=fn(tables,fields,args)->bool, rows=...}
-- Falls through in order; returns {} if nothing matches.
local function responder(rules)
	local function answer(tables, fields, args)
		for _, r in ipairs(rules) do
			if r.match(tables, fields, args) then
				local rows = type(r.rows) == 'function'
					and r.rows(tables, fields, args) or r.rows
				return fillJoinColumns(tables, args, rows), true
			end
		end
		return {}, false
	end
	return function(tables, fields, args)
		local rows, matched = answer(tables, fields, args)
		-- CargoUtils.resolvePageTitles asks for many titles at once. A rule that
		-- answers the batch itself (rows carrying Title) is taken as written;
		-- otherwise each title is put to the rules as the one-title question
		-- resolvePageTitle asks, so a fixture keyed per title answers either shape.
		-- Only the resolver's own shape: other _pageData reads over a title list
		-- (MainPage's manual-image lookup) are answered as written.
		local where = (args or {}).where or ''
		if tables ~= '_pageData' or fields ~= '_pageTitle=Title,_pageNameOrRedirect=PageName'
				or (matched and rows[1] and rows[1].Title) then
			return rows
		end
		local out = {}
		-- quoteList single-quotes each title and escapeSql backslash-escapes, so
		-- escaped characters are parked before splitting and unescaped after.
		local list = (where:match('_pageTitle IN (%b())') or '')
			:gsub('\\(.)', function(c) return '\0' .. string.byte(c) .. '\0' end)
		for quoted in list:gmatch("'(.-)'") do
			local title = quoted:gsub('%z(%d+)%z', function(b) return string.char(tonumber(b)) end)
			local single = { where = '_pageTitle = "' .. title .. '" AND _pageNamespace = 0' }
			for _, row in ipairs((answer('_pageData', '_pageNameOrRedirect=PageName', single))) do
				out[#out + 1] = { Title = title, PageName = row.PageName }
			end
		end
		return out
	end
end
local function isTable(name) return function(t) return t == name end end
local function fieldsHave(sub) return function(_, f) return (f or ''):find(sub, 1, true) ~= nil end end

--------------------------------------------------------------------------------
battery('statusRank + sort', function()
	local sr = ImageSubjects._statusRank
	eq(sr('operating'), 1, 'operating=1')
	eq(sr('Operating'), 1, 'case-insensitive')
	eq(sr('standing but not operating'), 2, 'sbno=2')
	eq(sr('defunct'), 6, 'defunct=6')
	eq(sr('cancelled'), 8, 'cancelled=8')
	eq(sr('unknown'), 9, 'unknown=9')
	eq(sr(''), 9, 'empty -> unknown rank')
	eq(sr(nil), 9, 'nil -> unknown rank')
	eq(sr('Relocated'), 10, 'unrecognised -> after unknown')

	local rows = {
		{ name = 'Zephyr',  status = 'operating', present = true },
		{ name = 'Apple',   status = 'operating', present = true },
		{ name = 'Old Two', status = 'Relocated', present = false },
		{ name = 'Corkscrew', status = 'defunct', present = true },
		{ name = 'Old One', status = 'Relocated', present = false },
	}
	ImageSubjects._sortRoster(rows)
	eq(rows[1].name, 'Apple',   'present operating, alpha first')
	eq(rows[2].name, 'Zephyr',  'present operating, alpha second')
	eq(rows[3].name, 'Corkscrew', 'present defunct below operating')
	eq(rows[4].name, 'Old One', 'formerly pinned to bottom, alpha')
	eq(rows[5].name, 'Old Two', 'formerly pinned to bottom, alpha')
end)

--------------------------------------------------------------------------------
battery('titleStem', function()
	local ts = ImageSubjects.titleStem
	eq(ts({ name = 'Nemesis', park = 'Alton Towers', year = 2017 }),
		'Nemesis (Alton Towers) 2017', 'name+park+year')
	eq(ts({ name = 'London Eye', year = 2019 }),
		'London Eye 2019', 'standalone name+year')
	eq(ts({ year = 2026 }),
		'Unidentified photo 2026', 'no subject fallback')
	eq(ts({ name = 'Nemesis', park = 'Alton Towers' }),
		'Nemesis (Alton Towers)', 'no year omits cleanly')
	eq(ts({ name = 'X', park = 'Y', year = '' }),
		'X (Y)', 'empty year treated as absent')
	-- never the raw type label as identity
	ok(ts({ year = 2026 }):find('Unidentified', 1, true) ~= nil, 'unknown -> Unidentified photo')
end)

--------------------------------------------------------------------------------
battery('nearClause + haversine', function()
	eq(ImageSubjects._nearClause('Coordinates', 52.987, -1.891, 10),
		'Coordinates NEAR (52.987,-1.891,10 km)', 'NEAR literal with unit + space')
	eq(ImageSubjects._nearClause('Coord', 41.313197, 69.299348, 5),
		'Coord NEAR (41.313197,69.299348,5 km)', 'NEAR preserves precision')

	-- Alton Towers (52.99106,-1.892265) -> Alton Towers Waterpark
	-- (52.984988,-1.875981): about 1.3 km.
	local d = ImageSubjects._haversineKm(52.99106, -1.892265, 52.984988, -1.875981)
	ok(d > 1.0 and d < 1.6, 'AT -> Waterpark ~1.3km (got ' .. string.format('%.3f', d) .. ')')
	eq(ImageSubjects._haversineKm(0, 0, 0, 0), 0, 'identical points -> 0')
end)

--------------------------------------------------------------------------------
battery('currentWhere / formerlyWhere', function()
	cargo.reset()
	-- findAllTitlesForPage hits _pageData; empty -> {parkPage}
	local titles = CargoUtils.findAllTitlesForPage('Alton Towers')
	eq(#titles, 1, 'no redirects -> single title')
	eq(titles[1], 'Alton Towers', 'title is the park itself')

	local w = ParkRoster._currentWhere({ 'Alton Towers' })
	eq(w,
		'(COALESCE(Park,"") LIKE "%[[Alton Towers]]%" OR COALESCE(Park,"") LIKE "%[[Alton Towers|%")'
		.. ' AND _pageNamespace = 0',
		'canonical park match + namespace')
	eq(ParkRoster._currentWhere({}), nil, 'no titles -> nil clause')
end)

--------------------------------------------------------------------------------
battery('ParkRoster.getRoster merge', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },  -- no redirects
		{ match = function(t, f) return t == 'Roller_Coasters' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Owner,Category1,Category2,Category3,Category4,Category5,Category6' end,
		  rows = {
			{ _pageName = 'Nemesis Reborn', Name = 'Nemesis Reborn', Status = 'operating', Lat = '52.9', Lon = '-1.9' },
			{ _pageName = 'Corkscrew (Alton Towers)', Name = 'Corkscrew', Status = 'defunct',
			  Opened = '1980-01-01', Opened_EDTF = '1980', Closed_EDTF = '[..2008]' },
		  } },
		{ match = function(t, f) return t == 'Rides' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Owner,Indoor' end,
		  rows = { { _pageName = 'Hex', Name = 'Hex', Status = 'operating' } } },
		{ match = function(t, f) return t == 'Water_Slides' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Environment' end,
		  rows = {} },
		-- stints whose former Park is Alton Towers
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end,
		  rows = {
			{ _pageName = 'Big Apple (Great Yarmouth Pleasure Beach)', Name = '', Park = '[[Alton Towers]]',
			  Opened = '1982', Closed = '1997', PastCoord = '' },
			{ _pageName = 'Katapul', Name = 'New Beast', Park = '[[Alton Towers]]',
			  Opened = '1990', Closed = '1996', PastCoord = '' },
			{ _pageName = 'Uncertain Stint', Name = 'Mystery', Park = '[[Alton Towers]]',
			  Opened_EDTF = '198X', Closed_EDTF = '[1997..1998]', PastCoord = '' },
		  } },
		-- attraction info lookup for the two formerly pages (name fallback)
		{ match = function(t, f) return t == 'Roller_Coasters' and f == '_pageName,Name,Image' end,
		  rows = {
			{ _pageName = 'Big Apple (Great Yarmouth Pleasure Beach)', Name = 'Big Apple' },
			{ _pageName = 'Katapul', Name = 'Katapul' },
		  } },
	}))

	local roster = ParkRoster.getRoster('Alton Towers')
	-- 3 current + 3 formerly
	eq(#roster, 6, 'row count')

	local byPage = {}
	for _, r in ipairs(roster) do byPage[r.page] = r end

	-- EDTF (A9) rides beside the Date, and alone when the date is uncertain
	eq(byPage['Corkscrew (Alton Towers)'].openedEdtf, '1980', 'current openedEdtf')
	eq(byPage['Corkscrew (Alton Towers)'].closedEdtf, '[..2008]', 'current closedEdtf')
	eq(byPage['Corkscrew (Alton Towers)'].closed, nil, 'uncertain close leaves closed empty')
	eq(byPage['Uncertain Stint'].openedEdtf, '198X', 'stint openedEdtf')
	eq(byPage['Uncertain Stint'].closedEdtf, '[1997..1998]', 'stint closedEdtf')
	eq(byPage['Hex'].openedEdtf, nil, 'no date, no EDTF')

	eq(byPage['Nemesis Reborn'].present, true, 'current present flag')
	eq(byPage['Nemesis Reborn'].status, 'operating', 'current status carried')
	eq(byPage['Nemesis Reborn'].lat, 52.9, 'Coord__lat parsed to number')
	eq(byPage['Nemesis Reborn'].lon, -1.9, 'Coord__lon parsed to number')
	eq(byPage['Corkscrew (Alton Towers)'].lat, nil, 'no coord -> lat nil')
	eq(byPage['Corkscrew (Alton Towers)'].lon, nil, 'no coord -> lon nil')

	local ba = byPage['Big Apple (Great Yarmouth Pleasure Beach)']
	eq(ba.present, false, 'formerly present=false')
	eq(ba.status, 'Relocated', 'synthetic Relocated status')
	eq(ba.name, 'Big Apple', 'empty former name -> current name fallback')
	eq(ba.formerName, nil, 'formerName nil when stint Name empty')
	eq(ba.opened, '1982', 'stint opened carried')
	eq(ba.nowAt, nil, 'nowAt off by default')

	local kat = byPage['Katapul']
	eq(kat.name, 'New Beast', 'present former name used over current')
	eq(kat.formerName, 'New Beast', 'formerName carried')
	eq(kat.currentTable, 'Roller_Coasters', 'formerly row carries current table (for type scoping)')
end)

--------------------------------------------------------------------------------
battery('ParkRoster resolveRelocation -> nowAt', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Owner,Category1,Category2,Category3,Category4,Category5,Category6' end, rows = {} },
		{ match = function(t, f) return t == 'Rides' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Owner,Indoor' end, rows = {} },
		{ match = function(t, f) return t == 'Water_Slides' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Environment' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end,
		  rows = { { _pageName = 'Big Apple (Great Yarmouth Pleasure Beach)', Name = '',
		             Park = '[[Alton Towers]]', Opened = '1982', Closed = '1997', PastCoord = '' } } },
		{ match = function(t, f) return t == 'Roller_Coasters' and f == '_pageName,Name,Image,Park' end,
		  rows = { { _pageName = 'Big Apple (Great Yarmouth Pleasure Beach)', Name = 'Big Apple',
		             Park = '[[Great Yarmouth Pleasure Beach]]' } } },
	}))

	local roster = ParkRoster.getRoster('Alton Towers', { resolveRelocation = true })
	eq(#roster, 1, 'one formerly row')
	eq(roster[1].nowAt, '[[Great Yarmouth Pleasure Beach]]',
		'nowAt carries raw current Park fact when resolveRelocation')
end)

--------------------------------------------------------------------------------
battery('ImageSubjects.getRidesForPark order + projection', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Owner,Category1,Category2,Category3,Category4,Category5,Category6' end,
		  rows = {
			{ _pageName = 'Corkscrew (Alton Towers)', Name = 'Corkscrew', Status = 'defunct' },
			{ _pageName = 'The Smiler', Name = 'The Smiler', Status = 'operating' },
			{ _pageName = 'Nemesis Reborn', Name = 'Nemesis Reborn', Status = 'operating', Lat = '52.9', Lon = '-1.9' },
		  } },
		{ match = function(t, f) return t == 'Rides' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Owner,Indoor' end, rows = {} },
		{ match = function(t, f) return t == 'Water_Slides' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Environment' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end,
		  rows = { { _pageName = 'Big Apple (Great Yarmouth Pleasure Beach)', Name = '',
		             Park = '[[Alton Towers]]', Opened = '1982', Closed = '1997', PastCoord = '' } } },
		{ match = function(t, f) return t == 'Roller_Coasters' and f == '_pageName,Name,Image' end,
		  rows = { { _pageName = 'Big Apple (Great Yarmouth Pleasure Beach)', Name = 'Big Apple' } } },
	}))

	local rides = ImageSubjects.getRidesForPark('Alton Towers')
	eq(#rides, 4, 'row count')
	eq(rides[1].name, 'Nemesis Reborn', 'operating, alpha first')
	eq(rides[2].name, 'The Smiler', 'operating, alpha second')
	eq(rides[3].name, 'Corkscrew', 'defunct below operating')
	eq(rides[4].name, 'Big Apple', 'formerly pinned to bottom')
	eq(rides[4].present, false, 'bottom row is formerly')
	eq(rides[1].statusRank, 1, 'projection carries statusRank')
	eq(rides[3].statusRank, 6, 'defunct rank projected')
	eq(rides[1].type, 'coaster', 'present ride type from its source table')
	eq(rides[1].lat, 52.9, 'present ride lat projected')
	eq(rides[1].lon, -1.9, 'present ride lon projected')
	eq(rides[2].lat, nil, 'coordless present ride -> lat nil')
	eq(rides[4].type, 'coaster', 'formerly ride type derived from currentTable')
	eq(rides[4].lat, nil, 'formerly ride has no lat')
end)

--------------------------------------------------------------------------------
battery('ImageSubjects.searchAttractions dedupe + park + order', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end,
		  rows = function(_, _, args)
			-- Two same-named coasters at different parks (name collision case)
			if (args.where or ''):find('IN (', 1, true) then return {} end
			return {
				{ _pageName = '4 Ring Roller Coaster (Daguan Park)', Name = '4 Ring Roller Coaster',
				  Park = '[[Daguan Park]]', Status = 'operating', Coord = '' },
				{ _pageName = '4 Ring Roller Coaster (Taolin Happy World)', Name = '4 Ring Roller Coaster',
				  Park = '[[Taolin Happy World]]', Status = 'defunct', Coord = '' },
			}
		  end },
		{ match = function(t, f) return t == 'Rides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end, rows = {} },
		{ match = function(t, f) return t == 'Water_Slides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
	}))

	local res = ImageSubjects.searchAttractions('4 Ring')
	eq(#res, 2, 'both collisions returned')
	eq(res[1].name, '4 Ring Roller Coaster', 'name carried')
	eq(res[1].park, 'Daguan Park', 'operating first, park display disambiguates')
	eq(res[2].park, 'Taolin Happy World', 'defunct second')
	ok(res[1].statusRank <= res[2].statusRank, 'ordered by status rank')
end)

--------------------------------------------------------------------------------
-- The real shape of Billy Irvin's two Dodgems on 2026-08-03: same Name, told
-- apart only by the qualifier in the page title, and one of them carrying a
-- photo tagged with the OTHER's title. Typing the title of the page you want has
-- to reach that page; before the title clause it reached the tables not at all,
-- and the mis-tagged photo was the only thing the search could offer.
--
-- The responder evaluates the WHERE for real, so a regression to Name-only fails
-- here rather than passing on rows the query would never have returned.
battery('searchAttractions finds a disambiguated namesake by its page title', function()
	local DODGEMS = {
		{ _pageName = 'Dodgems (Billy Irvin)', Name = 'Dodgems',
		  Park = 'Billy Irvin (UK)', Status = 'operating', Coord = '',
		  Owner = '', Location = 'Travelling' },
		{ _pageName = 'Dodgems (Billy Irvin; opened 2008)', Name = 'Dodgems',
		  Park = '', Status = 'operating', Coord = '',
		  Owner = 'Billy Irvin', Location = '' },
	}
	-- Cargo LIKE with the '%q%' pattern the module builds: a case-insensitive
	-- substring test. Enough to decide which rows a WHERE would have returned.
	local function likeRows(where)
		local out = {}
		for _, row in ipairs(DODGEMS) do
			for column, pattern in where:gmatch('(%w+) LIKE "%%(.-)%%"') do
				local value = row[column] or row['_' .. column]
				if column == '_pageName' then value = row._pageName end
				if value and value:lower():find(pattern:lower(), 1, true) then
					table.insert(out, row)
					break
				end
			end
		end
		return out
	end
	local function ridesRule(t, f) return t == 'Rides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end

	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = ridesRule, rows = function(_, _, args)
			-- The batched current-row lookup for stint pages, not a name search.
			if (args.where or ''):find('IN (', 1, true) then return {} end
			return likeRows(args.where or '')
		  end },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		-- The photo that carried the whole search before: documented against
		-- "Dodgems (Billy Irvin)" while sitting on the 2008 page.
		{ match = function(t, f) return t == 'Images' and f:find('Attraction,Park', 1, true) == 1 end, rows = {
			{ Attraction = 'Dodgems (Billy Irvin)', Park = '', Operator = '' },
		} },
	}))

	local res = ImageSubjects.searchAttractions('Dodgems (Billy Ir', { type = 'ride' })
	local byPage = {}
	for _, r in ipairs(res) do byPage[r.page] = r end
	eq(#res, 2, 'both namesakes returned, and the Images row duplicates neither')
	ok(byPage['Dodgems (Billy Irvin)'] ~= nil, 'the older page is reachable by title')
	ok(byPage['Dodgems (Billy Irvin; opened 2008)'] ~= nil, 'the 2008 page is reachable by title')
	eq(byPage['Dodgems (Billy Irvin; opened 2008)'].source, 'Rides',
		'the 2008 page comes from its attraction row, not from a photo tag')
	-- Each keeps the showman its own convention records, so the two rows read
	-- differently in the picker even though both are named "Dodgems".
	eq(byPage['Dodgems (Billy Irvin)'].operator, 'Billy Irvin (UK)',
		'older convention: showman from the unlinked Park')
	eq(byPage['Dodgems (Billy Irvin; opened 2008)'].operator, 'Billy Irvin',
		'newer convention: showman from Owner')

	-- The qualifier is searchable in its own right: neither row records "Billy
	-- Irvin" in Name, so this only works through the title clause.
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = ridesRule, rows = function(_, _, args)
			if (args.where or ''):find('IN (', 1, true) then return {} end
			return likeRows(args.where or '')
		  end },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		{ match = function(t, f) return t == 'Images' and f:find('Attraction,Park', 1, true) == 1 end, rows = {} },
	}))
	eq(#ImageSubjects.searchAttractions('Billy Irvin', { type = 'ride' }), 2,
		'a showman search reaches both rides through their titles')
end)

--------------------------------------------------------------------------------
battery('fold: accents come off, both cases, matching the wiki collation', function()
	local fold = ImageSubjects._fold
	eq(fold('Mühle'), 'muhle', 'umlaut folds and lowercases')
	eq(fold('Översnurra'), 'oversnurra', 'uppercase umlaut folds')
	eq(fold('Sørlandet'), 'sorlandet', 'slashed o folds')
	eq(fold('Færgen'), 'faergen', 'ash expands to two letters')
	eq(fold('Straße'), 'strasse', 'eszett expands')
	eq(fold('Łódź'), 'lodz', 'stroked l and acute z')
	eq(fold('Wild Mouse'), 'wild mouse', 'plain ASCII is just lowercased')
	eq(fold(''), '', 'empty stays empty')
	eq(fold(nil), '', 'nil folds to empty rather than erroring')
end)

--------------------------------------------------------------------------------
-- The where-honouring responder these batteries share: it evaluates the LIKE and
-- equality clauses the module builds, so a test can only pass on rows the query
-- would genuinely have returned.
--
-- LIKE compares FOLDED, because the wiki's collation is accent-insensitive —
-- verified live: `HOLDS LIKE "%ü%"` returns rows whose only 'u' is a plain one.
-- A byte-exact mock would be stricter than the database and would "prove" that
-- accented rides are unreachable when in fact MySQL returns them. Using the
-- module's own fold as the stand-in for MySQL's is safe here: what these
-- batteries assert is ordering and reachability, and fold itself is pinned by
-- its own unit battery above.
local function whereAwareRides(rows)
	return function(_, _, args)
		local where = args.where or ''
		if where:find('IN (', 1, true) then return {} end   -- the stint lookup
		local fold = ImageSubjects._fold
		local out = {}
		for _, row in ipairs(rows) do
			local hit = false
			-- [%w_]+, not %w+: Cargo's own columns lead with an underscore, and %w
			-- excludes it — so `_pageName LIKE …` captured "pageName", read a field
			-- no row has, and quietly evaluated to "no match" on every row. A mock
			-- that cannot see a clause cannot test it.
			for column, pattern in where:gmatch('([%w_]+) LIKE "%%(.-)%%"') do
				local value = row[column]
				if value and fold(value):find(fold(pattern), 1, true) then hit = true end
			end
			for column, literal in where:gmatch('([%w_]+) = "(.-)"') do
				if row[column] == literal then hit = true end
			end
			if hit then table.insert(out, row) end
		end
		return out
	end
end

battery('searchAttractions ranks what was typed above what merely matches', function()
	local ROWS = {
		-- The exact answer, but closed: status alone buried it under every
		-- operating ride whose name merely contains "Nemesis".
		{ _pageName = 'Nemesis (Alton Towers)', Name = 'Nemesis',
		  Park = '[[Alton Towers]]', Status = 'defunct', Coord = '', Owner = '', Location = '' },
		{ _pageName = 'Nemesis Inferno', Name = 'Nemesis Inferno',
		  Park = '[[Thorpe Park]]', Status = 'operating', Coord = '', Owner = '', Location = '' },
		{ _pageName = 'Nemesis Sub-Terra', Name = 'Nemesis Sub-Terra',
		  Park = '[[Alton Towers]]', Status = 'operating', Coord = '', Owner = '', Location = '' },
		{ _pageName = 'The Nemesis Experience', Name = 'The Nemesis Experience',
		  Park = '[[Alton Towers]]', Status = 'operating', Coord = '', Owner = '', Location = '' },
	}
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Rides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end,
		  rows = whereAwareRides(ROWS) },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		{ match = function(t) return t == 'Images' end, rows = {} },
	}))

	local res = ImageSubjects.searchAttractions('Nemesis', { type = 'ride' })
	eq(#res, 4, 'all four still match')
	eq(res[1].name, 'Nemesis', 'the exact name wins despite being defunct')
	-- Then the two that START with the query, by status/name; the one that merely
	-- contains it comes last however healthy it is.
	eq(res[4].name, 'The Nemesis Experience', 'a mid-name match sorts below every prefix match')
	ok(res[2].name:sub(1, 7) == 'Nemesis' and res[3].name:sub(1, 7) == 'Nemesis',
		'prefix matches occupy the middle')

	-- An exact PAGE title outranks an exact name: it is the more specific thing
	-- to have typed, and the only way to ask for one namesake over another.
	res = ImageSubjects.searchAttractions('Nemesis Inferno', { type = 'ride' })
	eq(res[1].page, 'Nemesis Inferno', 'the page asked for leads')

	-- Ranking folds too, so a contributor who cannot type the diacritics still
	-- gets the prefix match ranked as one.
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Rides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end,
		  rows = whereAwareRides({
			{ _pageName = 'Grand Översnurra', Name = 'Grand Översnurra',
			  Park = '[[Gröna Lund]]', Status = 'operating', Coord = '', Owner = '', Location = '' },
			{ _pageName = 'Översnurra', Name = 'Översnurra',
			  Park = '[[Gröna Lund]]', Status = 'defunct', Coord = '', Owner = '', Location = '' },
		  }) },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		{ match = function(t) return t == 'Images' end, rows = {} },
	}))
	res = ImageSubjects.searchAttractions('oversnurra', { type = 'ride' })
	eq(#res, 2, 'both reached without the diacritics')
	eq(res[1].name, 'Översnurra', 'the exact folded name leads, defunct or not')
end)

--------------------------------------------------------------------------------
battery('searchAttractions finds a ride by its current showman', function()
	-- The newer travelling convention: showman in Owner, Park empty. Nothing
	-- in Name or the title says "Barnes", so only the Owner clause reaches it.
	local ROWS = {
		{ _pageName = 'Ghost Train (opened 1972)', Name = 'Ghost Train',
		  Park = '', Status = 'operating', Coord = '', Owner = 'Barnes', Location = 'Travelling' },
	}
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Rides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end,
		  rows = whereAwareRides(ROWS) },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		{ match = function(t) return t == 'Images' end, rows = {} },
	}))
	local res = ImageSubjects.searchAttractions('Barnes', { type = 'ride' })
	eq(#res, 1, 'the current spell is searchable by showman, as a past one always was')
	eq(res[1].page, 'Ghost Train (opened 1972)', 'and it is the right ride')
	eq(res[1].operator, 'Barnes', 'carrying the showman for the photo to record')

	-- Water_Slides declares no Owner column, and Cargo fails the whole read on
	-- a field its table lacks — so the clause must not be sent there.
	cargo.reset()
	cargo.setResponder(responder({ { match = function() return true end, rows = {} } }))
	ImageSubjects.searchAttractions('Barnes', { types = { 'coaster', 'ride', 'water slide' } })
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'Water_Slides' then
			ok((c.args.where or ''):find('Owner', 1, true) == nil,
				'no Owner clause sent to Water_Slides (' .. tostring(c.args.where) .. ')')
		end
	end
end)

--------------------------------------------------------------------------------
battery('searchAttractions reaches an attraction through a redirect title', function()
	cargo.reset()
	cargo.setResponder(responder({
		-- The typed title is a redirect; _pageData names what it points at. The
		-- former name shares NO substring with the article's title, so the LIKE
		-- clauses cannot reach it and the resolved equality clause is the only
		-- thing that can — which is the whole point of the lookup.
		{ match = function(t, _, args)
			return t == '_pageData' and (args.where or ''):find('Slammer', 1, true) ~= nil
		  end, rows = { { PageName = 'Vertigo (Thorpe Park)' } } },
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end,
		  rows = whereAwareRides({
			{ _pageName = 'Vertigo (Thorpe Park)', Name = 'Vertigo',
			  Park = '[[Thorpe Park]]', Status = 'operating', Coord = '', Owner = '', Location = '' },
		  }) },
		{ match = function(t) return t == 'Rides' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		{ match = function(t) return t == 'Images' end, rows = {} },
	}))
	local res = ImageSubjects.searchAttractions('Slammer', { type = 'coaster' })
	eq(#res, 1, 'the redirect resolves to the article')
	eq(res[1].page, 'Vertigo (Thorpe Park)', 'and returns the canonical page')
end)

--------------------------------------------------------------------------------
battery('searchAttractions says when a read hit its cap', function()
	local function manyRows(n)
		local rows = {}
		for i = 1, n do
			rows[i] = { _pageName = string.format('Carousel (Park %03d)', i), Name = 'Carousel',
			  Park = '', Status = 'operating', Coord = '', Owner = '', Location = '' }
		end
		return rows
	end
	-- `available` rows exist; the responder honours args.limit the way the database
	-- does. Without that the mock hands back everything it has whatever was asked
	-- for, and the "ask for one more than you keep" probe cannot be observed at all.
	local function respondWith(available)
		cargo.reset()
		cargo.setResponder(responder({
			{ match = isTable('_pageData'), rows = {} },
			{ match = function(t, f) return t == 'Rides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end,
			  rows = function(_, _, args)
				if (args.where or ''):find('IN (', 1, true) then return {} end
				return manyRows(math.min(available, args.limit or available))
			  end },
			{ match = function(t) return t == 'Roller_Coasters' or t == 'Water_Slides' end, rows = {} },
			{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
			{ match = function(t) return t == 'Images' end, rows = {} },
		}))
	end

	-- Exactly at the cap is NOT truncation: the module asks for one row more than
	-- it keeps, so a full page and an overflowing one are told apart exactly
	-- rather than guessed at from a round number.
	respondWith(500)
	local res, truncated = ImageSubjects.searchAttractions('Carousel', { type = 'ride' })
	eq(#res, 500, 'a full page is returned whole')
	eq(truncated, false, 'and is not reported as truncated')

	respondWith(501)
	res, truncated = ImageSubjects.searchAttractions('Carousel', { type = 'ride' })
	eq(#res, 500, 'the extra probe row is not emitted')
	eq(truncated, true, 'but the overflow is reported')

	-- The cut has to be deterministic, or the sort at the end ranks an arbitrary
	-- sample of the matches rather than the matches.
	local ordered = false
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'Rides' and (c.args.where or ''):find('LIKE', 1, true) then
			ordered = (c.args.orderBy or '') ~= ''
		end
	end
	ok(ordered, 'the capped read is ordered')
end)

--------------------------------------------------------------------------------
battery('searchAttractions: an Images-only ride survives its own accent', function()
	-- The wiki's collation is accent-insensitive, so HOLDS LIKE "%muhle%" returns
	-- this row. The Lua re-filter used to re-test with a raw substring and throw
	-- it away — and an Images-only ride has no article to be found through
	-- instead, so the photo's own subject became unreachable.
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Rides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end, rows = {} },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		{ match = function(t, f) return t == 'Images' and f:find('Attraction,Park', 1, true) == 1 end, rows = {
			{ Attraction = 'Mühle#Wild Mouse', Park = '', Operator = 'Schmidt' },
		} },
		{ match = isTable('Amusement_Parks'), rows = {} },
	}))
	local res = ImageSubjects.searchAttractions('muhle', { type = 'ride' })
	eq(#res, 1, 'the accented custom ride is reachable without the diacritic')
	eq(res[1].page, 'Mühle', 'and keeps its real title')
	-- The sibling element in the same #-list still has to be filtered out: the
	-- fold makes matching agree with the SQL, it does not make it permissive.
	ok(res[1].page ~= 'Wild Mouse', 'the non-matching element is still dropped')
end)

--------------------------------------------------------------------------------
battery('searchAttractions separates a linked park from a plain-text placeholder', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end, rows = {} },
		{ match = function(t, f) return t == 'Rides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end,
		  rows = function(_, _, args)
			if (args.where or ''):find('IN (', 1, true) then return {} end
			return {
				-- A real park: linked, so it names a page we can adopt.
				{ _pageName = 'Nemesis', Name = 'Nemesis',
				  Park = '[[Alton Towers]]', Status = 'operating', Coord = '' },
				-- A park-shaped placeholder: reads like a park, links nowhere.
				{ _pageName = 'London Eye', Name = 'London Eye',
				  Park = 'Stand alone', Status = 'operating', Coord = '' },
				-- The other placeholder the wiki uses for travelling rides.
				{ _pageName = 'Big Wheel (Barnes)', Name = 'Big Wheel',
				  Park = 'Showman', Status = 'operating', Coord = '' },
			}
		  end },
		{ match = function(t, f) return t == 'Water_Slides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
	}))

	local res = ImageSubjects.searchAttractions('e', { type = 'ride' })
	local by = {}
	for _, r in ipairs(res) do by[r.page] = r end

	-- Linked: display text AND an adoptable page target.
	eq(by['Nemesis'].park, 'Alton Towers', 'linked park displays')
	eq(by['Nemesis'].parkPage, 'Alton Towers', 'linked park is adoptable')

	-- Unlinked: still displayed, but no page — the gadget must not adopt these,
	-- or it invents a park and then searches its non-existent roster.
	eq(by['London Eye'].park, 'Stand alone', 'placeholder still displays')
	eq(by['London Eye'].parkPage, nil, 'placeholder is NOT adoptable')
	eq(by['Big Wheel (Barnes)'].park, 'Showman', 'showman placeholder displays')
	eq(by['Big Wheel (Barnes)'].parkPage, nil, 'showman is NOT adoptable')
end)

--------------------------------------------------------------------------------
battery('searchAttractions former-name keeps the stint identity, not the current row', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end,
		  rows = function(_, _, args)
			if (args.where or ''):find('IN (', 1, true) then
				-- current-row lookup for the resolved past page (used, not emitted)
				return { { _pageName = 'Katapul', Name = 'Katapul', Park = '[[Hopi Hari]]',
				           Status = 'operating', Coord = '' } }
			end
			return {}  -- no direct name hit
		  end },
		{ match = function(t) return t == 'Rides' end, rows = {} },
		{ match = function(t) return t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end,
		  rows = { { _pageName = 'Katapul', Name = 'New Beast', Owner = '',
		             Park = 'Showman', Ordering = '1' } } },
	}))

	local res = ImageSubjects.searchAttractions('New Beast')  -- Katapul's former name
	eq(#res, 1, 'former-name search surfaces the stint')
	eq(res[1].page, 'Katapul', 'tags the current attraction page')
	eq(res[1].name, 'New Beast', 'shown under the FORMER name, not the current one')
	eq(res[1].currentName, 'Katapul', 'current name carried for the "now …" note')
	eq(res[1].parkPage, nil, 'unlinked Park (showman) is NOT an adoptable park')
	eq(res[1].park, nil, 'showman is not shown as a park')
	eq(res[1].operator, 'Showman', 'showman surfaced as the operator')
	ok(res[1].formerName, 'flagged as a former identity')
end)

--------------------------------------------------------------------------------
-- The real Black Hole -> Drachen Höhle case: four stints under one former name,
-- two at loan parks (linked) and two travelling (showman in the plain Park text).
battery('searchAttractions per-stint: loan parks adopt, showmen surface as operator', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },  -- no park redirects
		{ match = function(t, f) return t == 'Roller_Coasters' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end,
		  rows = function(_, _, args)
			if (args.where or ''):find('IN (', 1, true) then
				return { { _pageName = 'Drachen Höhle', Name = 'Drachen Höhle',
				           Park = '[[Freizeit-Land Geiselwind]]', Status = 'operating', Coord = '' } }
			end
			return {}  -- "Black Hole" is not a current coaster name here
		  end },
		{ match = function(t) return t == 'Rides' end, rows = {} },
		{ match = function(t) return t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end,
		  rows = {
			{ _pageName = 'Drachen Höhle', Name = 'Black Hole', Owner = '',
			  Park = '[[Freizeit-Land Geiselwind]] (loan)', Ordering = '1' },
			{ _pageName = 'Drachen Höhle', Name = 'Black Hole', Owner = '',
			  Park = 'Schierenbeck (Germany)', Ordering = '2' },
			{ _pageName = 'Drachen Höhle', Name = 'Black Hole', Owner = '',
			  Park = '[[Neue Traumland|Traumland]] (loan)', Ordering = '3' },
			{ _pageName = 'Drachen Höhle', Name = 'Black Hole', Owner = '',
			  Park = 'Ludewigt (Germany)', Ordering = '4' },
		  } },
	}))

	local res = ImageSubjects.searchAttractions('Black Hole', { type = 'coaster' })
	eq(#res, 4, 'each stint stands as its own option')
	for _, r in ipairs(res) do
		eq(r.page, 'Drachen Höhle', 'all tag the current page')
		eq(r.name, 'Black Hole', 'shown under the former name')
		eq(r.currentName, 'Drachen Höhle', 'current name carried for the note')
		ok(r.formerName, 'flagged former')
	end

	local by = {}
	for _, r in ipairs(res) do by[r.key] = r end

	-- Linked (loan) parks: adoptable page target, no operator.
	local gw = by['Drachen Höhle|Freizeit-Land Geiselwind|']
	ok(gw ~= nil, 'Geiselwind loan stint present')
	eq(gw.parkPage, 'Freizeit-Land Geiselwind', 'linked loan park is adoptable')
	eq(gw.park, 'Freizeit-Land Geiselwind (loan)', 'park display keeps the (loan) qualifier')
	eq(gw.operator, nil, 'a real-park stint carries no showman')

	local tl = by['Drachen Höhle|Neue Traumland|']
	ok(tl ~= nil, 'Traumland loan stint present')
	eq(tl.parkPage, 'Neue Traumland', 'piped-link TARGET adopted, not the "Traumland" display')

	-- Showmen: never adoptable, surfaced verbatim as the operator.
	local sb = by['Drachen Höhle||Schierenbeck (Germany)']
	ok(sb ~= nil, 'Schierenbeck travelling stint present')
	eq(sb.parkPage, nil, 'showman is not an adoptable park')
	eq(sb.park, nil, 'showman is not shown as a park')
	eq(sb.operator, 'Schierenbeck (Germany)', 'showman surfaced as operator')
	ok(by['Drachen Höhle||Ludewigt (Germany)'] ~= nil, 'the second showman stands distinct')
end)

--------------------------------------------------------------------------------
-- Regression guard for the redirect double-listing: two stints whose parks are
-- redirect-equal must collapse. Resolve the park BEFORE keying, or the same
-- installation lists twice under a linked-vs-redirect park value.
battery('searchAttractions per-stint: redirect-equal parks collapse', function()
	cargo.reset()
	cargo.setResponder(responder({
		-- "Traumland" redirects to "Neue Traumland".
		{ match = function(t, f) return t == '_pageData' and (f or ''):find('_pageNameOrRedirect', 1, true) ~= nil end,
		  rows = function(_, _, args)
			local w = args.where or ''
			if w:find('Traumland', 1, true) and not w:find('Neue Traumland', 1, true) then
				return { { PageName = 'Neue Traumland' } }
			end
			return {}
		  end },
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end,
		  rows = function(_, _, args)
			if (args.where or ''):find('IN (', 1, true) then
				return { { _pageName = 'X', Name = 'X', Park = '[[Neue Traumland]]',
				           Status = 'operating', Coord = '' } }
			end
			return {}
		  end },
		{ match = function(t) return t == 'Rides' end, rows = {} },
		{ match = function(t) return t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end,
		  rows = {
			{ _pageName = 'X', Name = 'Old X', Owner = '', Park = '[[Traumland]]', Ordering = '1' },
			{ _pageName = 'X', Name = 'Old X', Owner = '', Park = '[[Neue Traumland]]', Ordering = '2' },
		  } },
	}))

	local res = ImageSubjects.searchAttractions('Old X', { type = 'coaster' })
	eq(#res, 1, 'the two redirect-equal park stints collapse to one')
	eq(res[1].parkPage, 'Neue Traumland', 'kept the resolved link target')
end)

--------------------------------------------------------------------------------
-- The real Speed Buzz case: three same-named travelling rides, one of which
-- ALSO toured with an earlier showman under that same name. The current-name
-- match used to suppress every stint of the pages it found, so the John
-- Wheatley spell was unreachable — searching "Speed Buzz" offered only the
-- three present installations, and its own name gave no other way in.
local SPEED_BUZZ = {
	{ _pageName = 'Speed Buzz (Elliot Crow)', Name = 'Speed Buzz',
	  Park = 'Elliot Crow', Status = 'operating', Coord = '' },
	{ _pageName = 'Speed Buzz (Joe White)', Name = 'Speed Buzz',
	  Park = 'Joe White (UK)', Status = 'operating', Coord = '' },
	{ _pageName = 'Speed Buzz (Jonathan Wheatley)', Name = 'Speed Buzz',
	  Park = 'Jonathan Wheatley', Status = 'operating', Coord = '' },
}
local function speedBuzzResponder(stints)
	return responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t) return t == 'Roller_Coasters' end, rows = {} },
		{ match = function(t, f) return t == 'Rides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end,
		  rows = function(_, _, args)
			-- Every matching page is a direct hit here, so the stint branch must
			-- need no current-row lookup at all: an IN() read means it fell back to
			-- one for a page it already had.
			if (args.where or ''):find('IN (', 1, true) then
				failed = failed + 1
				print('  FAIL: re-read a current row the direct branch already returned')
				return {}
			end
			return SPEED_BUZZ
		  end },
		{ match = function(t) return t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = stints },
	})
end

battery('searchAttractions: a current-name hit still offers its past stints', function()
	cargo.reset()
	cargo.setResponder(speedBuzzResponder({
		-- Same ride, same name, earlier showman — the row the picker was missing.
		{ _pageName = 'Speed Buzz (Jonathan Wheatley)', Name = 'Speed Buzz',
		  Owner = '', Park = 'John Wheatley', Ordering = '1' },
	}))

	local res = ImageSubjects.searchAttractions('Speed Buzz', { type = 'ride' })
	eq(#res, 4, 'three present installations plus the past stint')

	local by = {}
	for _, r in ipairs(res) do by[r.key] = r end

	local past = by['Speed Buzz (Jonathan Wheatley)||John Wheatley']
	ok(past ~= nil, 'the John Wheatley stint is offered')
	eq(past.page, 'Speed Buzz (Jonathan Wheatley)', 'tags the current attraction page')
	eq(past.name, 'Speed Buzz', 'the name it toured under — unchanged since')
	eq(past.currentName, nil, 'no "now …" note when the name never changed')
	eq(past.operator, 'John Wheatley', 'the earlier showman is the distinguishing fact')
	eq(past.parkPage, nil, 'a showman is never an adoptable park')
	ok(past.formerName, 'flagged as a past installation')

	-- The present installation of that same page still stands, unchanged.
	local now = by['Speed Buzz (Jonathan Wheatley)||Jonathan Wheatley']
	ok(now ~= nil, 'the present installation still listed')
	eq(now.formerName, nil, 'the current row is not flagged former')
	eq(now.park, 'Jonathan Wheatley', 'current row keeps showing its Park text')
	eq(now.operator, 'Jonathan Wheatley',
		'the present installation records its showman too (unlinked Park convention)')

	-- Present before former within one name, so the ride as it stands today reads
	-- first among the four.
	local formerAt
	for i, r in ipairs(res) do if r.formerName then formerAt = i end end
	eq(formerAt, 4, 'the past stint sorts below the present ones')
end)

--------------------------------------------------------------------------------
battery('searchAttractions: a past row restating the present location collapses', function()
	cargo.reset()
	cargo.setResponder(speedBuzzResponder({
		-- A past-locations row for where the ride stands TODAY (some pages record
		-- the current spell as its own row). It must not double the current row.
		{ _pageName = 'Speed Buzz (Jonathan Wheatley)', Name = 'Speed Buzz',
		  Owner = '', Park = 'Jonathan Wheatley', Ordering = '1' },
		{ _pageName = 'Speed Buzz (Jonathan Wheatley)', Name = 'Speed Buzz',
		  Owner = '', Park = 'John Wheatley', Ordering = '2' },
	}))

	local res = ImageSubjects.searchAttractions('Speed Buzz', { type = 'ride' })
	eq(#res, 4, 'the restated present spell collapses; the earlier one stands')
	local formers = 0
	for _, r in ipairs(res) do if r.formerName then formers = formers + 1 end end
	eq(formers, 1, 'only the genuinely past installation is added')
end)

--------------------------------------------------------------------------------
-- The wiki is between two ways of recording a travelling/standalone attraction:
-- the older puts the showman in Park as unlinked text, the newer names it in
-- Owner and leaves Park empty. Both have to work, and a page in one
-- convention must dedupe against a stint in the other. (There is no third,
-- Owner-based convention: attractions merged owner into operator in July 2026
-- and the column is gone — see the Owner note by TABLE_FIELDS.)
battery('searchAttractions serves both travelling conventions', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t, f) return t == 'Rides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end,
		  rows = function(_, _, args)
			if (args.where or ''):find('IN (', 1, true) then return {} end
			return {
				-- Newer convention: no park at all, showman in Owner.
				{ _pageName = 'Speed Buzz (Jonathan Wheatley)', Name = 'Speed Buzz', Park = '',
				  Owner = 'Jonathan Wheatley', Location = 'Travelling',
				  Status = 'operating', Coord = '' },
				-- Older convention: the showman sits in Park as unlinked text.
				{ _pageName = 'Speed Buzz (Joe White)', Name = 'Speed Buzz',
				  Park = 'Joe White (UK)', Owner = '', Location = 'Travelling',
				  Status = 'operating', Coord = '' },
				-- Standalone, newer convention: no park, no showman, just a place.
				{ _pageName = '5GX Bali', Name = '5GX Bali', Park = '', Owner = '',
				  Location = 'Kuta, Bali', Status = 'operating', Coord = '' },
			}
		  end },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end,
		  rows = {
			-- Restates the CURRENT spell in the newer convention (Owner, no
			-- Park) — must collapse into the current row, not double it.
			{ _pageName = 'Speed Buzz (Jonathan Wheatley)', Name = 'Speed Buzz',
			  Owner = 'Jonathan Wheatley', Park = '', Location = 'Travelling', Ordering = '1' },
			-- A genuinely earlier showman, also newer convention.
			{ _pageName = 'Speed Buzz (Jonathan Wheatley)', Name = 'Speed Buzz',
			  Owner = 'John Wheatley', Park = '', Location = 'Travelling', Ordering = '2' },
		  } },
	}))

	local res = ImageSubjects.searchAttractions('Speed Buzz', { type = 'ride' })
	local by = {}
	for _, r in ipairs(res) do by[r.key] = r end

	eq(by['Speed Buzz (Jonathan Wheatley)||Jonathan Wheatley'].operator, 'Jonathan Wheatley',
		'Owner column surfaces the showman with no Park at all')
	eq(by['Speed Buzz (Joe White)||Joe White (UK)'].operator, 'Joe White (UK)',
		'an unlinked Park serves as the same fact')
	ok(by['Speed Buzz (Jonathan Wheatley)||John Wheatley'] ~= nil,
		'the earlier showman still stands as its own installation')
	-- Two Speed Buzz rows for that page, not three: the restating stint collapsed.
	local wheatley = 0
	for _, r in ipairs(res) do
		if r.page == 'Speed Buzz (Jonathan Wheatley)' then wheatley = wheatley + 1 end
	end
	eq(wheatley, 2, 'a stint restating the present spell collapses across conventions')

	-- Standalone: nothing to show but the place, so it is carried for the note.
	local bali = by['5GX Bali||']
	ok(bali ~= nil, 'a park-less, showman-less attraction still lists')
	eq(bali.operator, nil, 'no showman invented for a standalone')
	eq(bali.location, 'Kuta, Bali', 'its Location is carried as context')
end)

--------------------------------------------------------------------------------
-- Cargo errors on a query naming a field the table lacks — and it fails the
-- WHOLE read, so one stale column name empties the picker rather than degrading
-- it. Water_Slides has no Owner column; no attraction table has Operator any
-- more (renamed Owner, Sept 2026). The select list is therefore built per
-- table, and Operator must never appear in one again.
battery('searchAttractions asks each table only for fields it has', function()
	eq(ImageSubjects._fieldsFor('Rides'),
		'_pageName,Name,Park,Status,Coord,Owner,Location', 'rides: all optional fields')
	eq(ImageSubjects._fieldsFor('Roller_Coasters'),
		'_pageName,Name,Park,Status,Coord,Owner,Location', 'coasters: all optional fields')
	eq(ImageSubjects._fieldsFor('Water_Slides'),
		'_pageName,Name,Park,Status,Coord,Location', 'water slides: no Owner')

	cargo.reset()
	cargo.setResponder(responder({ { match = function() return true end, rows = {} } }))
	ImageSubjects.searchAttractions('Rapids')
	for _, c in ipairs(cargo.calls) do
		-- Images.Operator is the photo's own column and keeps its name.
		ok(c.tables == 'Images' or c.fields:find('Operator', 1, true) == nil,
			'no Operator asked of ' .. tostring(c.tables) .. ' (' .. c.fields .. ')')
		if c.tables == 'Water_Slides' then
			ok(c.fields:find('Owner', 1, true) == nil,
				'no Owner asked of Water_Slides (' .. c.fields .. ')')
		end
	end
end)

--------------------------------------------------------------------------------
-- The real shape of Show Time (Frans van de Wiel) on 2026-07-28: a travelling
-- ride under the older convention (showman in unlinked Park), whose four past
-- spells all kept the name "Show Time" and so record Name = ''.
local SHOW_TIME = 'Show Time (Frans van de Wiel)'
local function showTimeResponder(extraStints)
	local stints = {
		-- Ordering 1 is the MOST RECENT past location, counting backwards.
		{ _pageName = SHOW_TIME, Name = '', Owner = '', Park = 'Joseph Manning Jnr. (UK)',
		  Location = 'Travelling', Ordering = 1 },
		{ _pageName = SHOW_TIME, Name = '', Owner = '', Park = 'Hans van Tol (Netherlands)',
		  Location = 'Travelling', Ordering = 2 },
		{ _pageName = SHOW_TIME, Name = '', Owner = '', Park = 'Piontek (Germany)',
		  Location = 'Travelling', Ordering = 3 },
		{ _pageName = SHOW_TIME, Name = '', Owner = '', Park = 'Tommy Boesveld (Netherlands)',
		  Location = 'Travelling', Ordering = 4 },
	}
	for _, s in ipairs(extraStints or {}) do stints[#stints + 1] = s end
	return responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Water_Slides' end, rows = {} },
		{ match = isTable('Rides'), rows = {
			{ _pageName = SHOW_TIME, Name = 'Show Time', Park = 'Frans van de Wiel (Netherlands)',
			  Owner = '', Location = 'Travelling', Status = 'operating', Coord = '' },
		} },
		{ match = isTable('Roller_Coaster_Past_Locations'), rows = function(_, _, args)
			local where = args.where or ''
			-- The hasPast probe: one row per page that has any stint at all.
			if args.groupBy then return { { _pageName = SHOW_TIME } } end
			-- searchAttractions' name read. Faithfulness matters here: no stint
			-- records "Show Time" in its own Name/Park/Owner, so the LIKE
			-- matches NOTHING — which is the whole reason getInstallations exists.
			if where:find('LIKE', 1, true) then return {} end
			return stints
		end },
	})
end

-- A stint records its own Name only when the ride bore a DIFFERENT name then,
-- so a same-name stint matches no name search — the spell Show Time spent with
-- Joseph Manning Jnr. is unreachable from the ride's own name. getInstallations
-- is the only way to it.
battery('getInstallations reaches the stints no name search can', function()
	cargo.reset()
	cargo.setResponder(showTimeResponder())

	-- First, the boundary this exists to cover: the search cannot see them.
	local hits = ImageSubjects.searchAttractions('Show Time', { type = 'ride' })
	ok(#hits > 0, 'the attraction itself is found by name')
	for _, r in ipairs(hits) do
		ok((r.operator or '') ~= 'Joseph Manning Jnr. (UK)',
			'a same-name stint stays invisible to searchAttractions')
	end

	cargo.reset()
	cargo.setResponder(showTimeResponder())
	local res = ImageSubjects.getInstallations(SHOW_TIME)
	eq(#res, 4, 'every past spell of the attraction')
	eq(res[1].operator, 'Joseph Manning Jnr. (UK)', 'newest past spell first (Ordering 1)')
	eq(res[4].operator, 'Tommy Boesveld (Netherlands)', 'earliest last')
	eq(res[1].name, 'Show Time', 'a nameless stint borrows the current name')
	eq(res[1].currentName, nil, 'no "now …" note when the name never changed')
	eq(res[1].formerName, true, 'flagged as a past spell, so the picker greys it')
	eq(res[1].parkPage, nil, 'an unlinked showman is never adopted as a park')
	eq(res[1].type, 'ride', 'the kind comes from the table the attraction lives in')
	eq(res[1].source, 'Rides', 'and so does the source')
	eq(res[1].status, 'operating', 'status is the attraction\'s, for ordering')
	ok(res[1].key ~= res[2].key, 'each spell has its own identity to select on')

	-- Ordering is asked of Cargo, not assumed: Ordering is an Integer column, so
	-- ORDER BY sorts 2 before 10 rather than lexically.
	local ordered = false
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'Roller_Coaster_Past_Locations' then
			ordered = (c.args.orderBy or '') == 'Ordering'
		end
	end
	ok(ordered, 'the stint read orders by Ordering')
end)

--------------------------------------------------------------------------------
-- A stint that restates where the ride stands TODAY is the present spell written
-- down twice, not a past one; offering it would file a photo to a spell that
-- never ended.
battery('getInstallations drops a stint restating the present spell', function()
	cargo.reset()
	cargo.setResponder(showTimeResponder({
		{ _pageName = SHOW_TIME, Name = '', Owner = '',
		  Park = 'Frans van de Wiel (Netherlands)', Location = 'Travelling', Ordering = 0 },
	}))
	local res = ImageSubjects.getInstallations(SHOW_TIME)
	eq(#res, 4, 'the restating stint collapsed into the current row')
	for _, r in ipairs(res) do
		ok((r.operator or '') ~= 'Frans van de Wiel (Netherlands)',
			'the present showman is never offered as a past owner')
	end
end)

--------------------------------------------------------------------------------
battery('getInstallations unwraps a wikilinked showman', function()
	-- 70-odd live stints store the operator wikilinked. This value is written
	-- straight into the file page's |operator=, and {{Image documentation}}
	-- renders that as [[{{{operator}}}]] — so the raw form arrives on the page as
	-- [[[[S.J. Entertainment]]]]. It is also the key the gallery groups a
	-- travelling spell on, and Images stores it plain, so the two only compare
	-- equal once the markup is off.
	cargo.reset()
	cargo.setResponder(showTimeResponder({
		{ _pageName = SHOW_TIME, Name = '', Owner = '[[S.J. Entertainment]]',
		  Park = '', Location = 'Travelling', Ordering = 1 },
	}))
	local res = ImageSubjects.getInstallations(SHOW_TIME)
	local found
	for _, r in ipairs(res) do
		if (r.operator or ''):find('S.J. Entertainment', 1, true) then found = r end
	end
	ok(found ~= nil, 'the linked stint is offered')
	eq(found.operator, 'S.J. Entertainment', 'unwrapped, not passed through as markup')
	eq(found.parkPage, nil, 'and still not adopted as a park')
end)

--------------------------------------------------------------------------------
battery('getInstallations on a page with no attraction row', function()
	cargo.reset()
	cargo.setResponder(responder({ { match = function() return true end, rows = {} } }))
	eq(#ImageSubjects.getInstallations('Nothing Here'), 0, 'no current row, no spells')
	eq(#ImageSubjects.getInstallations('   '), 0, 'a blank page title asks Cargo nothing')
end)

--------------------------------------------------------------------------------
-- '_pageName = "X"' runs in a case- and accent-insensitive collation, so it also
-- answers for a twin title — the same flaw that put one ride's photo in the
-- other's gallery, on the wizard's location picker instead.
battery('getInstallations ignores a twin page\'s row and stints', function()
	cargo.reset()
	local TWIN = 'Show time (Frans van de Wiel)'
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Water_Slides' end, rows = {} },
		{ match = isTable('Rides'), rows = {
			-- The twin sorts first, which under a bare rows[1] would have made the
			-- picker describe the wrong ride entirely.
			{ _pageName = TWIN, Name = 'Show time', Park = 'Someone Else (UK)',
			  Owner = '', Location = 'Travelling', Status = 'closed', Coord = '' },
			{ _pageName = SHOW_TIME, Name = 'Show Time', Park = 'Frans van de Wiel (Netherlands)',
			  Owner = '', Location = 'Travelling', Status = 'operating', Coord = '' },
		} },
		{ match = isTable('Roller_Coaster_Past_Locations'), rows = {
			{ _pageName = TWIN, Name = '', Owner = '', Park = 'Not Ours (UK)',
			  Location = 'Travelling', Ordering = 1 },
			{ _pageName = SHOW_TIME, Name = '', Owner = '', Park = 'Joseph Manning Jnr. (UK)',
			  Location = 'Travelling', Ordering = 2 },
		} },
	}))

	local res = ImageSubjects.getInstallations(SHOW_TIME)
	eq(#res, 1, 'only this page\'s own stint is offered')
	eq(res[1].operator, 'Joseph Manning Jnr. (UK)', 'and it is the right one')
	eq(res[1].name, 'Show Time', 'the name comes from this page\'s row, not the twin\'s')
	eq(res[1].status, 'operating', 'as does the status the picker orders on')
end)

--------------------------------------------------------------------------------
-- The picker only offers the "earlier owners" disclosure where opening it would
-- show something, so the search marks which hits have past locations. Grouped,
-- because the row cap counts stints and a broad name has hundreds.
battery('searchAttractions flags which hits have past spells', function()
	cargo.reset()
	cargo.setResponder(showTimeResponder())
	local res = ImageSubjects.searchAttractions('Show Time', { type = 'ride' })

	local present
	for _, r in ipairs(res) do
		if not r.formerName then present = r end
	end
	ok(present ~= nil, 'the current row is there')
	eq(present.hasPast, true, 'and is flagged as having past spells')

	local grouped = false
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'Roller_Coaster_Past_Locations' and c.args.groupBy then
			grouped = c.args.groupBy == '_pageName'
		end
	end
	ok(grouped, 'the flag comes from a grouped read, not a capped row scan')

	-- An attraction with no past locations gets no flag, so no dead expander.
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = isTable('Rides'), rows = {
			{ _pageName = 'Never Moved', Name = 'Never Moved', Park = '[[Somewhere]]',
			  Owner = '', Location = '', Status = 'operating', Coord = '' },
		} },
		{ match = function() return true end, rows = {} },
	}))
	local res2 = ImageSubjects.searchAttractions('Never Moved', { type = 'ride' })
	eq(res2[1].hasPast, nil, 'a ride that never moved is not flagged')
end)

--------------------------------------------------------------------------------
-- A documented photo now records an operator too, so an Images-only attraction
-- is an installation like any other: identity is the literal triple.
battery('searchAttractions Images-only rides keep per-installation identity', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Rides' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		-- Only "Pleasure Beach Blackpool" is a park with a page.
		{ match = isTable('Amusement_Parks'),
		  rows = function(_, _, args)
			if (args.where or ''):find('Pleasure Beach Blackpool', 1, true) then
				return { { _pageName = 'Pleasure Beach Blackpool' } }
			end
			return {}
		  end },
		{ match = function(t, f) return t == 'Images' and f:find('Attraction,Park', 1, true) == 1 end,
		  rows = {
			-- Same custom ride, two showmen: two installations.
			{ Attraction = 'Sky Dancer', Park = '', Operator = 'Harris Bros. (UK)' },
			{ Attraction = 'Sky Dancer', Park = '', Operator = 'Rodney Johnstone' },
			-- An exact repeat of the first: collapses.
			{ Attraction = 'Sky Dancer', Park = '', Operator = 'Harris Bros. (UK)' },
			-- Same ride at a real park, and at one with no page.
			{ Attraction = 'Sky Dancer', Park = 'Pleasure Beach Blackpool', Operator = '' },
			{ Attraction = 'Sky Dancer', Park = 'Someone’s Field', Operator = '' },
		  } },
	}))

	local res = ImageSubjects.searchAttractions('Sky Dancer')
	local by = {}
	for _, r in ipairs(res) do by[r.key] = r end
	eq(#res, 4, 'two showmen + two parks; the exact repeat collapsed')

	eq(by['Sky Dancer||Harris Bros. (UK)'].operator, 'Harris Bros. (UK)',
		'a photo-recorded showman is carried')
	ok(by['Sky Dancer||Rodney Johnstone'] ~= nil, 'the second showman stands apart')

	local real = by['Sky Dancer|Pleasure Beach Blackpool|']
	eq(real.parkPage, 'Pleasure Beach Blackpool', 'a park WITH a page is adoptable')
	local nopage = by['Sky Dancer|Someone’s Field|']
	eq(nopage.park, 'Someone’s Field', 'a park with no page still displays')
	eq(nopage.parkPage, nil, 'but is never adopted — its roster cannot exist')
end)

--------------------------------------------------------------------------------
battery('findNearbyParks union + distance order + via', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		-- Path A: two parks with own coords near the point
		{ match = function(t) return t == 'Amusement_Parks' end,
		  rows = {
			{ _pageName = 'Alton Towers', Lat = '52.99106', Lon = '-1.892265' },
			{ _pageName = 'Alton Towers Waterpark', Lat = '52.984988', Lon = '-1.875981' },
		  } },
		-- Path B: a coordinated coaster -> resolves to Alton Towers (already in A)
		{ match = function(t, f) return t == 'Roller_Coasters' and f:find('Coord__lat', 1, true) ~= nil end,
		  rows = {
			{ _pageName = 'Nemesis Reborn', Name = 'Nemesis Reborn', Park = '[[Alton Towers]]',
			  Lat = '52.9905', Lon = '-1.8930' },
		  } },
		{ match = function(t, f) return t == 'Rides' and f:find('Coord__lat', 1, true) ~= nil end, rows = {} },
		{ match = function(t, f) return t == 'Water_Slides' and f:find('Coord__lat', 1, true) ~= nil end, rows = {} },
	}))

	local parks = ImageSubjects.findNearbyParks(52.991, -1.892)
	eq(#parks, 2, 'two distinct parks after union/dedupe')
	eq(parks[1].page, 'Alton Towers', 'nearest park first')
	eq(parks[2].page, 'Alton Towers Waterpark', 'farther park second')
	eq(#parks[1].via, 1, 'Alton Towers carries its via-attraction evidence')
	eq(parks[1].via[1].page, 'Nemesis Reborn', 'via attraction identified')
	eq(#parks[2].via, 0, 'waterpark came from Path A only, no via')
	ok(parks[1].dist < parks[2].dist, 'distance ordering holds')
end)

--------------------------------------------------------------------------------
battery('CargoUtils.cleanName', function()
	local cn = CargoUtils.cleanName
	eq(cn('[[Nemesis|Nemesis Reborn]]'), 'Nemesis Reborn', 'piped link -> display')
	eq(cn('[[Alton Towers]]'), 'Alton Towers', 'bare link -> target')
	eq(cn("''unknown''"), 'unknown', 'italics stripped, value kept')
	eq(cn("'''The Smiler'''"), 'The Smiler', 'bold stripped')
	eq(cn('  spaced  '), 'spaced', 'trimmed')
	eq(cn(''), nil, 'empty -> nil')
	eq(cn(nil), nil, 'nil -> nil')
	eq(cn("''''''"), nil, 'markup-only -> nil')
	eq(cn('Plain Name'), 'Plain Name', 'plain passes through')
end)

--------------------------------------------------------------------------------
battery('frame API: dispatch + wrap + clean + errors', function()
	local function apiOut(args)
		return ImageSubjects.api({ args = args })
	end
	local WRAP = '<div class="imagesubjects-data" style="display:none">'
	local function wrapped(out)
		return out:sub(1, #WRAP) == WRAP and out:sub(-6) == '</div>'
	end
	local function body(out)
		return out:sub(#WRAP + 1, -7)
	end
	local function has(out, frag) return body(out):find(frag, 1, true) ~= nil end

	-- findNearbyParks: string lat/lon coerced; via-name markup cleaned.
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = isTable('Amusement_Parks'), rows = {
			{ _pageName = 'Alton Towers', Lat = '52.9850', Lon = '-1.8880' },
		} },
		{ match = function(t, f) return t == 'Roller_Coasters' and fieldsHave('Coord__lat')(t, f) end,
		  rows = {
			{ _pageName = 'Nemesis Reborn', Name = "''Nemesis Reborn''",
			  Park = '[[Alton Towers]]', Lat = '52.9905', Lon = '-1.8930' },
		  } },
		{ match = isTable('Rides'), rows = {} },
		{ match = isTable('Water_Slides'), rows = {} },
	}))
	local out = apiOut({ fn = 'findNearbyParks', lat = '52.991', lon = '-1.892' })
	ok(wrapped(out), 'findNearbyParks wrapped in data div')
	ok(has(out, '"parks":['), 'payload keyed on parks')
	ok(has(out, '"page":"Alton Towers"'), 'park page present')
	ok(has(out, '"name":"Nemesis Reborn"'), 'via name markup-cleaned')
	ok(not has(out, "''"), 'no italic markup survives into JSON')

	-- getRidesForPark: current ride name cleaned; boolean present emitted.
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and fieldsHave('Status')(t, f) end,
		  rows = {
			{ _pageName = 'The Smiler', Name = "''The Smiler''", Status = 'operating', Coord = '' },
		  } },
		{ match = isTable('Rides'), rows = {} },
		{ match = isTable('Water_Slides'), rows = {} },
		{ match = isTable('Roller_Coaster_Past_Locations'), rows = {} },
	}))
	out = apiOut({ fn = 'getRidesForPark', park = 'Alton Towers' })
	ok(wrapped(out), 'getRidesForPark wrapped')
	ok(has(out, '"rides":['), 'payload keyed on rides')
	ok(has(out, '"name":"The Smiler"'), 'ride name markup-cleaned')
	ok(has(out, '"present":true'), 'present boolean emitted')
	ok(not has(out, "''"), 'no italic markup survives')

	-- searchAttractions: name + park cleaned.
	cargo.setResponder(responder({
		{ match = function(t, f) return t == 'Roller_Coasters' and fieldsHave('Name')(t, f) end,
		  rows = {
			{ _pageName = 'Nemesis', Name = "''Nemesis''", Park = '[[Alton Towers]]',
			  Status = 'operating', Coord = '' },
		  } },
		{ match = isTable('Rides'), rows = {} },
		{ match = isTable('Water_Slides'), rows = {} },
		{ match = isTable('Roller_Coaster_Past_Locations'), rows = {} },
	}))
	out = apiOut({ fn = 'searchAttractions', q = 'Nem' })
	ok(has(out, '"results":['), 'payload keyed on results')
	ok(has(out, '"name":"Nemesis"'), 'search name cleaned')
	ok(has(out, '"park":"Alton Towers"'), 'search park cleaned to plain title')
	ok(not has(out, '[['), 'no link markup survives')

	-- titleStem: no Cargo; pure passthrough.
	out = apiOut({ fn = 'titleStem', name = 'Nemesis', park = 'Alton Towers', year = '2019' })
	ok(has(out, '"stem":"Nemesis (Alton Towers) 2019"'), 'titleStem assembled')

	-- storedImages: the wizard's post-publish check, since action=cargoquery is
	-- refused to anyone without runcargoqueries.
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('Images'), rows = { { Page = "File:Ride's Type 01.jpg" } } },
	}))
	out = apiOut({ fn = 'storedImages', titles = " File:Ride's Type 01.jpg #File:Lost 02.jpg# " })
	ok(has(out, '"stored":["File:Ride\'s Type 01.jpg"]'), 'stored: only the titles Images has a row for')
	local call = cargo.calls[1]
	eq(#cargo.calls, 1, 'storedImages: one query for the whole list')
	eq(call.fields, '_pageName=Page', 'storedImages: reads _pageName only')
	eq(call.args.limit, 2, 'storedImages: limit is the number of titles asked about')
	ok(call.args.where:find("'File:Ride\\'s ", 1, true) ~= nil, "storedImages: an apostrophe in a title is escaped")
	ok(not call.args.where:find('Type 01', 1, true), 'storedImages: a list field name in a title is defused')
	ok(call.args.where:find("'File:Lost 02.jpg'", 1, true) ~= nil, "storedImages: '#' splits, and each title is trimmed")

	cargo.reset()
	out = apiOut({ fn = 'storedImages', titles = '' })
	ok(has(out, '"stored":[]'), 'storedImages: nothing asked, an empty array back')
	eq(#cargo.calls, 0, 'storedImages: and no query run for it')

	local many = {}
	for i = 1, 101 do many[i] = 'File:P' .. i .. '.jpg' end
	out = apiOut({ fn = 'storedImages', titles = table.concat(many, '#') })
	ok(has(out, '"error":') and has(out, 'at most 100'), 'storedImages: an oversized chunk -> error')

	-- error paths -> { error } div, still wrapped.
	out = apiOut({ fn = 'nope' })
	ok(wrapped(out) and has(out, '"error":'), 'unknown fn -> error div')
	ok(has(out, 'unknown fn'), 'error names the bad fn')
	out = apiOut({ fn = 'findNearbyParks', lat = '52.9' })
	ok(has(out, '"error":') and has(out, 'lat and lon'), 'missing lon -> error')
	out = apiOut({ fn = 'getRidesForPark' })
	ok(has(out, '"error":') and has(out, 'park required'), 'missing park -> error')
end)

--------------------------------------------------------------------------------
battery('ImageSubjects.searchParks pure', function()
	cargo.setResponder(responder({
		{ match = isTable('Amusement_Parks'), rows = {
			{ _pageName = 'Alton Towers',   Name = 'Alton Towers',   Country = '[[United Kingdom]]', Status = 'Operating' },
			{ _pageName = 'Alton Towers',   Name = 'Alton Towers',   Country = '[[United Kingdom]]', Status = 'Operating' }, -- dupe page
			{ _pageName = 'Altona Park',    Name = "''Altona Park''", Country = 'Germany',            Status = 'Defunct' },
		} },
	}))
	local out = ImageSubjects.searchParks('Alto')
	eq(#out, 2, 'deduped by page')
	eq(out[1].page, 'Alton Towers', 'ordered by name (Alton before Altona)')
	eq(out[1].country, '[[United Kingdom]]', 'country returned raw (facts-only)')
	eq(out[2].name, "''Altona Park''", 'name returned raw')
	eq(#ImageSubjects.searchParks('   '), 0, 'blank query -> empty')
end)

--------------------------------------------------------------------------------
battery('searchParks carries location and article for the Article Creator', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('Amusement_Parks'), rows = {
			{ _pageName = 'Cedar Point', Name = 'Cedar Point', Location = 'Sandusky', State = 'Ohio', Country = 'USA', Status = 'operating' },
		} },
		{ match = function(t, f) return t == 'Rides' and f == 'Park,Location,Country,State' end, rows = {
			{ Park = '[[Cedar Lake Park]]', Location = 'Cedar Lake', Country = 'USA', State = 'Indiana' },
		} },
	}))
	local out = ImageSubjects.searchParks('Ceda')
	eq(#out, 2, 'park with an article + red-link park')
	local byPage = {}
	for _, r in ipairs(out) do byPage[r.page] = r end
	eq(byPage['Cedar Point'].location, 'Sandusky', 'location from Amusement_Parks')
	eq(byPage['Cedar Point'].article, true, 'a park with its own page is flagged')
	eq(byPage['Cedar Lake Park'].location, 'Cedar Lake', 'red-link park takes its attraction\'s location')
	eq(byPage['Cedar Lake Park'].article, nil, 'a red-link park is not flagged')
	local found = false
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'Amusement_Parks' and (c.fields or ''):find('Location', 1, true) then found = true end
	end
	eq(found, true, 'Phase 1 reads Location')
end)

--------------------------------------------------------------------------------
battery('searchParks red-link parks (Navplate-Park pattern)', function()
	cargo.reset()
	-- _pageData is hit by resolvePageTitle for non-direct targets: model one
	-- redirect ("Alton Towers Resort" -> "Alton Towers") and leave a genuine
	-- red-link ("Alton Gardens") unresolved.
	local function pageDataRedirect(_, _, args)
		local w = args.where or ''
		if w:find('Alton Towers Resort', 1, true) then
			return { { PageName = 'Alton Towers' } }
		end
		return {}   -- red link: no page row
	end
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = pageDataRedirect },
		-- Phase 1: one real park with a page.
		{ match = isTable('Amusement_Parks'), rows = {
			{ _pageName = 'Alton Towers', Name = 'Alton Towers', Country = '[[United Kingdom]]', State = '', Status = 'Operating' },
		} },
		-- Phase 2: attraction Park links (Country/State come from the attraction).
		{ match = function(t, f) return t == 'Roller_Coasters' and f == 'Park,Location,Country,State' end, rows = {
			{ Park = '[[Alton Towers]]', Country = '[[United Kingdom]]', State = '' },   -- dup of the real park -> skipped, no resolve
			{ Park = '[[Alton Gardens]]', Country = '[[United Kingdom]]', State = '' },  -- red link -> surfaced, carries country
			{ Park = 'Travelling Funfair of Alton', Country = '[[United Kingdom]]', State = '' }, -- bare, unlinked -> skipped
		} },
		{ match = function(t, f) return t == 'Rides' and f == 'Park,Location,Country,State' end, rows = {
			{ Park = '[[Alton Towers Resort|Alton Towers]]', Country = '[[United Kingdom]]', State = '' }, -- redirect -> resolves to the real park -> deduped
		} },
		{ match = function(t, f) return t == 'Water_Slides' and f == 'Park,Location,Country,State' end, rows = {} },
	}))

	local out = ImageSubjects.searchParks('Alto')
	eq(#out, 2, 'real park + one red-link park (dup/redirect/bare all dropped)')
	-- Alphabetical by page: "Alton Gardens" < "Alton Towers".
	eq(out[1].page, 'Alton Gardens', 'red-link park interleaved alphabetically')
	eq(out[1].name, nil, 'red-link park has no stored name')
	eq(out[1].country, '[[United Kingdom]]', 'red-link park country sourced from its attraction')
	eq(out[2].page, 'Alton Towers', 'real park present')
	eq(out[2].country, '[[United Kingdom]]', 'real park keeps its raw country')

	-- The two non-direct targets (Alton Gardens, Alton Towers Resort) resolve in
	-- one batched _pageData lookup; the direct "[[Alton Towers]]" dup is not in it.
	local resolveCalls, askedDirect = 0, false
	for _, c in ipairs(cargo.calls) do
		if c.tables == '_pageData' then
			resolveCalls = resolveCalls + 1
			if (c.args.where or ''):find("'Alton Towers'", 1, true) then askedDirect = true end
		end
	end
	eq(resolveCalls, 1, 'one resolve for every non-direct target')
	eq(askedDirect, false, 'and a direct hit is not in it')
end)

--------------------------------------------------------------------------------
battery('searchParks red-link park via frame API', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },   -- red link, unresolved
		{ match = isTable('Amusement_Parks'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and f == 'Park,Location,Country,State' end, rows = {
			{ Park = '[[Wonderland Fun Park]]', Country = '[[United Kingdom]]', State = '' },
		} },
		{ match = function(t, f) return t == 'Rides' and f == 'Park,Location,Country,State' end, rows = {} },
		{ match = function(t, f) return t == 'Water_Slides' and f == 'Park,Location,Country,State' end, rows = {} },
	}))
	local WRAP = '<div class="imagesubjects-data" style="display:none">'
	local out = ImageSubjects.api({ args = { fn = 'searchParks', q = 'Wonder' } })
	local body = out:sub(#WRAP + 1, -7)
	ok(body:find('"page":"Wonderland Fun Park"', 1, true) ~= nil, 'red-link park emitted through transport')
	ok(body:find('"country":"United Kingdom"', 1, true) ~= nil, 'red-link park country cleaned + emitted')
	ok(body:find('"name"', 1, true) == nil, 'no name key for a red-link park (nil dropped in JSON)')
end)

--------------------------------------------------------------------------------
battery('searchParks red-link park US state guard', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = isTable('Amusement_Parks'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and f == 'Park,Location,Country,State' end, rows = {
			{ Park = '[[Some Texas Park]]', Country = 'USA', State = 'Texas' },
		} },
		{ match = function(t, f) return t == 'Rides' and f == 'Park,Location,Country,State' end, rows = {
			-- Non-US park with a stray State value -> State must be ignored.
			{ Park = '[[Some German Park]]', Country = 'Germany', State = 'Bavaria' },
		} },
		{ match = function(t, f) return t == 'Water_Slides' and f == 'Park,Location,Country,State' end, rows = {} },
	}))
	local out = ImageSubjects.searchParks('Some')
	local byPage = {}
	for _, r in ipairs(out) do byPage[r.page] = r end
	eq(byPage['Some Texas Park'].state, 'Texas', 'US red-link park keeps its state')
	eq(byPage['Some German Park'].state, nil, 'non-US red-link park drops stray state')
end)

--------------------------------------------------------------------------------
-- A photo from 2009 is captioned with what the park was called in 2009, and that
-- is what gets typed. Amusement_Parks holds only the current name, so the search
-- has to reach through History to find the park under the name it has lost.
-- The read is a join now — attractions write Type = 'name' rows too, so the
-- park search has to scope itself to pages that have an Amusement_Parks row.
-- One read carries both the matched former name and the park's context line,
-- where it used to take a History read plus a batched Amusement_Parks lookup.
local function historyWhere(t, _, args)
	return t == 'History,Amusement_Parks'
		and (args.where or ''):find('History.Type = "name"', 1, true) ~= nil
end
battery('searchParks — a park found by a name it no longer has', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = historyWhere, rows = {
			-- Page/FormerName are the join's aliases; Name and the rest come off
			-- the joined Amusement_Parks row in the same read.
			{ Page = 'Gulliver\'s Valley', FormerName = 'Camelot Theme Park',
			  Name = 'Gulliver\'s Valley', Country = '[[United Kingdom]]',
			  State = '', Status = 'Operating' },
		} },
		{ match = isTable('Amusement_Parks'), rows = {} },   -- nothing is called Camelot today
		{ match = fieldsHave('Park,Location,Country,State'), rows = {} },
	}))

	local out = ImageSubjects.searchParks('Camelot')
	eq(#out, 1, 'the park is reachable by its former name')
	eq(out[1].page, 'Gulliver\'s Valley', 'and resolves to the page it lives at now')
	eq(out[1].name, 'Gulliver\'s Valley', 'carrying the name it has today')
	eq(out[1].formerName, 'Camelot Theme Park', 'and the name that actually matched')
	eq(out[1].country, '[[United Kingdom]]', 'context line sourced from the park row')
end)

--------------------------------------------------------------------------------
-- The scoping is the whole reason this read is a join. History is shared with
-- attractions, which write a name spell per location, so an unscoped read would
-- spend its row limit on rides and lose the park entirely. And because Cargo
-- emits LEFT OUTER for every join, the guard is what keeps non-park pages from
-- coming back with an empty right side rather than not at all.
battery('searchParks — the History read is scoped to parks', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = historyWhere, rows = {} },
		{ match = isTable('Amusement_Parks'), rows = {} },
		{ match = fieldsHave('Park,Location,Country,State'), rows = {} },
	}))
	ImageSubjects.searchParks('Camelot')

	local histCall
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'History,Amusement_Parks' then histCall = c end
	end
	ok(histCall ~= nil, 'the former-name read joins History to Amusement_Parks')
	ok(histCall and (histCall.args.join or ''):find('History._pageID=Amusement_Parks._pageID', 1, true) ~= nil,
		'joined on _pageID')
	ok(histCall and (histCall.args.where or ''):find('Amusement_Parks._pageID IS NOT NULL', 1, true) ~= nil,
		'guarded, so Cargo\'s LEFT OUTER join cannot leak non-park pages')
	ok(histCall and histCall.fields:find('History._pageName=Page', 1, true) ~= nil,
		'aliased — a table-qualified _pageName is unaddressable from Lua')
end)

--------------------------------------------------------------------------------
battery('searchParks — a current name beats a former one', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = historyWhere, rows = {
			-- A different park used to be called "Adventure Island".
			{ Page = 'Somewhere Else', FormerName = 'Adventure Island',
			  Name = 'Somewhere Else', Country = 'UK', State = '' },
		} },
		{ match = isTable('Amusement_Parks'), rows = {
			{ _pageName = 'Adventure Island', Name = 'Adventure Island', Country = 'UK', State = '' },
		} },
		{ match = fieldsHave('Park,Location,Country,State'), rows = {} },
	}))

	local out = ImageSubjects.searchParks('Adventure Island')
	eq(#out, 2, 'both parks are offered')
	eq(out[1].page, 'Adventure Island', 'the park still called that comes first')
	eq(out[1].formerName, nil, 'a direct hit carries no former name')
	eq(out[2].page, 'Somewhere Else', 'the one that used to be called it follows')
	eq(out[2].formerName, 'Adventure Island', 'and says which name matched')
end)

--------------------------------------------------------------------------------
battery('searchParks — a park already found by its current name is not doubled', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		-- The park kept its name through a spell recorded in History.
		{ match = historyWhere, rows = {
			{ Page = 'Blackpool Pleasure Beach', FormerName = 'Blackpool Pleasure Beach',
			  Name = 'Blackpool Pleasure Beach', Country = 'UK', State = '' },
		} },
		{ match = isTable('Amusement_Parks'), rows = {
			{ _pageName = 'Blackpool Pleasure Beach', Name = 'Blackpool Pleasure Beach',
			  Country = 'UK', State = '' },
		} },
		{ match = fieldsHave('Park,Location,Country,State'), rows = {} },
	}))

	local out = ImageSubjects.searchParks('Pleasure Beach')
	eq(#out, 1, 'one row, not one per source')
	eq(out[1].formerName, nil, 'and it is the direct hit, not the History one')
end)

--------------------------------------------------------------------------------
battery('searchParks — relevance leads the sort', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = historyWhere, rows = {} },
		{ match = isTable('Amusement_Parks'), rows = {
			-- Alphabetically this is the order; by relevance it is upside down.
			{ _pageName = 'Aqua Sea World Resort', Name = 'Aqua Sea World Resort', Country = 'USA', State = '' },
			{ _pageName = 'Sea World', Name = 'Sea World', Country = 'Australia', State = '' },
			{ _pageName = 'Sea World Orlando', Name = 'Sea World Orlando', Country = 'USA', State = 'Florida' },
		} },
		{ match = fieldsHave('Park,Location,Country,State'), rows = {} },
	}))

	local out = ImageSubjects.searchParks('Sea World')
	eq(out[1].page, 'Sea World', 'the exact park asked for, not the alphabet')
	eq(out[2].page, 'Sea World Orlando', 'then the one that starts with it')
	eq(out[3].page, 'Aqua Sea World Resort', 'then the merely-contains match')
	ok(out[1]._relevance == nil, 'the sort key does not ride out to the gadget')
end)

--------------------------------------------------------------------------------
battery('frame API: searchParks dispatch + clean', function()
	local WRAP = '<div class="imagesubjects-data" style="display:none">'
	local function body(out) return out:sub(#WRAP + 1, -7) end
	local function has(out, frag) return body(out):find(frag, 1, true) ~= nil end

	cargo.setResponder(responder({
		{ match = isTable('Amusement_Parks'), rows = {
			{ _pageName = 'Alton Towers', Name = 'Alton Towers', Country = '[[United Kingdom]]', Status = 'Operating' },
		} },
	}))
	local out = ImageSubjects.api({ args = { fn = 'searchParks', q = 'Alto' } })
	ok(has(out, '"results":['), 'payload keyed on results')
	ok(has(out, '"page":"Alton Towers"'), 'park page present')
	ok(has(out, '"country":"United Kingdom"'), 'country markup-cleaned')
	ok(not has(out, '[['), 'no link markup survives')
end)

--------------------------------------------------------------------------------
battery('countryList (pure + frame API)', function()
	local list = ImageSubjects.countryList()
	ok(type(list) == 'table' and #list > 100, 'returns the full country list')
	local set = {}
	for _, c in ipairs(list) do set[c] = true end
	ok(set['France'] and set['Japan'], 'contains expected countries')
	ok(set['UK'] and set['USA'] and set['UAE'], 'abbreviations kept verbatim (match stored data)')
	ok(set['ship'], "keeps 'ship' verbatim from the source list")

	local WRAP = '<div class="imagesubjects-data" style="display:none">'
	local out = ImageSubjects.api({ args = { fn = 'countryList' } })
	ok(out:sub(1, #WRAP) == WRAP and out:sub(-6) == '</div>', 'wrapped in data div')
	local body = out:sub(#WRAP + 1, -7)
	ok(body:find('"countries":[', 1, true) ~= nil, 'payload keyed on countries')
	ok(body:find('"France"', 1, true) ~= nil, 'a country present in JSON')
end)

--------------------------------------------------------------------------------
battery('searchParks Images-only parks (custom parks from documented photos)', function()
	cargo.reset()
	-- _pageData models one redirect ("Water World Resort" -> "Water World");
	-- everything else is a genuine custom/red-link (unresolved).
	local function pageData(_, _, args)
		if (args.where or ''):find('Water World Resort', 1, true) then
			return { { PageName = 'Water World' } }
		end
		return {}
	end
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = pageData },
		-- Phase 1: one real park with a page.
		{ match = isTable('Amusement_Parks'), rows = {
			{ _pageName = 'Water World', Name = 'Water World', Country = '[[USA]]', State = '', Status = 'Operating' },
		} },
		-- Phase 2: no attraction-referenced parks.
		{ match = function(t, f) return t == 'Roller_Coasters' and f == 'Park,Location,Country,State' end, rows = {} },
		{ match = function(t, f) return t == 'Rides' and f == 'Park,Location,Country,State' end, rows = {} },
		{ match = function(t, f) return t == 'Water_Slides' and f == 'Park,Location,Country,State' end, rows = {} },
		-- Phase 3: Images.Park grouped.
		{ match = function(t, f) return t == 'Images' and f == 'Park' end, rows = {
			{ Park = 'Water World' },         -- dup of Phase 1 -> skipped (no resolve)
			{ Park = 'Waterpark Lebyazhy' },  -- custom, no page -> surfaced
			{ Park = 'Water World Resort' },  -- redirect -> resolves to Water World -> deduped
		} },
	}))
	local out = ImageSubjects.searchParks('Water')
	local byPage = {}
	for _, r in ipairs(out) do byPage[r.page] = r end
	eq(#out, 2, 'real park + one custom image park (dup + redirect dropped)')
	ok(byPage['Waterpark Lebyazhy'] ~= nil, 'custom image-only park surfaced')
	eq(byPage['Waterpark Lebyazhy'].name, nil, 'image-only park has no stored name')
	eq(byPage['Waterpark Lebyazhy'].country, nil, 'image-only park has no country')
	ok(byPage['Water World'] ~= nil, 'real park present, not duplicated by Images')
	-- Alpha by page: "Water World" (space) < "Waterpark Lebyazhy" (p).
	eq(out[1].page, 'Water World', 'ordered by page')
	eq(out[2].page, 'Waterpark Lebyazhy', 'image park interleaved alphabetically')
end)

--------------------------------------------------------------------------------
battery('searchAttractions Images-only rides (custom rides from documented photos)', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end, rows = {} },
		{ match = function(t, f) return t == 'Rides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end, rows = {} },
		{ match = function(t, f) return t == 'Water_Slides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end, rows = {
			{ _pageName = 'Runoff Rapids (Water World Colorado)', Name = 'Runoff Rapids',
			  Park = '[[Water World Colorado]]', Status = 'operating', Coord = '' },
		} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		-- Images: one row whose #-list holds both the real ride (deduped) and a
		-- custom one, plus a non-matching element that must be filtered out.
		{ match = function(t, f) return t == 'Images' and f:find('Attraction,Park', 1, true) == 1 end, rows = {
			{ Attraction = 'Runoff Rapids (Water World Colorado)#Thunder Rapids#Sunny Plaza',
			  Park = 'Water World Colorado' },
		} },
	}))
	local res = ImageSubjects.searchAttractions('Rapids')
	local byName = {}
	for _, r in ipairs(res) do byName[r.name] = r end
	eq(#res, 2, 'real ride (once) + one custom image ride; non-matching element dropped')
	ok(byName['Runoff Rapids'] ~= nil, 'real ride present, not duplicated by Images')
	ok(byName['Thunder Rapids'] ~= nil, 'custom image-only ride surfaced')
	eq(byName['Thunder Rapids'].park, 'Water World Colorado', 'image ride carries its park')
	eq(byName['Thunder Rapids'].source, 'Images', 'image ride tagged with its source')
	ok(byName['Sunny Plaza'] == nil, 'element not matching the query is filtered out')
	-- operating (rank 1) sorts before the unranked image ride.
	eq(res[1].name, 'Runoff Rapids', 'ranked ride first')

	-- Type scope maps the short key to the Images.Type label, server-side.
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Rides' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		{ match = function(t, f) return t == 'Images' and f:find('Attraction,Park', 1, true) == 1 end, rows = {} },
	}))
	ImageSubjects.searchAttractions('Rapids', { type = 'water slide' })
	local imgWhere
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'Images' then imgWhere = c.args.where end
	end
	-- HOLDS, not '=': Images.Type is a list field, so a photo tagged with both a
	-- coaster and a water slide must still answer to a water-slide scope.
	ok(imgWhere and imgWhere:find('Type HOLDS "Water slide"', 1, true) ~= nil,
		'Images read is type-scoped by the mapped label, via HOLDS')
	ok(imgWhere and imgWhere:find('Type = "', 1, true) == nil,
		'no equality test against the list field')
end)

--------------------------------------------------------------------------------
battery('searchAttractions scopes to SEVERAL kinds at once', function()
	-- The Drayton Manor case: one photo holding a coaster and a flat ride, so the
	-- picker searches both kinds in one read.
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Rides' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		{ match = function(t, f) return t == 'Images' and f:find('Attraction,Park', 1, true) == 1 end, rows = {} },
	}))
	ImageSubjects.searchAttractions('Shock', { types = { 'coaster', 'ride' } })

	local read, imgWhere = {}, nil
	for _, c in ipairs(cargo.calls) do
		read[c.tables] = true
		if c.tables == 'Images' then imgWhere = c.args.where end
	end
	ok(read.Roller_Coasters, 'coaster table read')
	ok(read.Rides, 'ride table read')
	ok(not read.Water_Slides, 'unscoped kind NOT read')
	-- Both labels, OR-ed: the row is wanted if it holds either.
	ok(imgWhere and imgWhere:find('Type HOLDS "Roller coaster"', 1, true) ~= nil, 'coaster label in the Images scope')
	ok(imgWhere and imgWhere:find('Type HOLDS "Ride"', 1, true) ~= nil, 'ride label in the Images scope')
	ok(imgWhere and imgWhere:find(' OR ', 1, true) ~= nil, 'the two labels OR together')

	-- An unrecognised kind contributes nothing rather than widening the search:
	-- searching everything is a worse answer to a typo than searching nothing.
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function() return true end, rows = {} },
	}))
	ImageSubjects.searchAttractions('Shock', { types = { 'coaster', 'log flume' } })
	local read2 = {}
	for _, c in ipairs(cargo.calls) do read2[c.tables] = true end
	ok(read2.Roller_Coasters, 'the recognised kind still scopes')
	ok(not read2.Rides and not read2.Water_Slides, 'an unrecognised kind does not widen the scope')

	-- An EMPTY types list alongside the single-kind shorthand must not widen
	-- either — the frame entry point always passes a list, empty or not.
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function() return true end, rows = {} },
	}))
	ImageSubjects.searchAttractions('Shock', { types = {}, type = 'ride' })
	local read3 = {}
	for _, c in ipairs(cargo.calls) do read3[c.tables] = true end
	ok(read3.Rides, 'the shorthand is read alongside an empty list')
	ok(not read3.Roller_Coasters, 'and it still narrows')
end)

--------------------------------------------------------------------------------
battery('searchAttractions projects the kind from the source table', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end, rows = {
			{ _pageName = 'Shockwave (Drayton Manor)', Name = 'Shockwave',
			  Park = '[[Drayton Manor]]', Status = 'operating', Coord = '' },
		} },
		{ match = function(t, f) return t == 'Rides' and f:find('_pageName,Name,Park,Status,Coord', 1, true) ~= nil end, rows = {
			{ _pageName = 'Shockwave Swing', Name = 'Shockwave Swing',
			  Park = '[[Drayton Manor]]', Status = 'operating', Coord = '' },
		} },
		{ match = function(t) return t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		{ match = function(t, f) return t == 'Images' and f:find('Attraction,Park', 1, true) == 1 end, rows = {
			{ Attraction = 'Shockwave Splash', Park = 'Drayton Manor' },
		} },
	}))
	local res = ImageSubjects.searchAttractions('Shock', { types = { 'coaster', 'ride' } })
	local byName = {}
	for _, r in ipairs(res) do byName[r.name] = r end
	eq(byName['Shockwave'].type, 'coaster', 'coaster-table hit projects its kind')
	eq(byName['Shockwave Swing'].type, 'ride', 'ride-table hit projects its kind')
	eq(byName['Shockwave Splash'].type, nil, 'an Images-only hit has no table and so no kind')
end)

--------------------------------------------------------------------------------
battery('imageRowType: one kind establishes, several establish none', function()
	local rowType = ImageSubjects._imageRowType
	eq(rowType('Roller coaster'), 'coaster', 'single label maps')
	eq(rowType('Water slide'), 'water slide', 'multi-word label maps')
	-- Type is not paired with the Attraction list, so a row naming two kinds
	-- cannot say which attraction is which. Untyped beats confidently wrong.
	eq(rowType('Roller coaster#Ride'), nil, 'two kinds establish none')
	eq(rowType('Roller coaster#Roller coaster'), 'coaster', 'a repeat is still one kind')
	eq(rowType('Ride#Not a kind'), 'ride', 'an unrecognised label is ignored, not a conflict')
	eq(rowType('Park'), nil, 'a non-attraction label establishes nothing')
	eq(rowType(''), nil, 'empty')
	eq(rowType(nil), nil, 'nil')
end)

--------------------------------------------------------------------------------
battery('getRidesForPark unions image-only custom rides', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t, f) return t == 'Roller_Coasters' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Owner,Category1,Category2,Category3,Category4,Category5,Category6' end, rows = {} },
		{ match = function(t, f) return t == 'Rides' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Owner,Indoor' end, rows = {} },
		{ match = function(t, f) return t == 'Water_Slides' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Environment' end, rows = {
			{ _pageName = 'Aspen Falls (Water World Colorado)', Name = 'Aspen Falls', Status = 'operating' },
		} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		-- Images union for the park: the roster ride (deduped) plus two customs.
		{ match = function(t, f) return t == 'Images' and f == 'Attraction,Type' end, rows = {
			{ Attraction = 'Aspen Falls (Water World Colorado)#Columbine Cascade#Marmot Mayhem',
			  Type = 'Water slide' },
		} },
	}))
	local rides = ImageSubjects.getRidesForPark('Water World Colorado')
	eq(#rides, 3, 'roster ride + two image-only rides')
	local byName = {}
	for _, r in ipairs(rides) do byName[r.name] = r end
	ok(byName['Aspen Falls'] ~= nil, 'roster ride present, not duplicated by Images')
	ok(byName['Columbine Cascade'] ~= nil, 'image-only ride surfaced')
	eq(byName['Columbine Cascade'].present, true, 'image ride treated as present')
	eq(byName['Columbine Cascade'].type, 'water slide', 'image ride type from Images.Type label')
	eq(byName['Columbine Cascade'].statusRank, 9, 'image ride ranks as unknown status')
	eq(byName['Marmot Mayhem'].page, 'Marmot Mayhem', 'second image ride surfaced')
	eq(rides[1].name, 'Aspen Falls', 'operating roster ride sorts before unranked image rides')

	-- A photo documenting BOTH a coaster and a flat ride types neither of them:
	-- Images.Type is a list with no pairing to Attraction, so there is nothing to
	-- say which custom ride is which. The rides still list, just untyped — which
	-- is what keeps them visible under every kind scope rather than under a
	-- guessed one.
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = {} },
		{ match = function(t) return t == 'Roller_Coasters' or t == 'Rides' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		{ match = function(t, f) return t == 'Images' and f == 'Attraction,Type' end, rows = {
			{ Attraction = 'Shockwave Splash#Marmot Mayhem', Type = 'Roller coaster#Ride' },
		} },
	}))
	local mixed = ImageSubjects.getRidesForPark('Drayton Manor')
	eq(#mixed, 2, 'both image-only rides surfaced')
	eq(mixed[1].type, nil, 'a two-kind photo types neither ride')
	eq(mixed[2].type, nil, 'nor the second')
end)

--------------------------------------------------------------------------------
battery('getRidesForPark resolves redirects on image-tagged attractions', function()
	-- The Thorpe Park report: photos tagged "Stealth (Thorpe Park)" and "Swarm",
	-- both redirects to roster rides, listed as extra picks beside the real ones.
	-- Each image title must canonicalise before the dedupe, and a redirect
	-- repeated across rows must cost one _pageData resolve, not one per row.
	local resolveCalls = 0
	cargo.reset()
	cargo.setResponder(responder({
		-- findAllTitlesForPage: the park's own titles.
		{ match = function(t, f) return t == '_pageData' and f == '_pageTitle=PageTitle' end,
		  rows = { { PageTitle = 'Thorpe Park' } } },
		-- resolvePageTitle: the redirect map, counted.
		{ match = function(t, f) return t == '_pageData' and f == '_pageNameOrRedirect=PageName' end,
		  rows = function(_, _, args)
			resolveCalls = resolveCalls + 1
			if (args.where or ''):find('Stealth (Thorpe Park)', 1, true) then
				return { { PageName = 'Stealth' } }
			elseif (args.where or ''):find('Swarm"', 1, true) then
				return { { PageName = 'The Swarm' } }
			end
			return {}
		  end },
		{ match = function(t, f) return t == 'Roller_Coasters' and f == '_pageName,Name,Status,Opened,Closed,Opened_EDTF,Closed_EDTF,Coord__lat=Lat,Coord__lon=Lon,Park,Location,Country,Image,Owner,Category1,Category2,Category3,Category4,Category5,Category6' end, rows = {
			{ _pageName = 'Stealth',    Name = 'Stealth',    Status = 'operating' },
			{ _pageName = 'The Swarm',  Name = 'The Swarm',  Status = 'operating' },
		} },
		{ match = function(t) return t == 'Rides' or t == 'Water_Slides' end, rows = {} },
		{ match = function(t) return t == 'Roller_Coaster_Past_Locations' end, rows = {} },
		-- Two photo rows, each tagging both redirects, plus one genuine custom.
		{ match = function(t, f) return t == 'Images' and f == 'Attraction,Type' end, rows = {
			{ Attraction = 'Stealth (Thorpe Park)#Swarm', Type = 'Roller coaster' },
			{ Attraction = 'Swarm#Old Mine Train',        Type = 'Roller coaster' },
		} },
	}))

	local rides = ImageSubjects.getRidesForPark('Thorpe Park')
	local byPage = {}
	for _, r in ipairs(rides) do
		ok(byPage[r.page] == nil, 'no duplicate entry for ' .. tostring(r.page))
		byPage[r.page] = r
	end
	eq(#rides, 3, 'two roster rides + one genuinely image-only ride')
	ok(byPage['Stealth'] ~= nil, 'redirect folded into the roster ride')
	ok(byPage['Stealth (Thorpe Park)'] == nil, 'redirect title not offered as its own pick')
	ok(byPage['Swarm'] == nil, '"Swarm" not offered beside "The Swarm"')
	eq(byPage['The Swarm'].status, 'operating', 'roster row survives, not overwritten by the image row')
	ok(byPage['Old Mine Train'] ~= nil, 'a true image-only ride still surfaces')
	eq(resolveCalls, 3, 'one resolve per distinct image title, memoised across rows')
end)

--------------------------------------------------------------------------------
battery('CargoUtils redirect helpers escape the title', function()
	-- Both helpers interpolate a page title straight into a double-quoted WHERE.
	-- The delimiter is ", so apostrophes are safe; the exposure is " and \.
	-- Latent today (no such page has photos), but a single upload would bite.
	local function whereFor(fn, title)
		cargo.reset()
		cargo.setResponder(responder({ { match = isTable('_pageData'), rows = {} } }))
		fn(title)
		return cargo.calls[1].args.where
	end

	local w = whereFor(CargoUtils.resolvePageTitle, 'Wet "N" Wild')
	ok(w:find('_pageTitle = "Wet \\"N\\" Wild"', 1, true) ~= nil,
		'resolvePageTitle escapes double quotes: ' .. w)

	w = whereFor(CargoUtils.resolvePageTitle, 'X:\\ No Way Out')
	ok(w:find('_pageTitle = "X:\\\\ No Way Out"', 1, true) ~= nil,
		'resolvePageTitle escapes backslashes: ' .. w)

	w = whereFor(CargoUtils.findAllTitlesForPage, 'Wet "N" Wild')
	ok(w:find('_pageNameOrRedirect = "Wet \\"N\\" Wild"', 1, true) ~= nil,
		'findAllTitlesForPage escapes double quotes: ' .. w)

	w = whereFor(CargoUtils.findAllTitlesForPage, 'X:\\ No Way Out')
	ok(w:find('_pageNameOrRedirect = "X:\\\\ No Way Out"', 1, true) ~= nil,
		'findAllTitlesForPage escapes backslashes: ' .. w)

	-- Apostrophes must pass through untouched — escaping them would break the
	-- large population of real titles like Michigan's Adventure.
	w = whereFor(CargoUtils.resolvePageTitle, "Michigan's Adventure")
	ok(w:find('_pageTitle = "Michigan\'s Adventure"', 1, true) ~= nil,
		'apostrophes pass through unescaped: ' .. w)

	-- Escaping must not disturb the resolution result itself.
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('_pageData'), rows = { { PageName = 'Titan (Walygator Sud-Ouest)' } } },
	}))
	eq(CargoUtils.resolvePageTitle('Speed The Ride (Oakwood)'), 'Titan (Walygator Sud-Ouest)',
		'redirect still resolves through the escaped query')
end)

--------------------------------------------------------------------------------
-- ImageGallery. Fixtures are real rows probed live against coasterpedia.net;
-- row counts are trimmed for readability where noted, but titles, park values
-- and date precisions are verbatim. Matching is on table + WHERE fragment,
-- never the exact projection string: a changed field list must fail loudly
-- rather than silently return {}.
--------------------------------------------------------------------------------
local IMAGES_TABLES = 'Images=I,_pageData=PD'
local function whereHas(sub)
	return function(_, _, args) return ((args or {}).where or ''):find(sub, 1, true) ~= nil end
end
local function isImagesQuery(page)
	return function(t, f, args)
		return t == IMAGES_TABLES and whereHas(page)(t, f, args)
	end
end
local function isPastQuery(t) return t == 'Roller_Coaster_Past_Locations' end
-- resolvePageTitle: _pageData alone, keyed by the title being resolved.
local function isResolve(title)
	return function(t, _, args)
		return t == '_pageData' and (((args or {}).where or ''):find('_pageTitle = "' .. title .. '"', 1, true) ~= nil)
	end
end

battery('ImageGallery.imagesFor — Titan: redirect join + lead falls back to former park', function()
	-- Live: 36 photos, every one at Oakwood Theme Park, filed under the old
	-- title "Speed The Ride". The page's only past location IS Oakwood, so the
	-- attraction has nothing at its current park — the lead must fall back.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		-- Via spelled out: every photo is tagged "Speed The Ride", so that — not
		-- the page's own title — is the _pageData row the join matched through.
		{ match = isImagesQuery('Titan (Walygator Sud-Ouest)'), rows = {
			{ File = 'File:Speed The Ride (Oakwood Theme Park) 2019 02.jpg',
			  Attraction = 'Speed The Ride', Via = 'Speed The Ride',
			  Park = 'Oakwood Theme Park', Date = '2019-08-27', DatePrecision = '1',
			  Author = '[[User:ExampleOak|ExampleOak]]' },
			{ File = 'File:Speed The Ride (Oakwood Theme Park) 2010 01.jpg',
			  Attraction = 'Speed The Ride', Via = 'Speed The Ride',
			  Park = 'Oakwood Theme Park', Date = '2010-06-29', DatePrecision = '1' },
			{ File = 'File:Speed The Ride (Oakwood Theme Park) 2006 01.jpg',
			  Attraction = 'Speed The Ride', Via = 'Speed The Ride',
			  Park = 'Oakwood Theme Park', Date = '2006-08-05', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			{ PageName = 'Titan (Walygator Sud-Ouest)', Park = '[[Oakwood Theme Park]]',
			  Opened = '2006-04-13', Closed = '2024-01-01' },
		} },
		{ match = isResolve('Oakwood Theme Park'), rows = { { PageName = 'Oakwood Theme Park' } } },
	}))

	local r = ImageGallery.imagesFor('Titan (Walygator Sud-Ouest)')
	eq(r.total, 3, 'all photos counted')
	eq(r.parkCount, 1, 'single park')
	eq(r.showHeaders, false, 'headers suppressed below two parks')
	eq(r.groups[1].present, false, 'Oakwood matched against past locations -> former')
	eq(r.groups[1].closed, '2024-01-01', 'era dates carried from past location')
	ok(r.lead ~= nil, 'lead falls back to a former-park photo, not nil')
	eq(r.lead.file, 'File:Speed The Ride (Oakwood Theme Park) 2019 02.jpg', 'lead is newest')
	eq(r.lead.author, '[[User:ExampleOak|ExampleOak]]',
		'author kept raw; cleaning belongs at the render boundary')
	eq(r.byPark['Oakwood Theme Park'].rows[1].file, r.lead.file, 'byPark reaches the same rows')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — Up and Overboard: park resolution + grouping', function()
	-- Live: 28 photos across three stored park values. Funplex Myrtle Beach is
	-- a genuine redirect. Fun Spot America is NOT — no such page exists — so it
	-- cannot merge into Fun Spot America (Kissimmee). See the note in the
	-- summary: that split is a data issue, not a code one.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isImagesQuery('Up and Overboard'), rows = {
			{ File = 'File:UO K1.jpg', Park = 'Fun Spot America (Kissimmee)', Date = '2025-03-13', DatePrecision = '1' },
			{ File = 'File:UO K2.jpg', Park = 'Fun Spot America (Kissimmee)', Date = '2025-03-12', DatePrecision = '1' },
			{ File = 'File:UO FS.jpg', Park = 'Fun Spot America', Date = '2025-02-01', DatePrecision = '1' },
			{ File = 'File:UO MB.jpg', Park = 'Funplex Myrtle Beach', Date = '2019-06-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			{ PageName = 'Up and Overboard', Park = '[[The Funplex Myrtle Beach]]',
			  Opened = '2019', Closed = '2024' },
		} },
		-- Redirect: the stored value differs from the canonical page.
		{ match = isResolve('Funplex Myrtle Beach'), rows = { { PageName = 'The Funplex Myrtle Beach' } } },
		{ match = isResolve('The Funplex Myrtle Beach'), rows = { { PageName = 'The Funplex Myrtle Beach' } } },
		{ match = isResolve('Fun Spot America (Kissimmee)'), rows = { { PageName = 'Fun Spot America (Kissimmee)' } } },
		-- No page: resolvePageTitle returns its input unchanged.
		{ match = isResolve('Fun Spot America'), rows = {} },
	}))

	local r = ImageGallery.imagesFor('Up and Overboard')
	eq(r.total, 4, 'every photo counted across parks')
	eq(r.parkCount, 3, 'three distinct parks after resolution')
	eq(r.showHeaders, true, 'headers shown at two or more parks')
	ok(r.byPark['The Funplex Myrtle Beach'] ~= nil, 'redirect resolved to canonical park title')
	ok(r.byPark['Funplex Myrtle Beach'] == nil, 'stored redirect title does not survive as a group')
	eq(r.byPark['The Funplex Myrtle Beach'].present, false, 'Myrtle Beach is a past location')
	eq(r.byPark['Fun Spot America (Kissimmee)'].present, true, 'current park')
	ok(r.byPark['Fun Spot America'] ~= nil,
		'non-existent park value passes through unmerged (data issue, documented)')
	eq(r.groups[1].present, true, 'current parks sort ahead of former')
	eq(r.lead.file, 'File:UO K1.jpg', 'lead is newest photo at a current park')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — Watubee: single park, apostrophe safety', function()
	-- Live: exactly 1 photo. The park name carries an apostrophe, which must
	-- reach the WHERE unescaped — the delimiter is ", so escaping ' would break
	-- the very large population of real titles that contain one.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isImagesQuery('Watubee'), rows = {
			{ File = "File:Watubee (Holiday World & Splashin' Safari) 2024 01.png",
			  Park = "Holiday World & Splashin' Safari", Date = '2024-07-06',
			  DatePrecision = '1', Author = 'Canobie Coaster' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve("Holiday World & Splashin' Safari"),
		  rows = { { PageName = "Holiday World & Splashin' Safari" } } },
	}))

	local r = ImageGallery.imagesFor('Watubee')
	eq(r.total, 1, 'one photo')
	eq(r.parkCount, 1, 'one park')
	eq(r.showHeaders, false, 'no headers for a single park')
	eq(r.groups[1].present, true, 'no past locations -> current')
	eq(r.lead.file, "File:Watubee (Holiday World & Splashin' Safari) 2024 01.png", 'lead set')
	eq(r.lead.datePrecision, '1', 'date precision carried alongside the value')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — the gap gate', function()
	-- A page with no photos must return zero, not one phantom row. Cargo joins
	-- default to LEFT OUTER JOIN, so the WHERE carries a null guard; this also
	-- proves the Lua side drops an empty File defensively.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isImagesQuery('Some Photoless Coaster'), rows = {
			{ File = '', Park = '', Date = '', Author = '' },
		} },
		{ match = isPastQuery, rows = {} },
	}))

	local r = ImageGallery.imagesFor('Some Photoless Coaster')
	eq(r.total, 0, 'phantom row does not count as a photo')
	eq(r.lead, nil, 'no lead -> caller falls through to its placeholder path')
	eq(r.parkCount, 0, 'no groups')
	eq(#r.groups, 0, 'groups is empty, not nil')
	eq(r.showHeaders, false, 'no headers')

	local imagesQ
	for _, c in ipairs(cargo.calls) do
		if c.tables == IMAGES_TABLES then imagesQ = c end
	end
	ok(imagesQ ~= nil, 'the images query ran')
	ok(imagesQ.args.where:find('I._pageName IS NOT NULL', 1, true) ~= nil,
		'null guard present in WHERE')
	ok(imagesQ.args.join:find('HOLDS', 1, true) ~= nil,
		'HOLDS used for the Attraction list field')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — memoised per page', function()
	-- An attraction page renders one infobox per past location on top of its
	-- own. Every one of them calls imagesFor; only the first may hit Cargo.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isImagesQuery('Watubee'), rows = {
			{ File = 'File:W1.png', Park = 'Holiday World', Date = '2024-07-06', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Holiday World'), rows = { { PageName = 'Holiday World' } } },
	}))

	local first = ImageGallery.imagesFor('Watubee')
	local callsAfterFirst = #cargo.calls
	local second = ImageGallery.imagesFor('Watubee')
	eq(#cargo.calls, callsAfterFirst, 'repeat call issues no further Cargo queries')
	ok(rawequal(first, second), 'same result table handed back')

	ImageGallery._resetCache()
	ImageGallery.imagesFor('Watubee')
	ok(#cargo.calls > callsAfterFirst, 'cache reset re-queries')
end)

--------------------------------------------------------------------------------
-- The attraction and park probes hit the same two tables with the same page
-- name in the WHERE, so these matchers split them on the Type predicate — the
-- only thing that actually differs.
local function isAttractionQuery(page)
	return function(t, f, args)
		return isImagesQuery(page)(t, f, args) and whereHas('Type HOLDS NOT "Logo"')(t, f, args)
	end
end
local function isParkImagesQuery(page)
	return function(t, f, args)
		return isImagesQuery(page)(t, f, args) and whereHas('Type HOLDS "Park"')(t, f, args)
	end
end

battery('ImageGallery.imagesFor — logos are not photos', function()
	-- Live: 78 Logo rows also carry Attraction, e.g. File:Abyss (Liseberg
	-- Oceana) Logo.png is tagged to the ride it belongs to. Unfiltered, the
	-- logo is a candidate for the infobox lead. The guard belongs in the WHERE
	-- rather than a post-filter so it can never be dropped by a caller.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Abyss (Liseberg Oceana)'), rows = {
			{ File = 'File:Abyss (Liseberg Oceana) 2023 01.jpg', Park = 'Liseberg Oceana',
			  Date = '2023-06-01', DatePrecision = '1', Type = 'Water slide' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Liseberg Oceana'), rows = { { PageName = 'Liseberg Oceana' } } },
	}))

	local r = ImageGallery.imagesFor('Abyss (Liseberg Oceana)')
	eq(r.total, 1, 'the photo is gathered')
	eq(r.lead.type, 'Water slide', 'lead is the photograph, not the logo')

	local sawGuard = false
	for _, c in ipairs(cargo.calls) do
		if (c.args.where or ''):find('I.Type HOLDS NOT "Logo"', 1, true) then sawGuard = true end
	end
	ok(sawGuard, 'logo exclusion is pushed into the Images query')
end)

--------------------------------------------------------------------------------
-- logoFor's two reads differ only in their join.
local function isLogoQuery(page, join)
	return function(t, f, args)
		return isImagesQuery(page)(t, f, args) and whereHas('Type HOLDS "Logo"')(t, f, args)
			and (args.join or '') == join
	end
end
local LOGO_BY_SUBJECT    = 'I.Subject = PD._pageName'
local LOGO_BY_ATTRACTION = 'I.Attraction HOLDS PD._pageName'

battery('ImageGallery.logoFor — newest logo across subject= and attraction=', function()
	-- Live: File:Montu (Busch Gardens Tampa) 2026 01.png names Montu only in
	-- attraction=, while backfilled ride logos carry subject= too. A rebrand
	-- leaves the old logo up, so the later upload wins.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isLogoQuery('Montu', LOGO_BY_SUBJECT), rows = {
			{ File = 'File:Montu logo.png', PageID = '5000', Owner = 'Montu' },
		} },
		{ match = isLogoQuery('Montu', LOGO_BY_ATTRACTION), rows = {
			{ File = 'File:Montu (Busch Gardens Tampa) 2026 01.png', PageID = '84975' },
			{ File = 'File:Montu logo.png', PageID = '5000' },
		} },
	}))
	eq(ImageGallery.logoFor('Montu'), 'File:Montu (Busch Gardens Tampa) 2026 01.png',
		'the newer upload wins, whichever column names the page')

	local guarded = 0
	for _, c in ipairs(cargo.calls) do
		if (c.args.where or ''):find('I.Type HOLDS "Logo"', 1, true) then guarded = guarded + 1 end
	end
	eq(guarded, 2, 'both reads are held to Type HOLDS "Logo"')

	local before = #cargo.calls
	ImageGallery.logoFor('Montu')
	eq(#cargo.calls, before, 'a second ask is answered from the memo')
end)

battery('ImageGallery.logoFor — a park logo reached through a redirect', function()
	-- A logo filed before a page move still names the old title. The join
	-- reaches it through the redirect's _pageData row, as photos are reached.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isLogoQuery('Imagicaa', LOGO_BY_SUBJECT), rows = {
			{ File = 'File:Adlabs Imagica logo.png', PageID = '700',
			  Owner = 'Adlabs Imagica', Via = 'Adlabs Imagica', Target = 'Imagicaa' },
		} },
	}))
	eq(ImageGallery.logoFor('Imagicaa'), 'File:Adlabs Imagica logo.png', 'found through the old title')
end)

battery('ImageGallery.logoFor — a row the collation only pretended to match', function()
	-- MySQL's collation reads "Vertigo" and "Vértigo" as one; Lua does not.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isLogoQuery('Vertigo', LOGO_BY_SUBJECT), rows = {
			{ File = 'File:Vértigo logo.png', PageID = '900', Owner = 'Vértigo',
			  Via = 'Vértigo', Target = 'Vértigo' },
		} },
	}))
	eq(ImageGallery.logoFor('Vertigo'), nil, 'another page\'s logo is not borrowed')
end)

battery('ImageGallery.logoFor — no logo', function()
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({}))
	eq(ImageGallery.logoFor('Watubee'), nil, 'nothing documented: nil')
	local before = #cargo.calls
	eq(ImageGallery.logoFor('Watubee'), nil, 'still nil')
	eq(#cargo.calls, before, 'and the absence is memoised too')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — park page infers itself from the edge', function()
	-- Live: Ventura Park has 32 Type='Park' rows and is in no Attraction list.
	-- No page-type lookup happens — the attraction probe simply comes back
	-- empty and the park probe answers.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Ventura Park'), rows = {} },
		{ match = isParkImagesQuery('Ventura Park'), rows = {
			{ File = "File:Wet'n Wild Cancun 2012 03.jpg", Park = 'Ventura Park',
			  Date = '2012-03-24', DatePrecision = '1', Type = 'Park',
			  Author = 'leomtxwebmaster' },
			{ File = "File:Wet'n Wild Cancun 2012 04.jpg", Park = 'Ventura Park',
			  Date = '2012-03-24', DatePrecision = '1', Type = 'Park' },
		} },
		{ match = isResolve('Ventura Park'), rows = { { PageName = 'Ventura Park' } } },
	}))

	local r = ImageGallery.imagesFor('Ventura Park')
	eq(r.subjectKind, 'park', 'kind inferred from which probe answered')
	eq(r.total, 2, 'park photos gathered')
	eq(r.showHeaders, false, 'one park, no headers')
	eq(r.lead.file, "File:Wet'n Wild Cancun 2012 03.jpg", 'lead is newest park shot')

	-- A park does not relocate; asking would be a wasted query.
	local askedPast = false
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'Roller_Coaster_Past_Locations' then askedPast = true end
	end
	ok(not askedPast, 'no past-location query on the park path')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — ride pages stay at one Images query', function()
	-- The park probe must not cost the common case anything.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Watubee'), rows = {
			{ File = 'File:W1.png', Park = 'Holiday World', Date = '2024-07-06',
			  DatePrecision = '1', Type = 'Water slide' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Holiday World'), rows = { { PageName = 'Holiday World' } } },
	}))

	local r = ImageGallery.imagesFor('Watubee')
	eq(r.subjectKind, 'attraction', 'answered by the first probe')

	local imagesQueries = 0
	for _, c in ipairs(cargo.calls) do
		if c.tables == IMAGES_TABLES then imagesQueries = imagesQueries + 1 end
	end
	eq(imagesQueries, 1, 'park probe skipped when the attraction probe answers')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — one file, tagged twice, counted once', function()
	-- A file tagged with both an old and a current title that resolve to the
	-- same page comes back once per matching title from the HOLDS join. Titan
	-- doesn't trip this on today's data, so the duplicate would be silent.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		-- The file is tagged with both titles, so the HOLDS join returns it once
		-- per matching _pageData row — the old name and the current one.
		{ match = isAttractionQuery('Titan (Walygator Sud-Ouest)'), rows = {
			{ File = 'File:Speed The Ride (Oakwood Theme Park) 2019 02.jpg',
			  Attraction = 'Speed The Ride#Titan (Walygator Sud-Ouest)',
			  Via = 'Speed The Ride',
			  Park = 'Oakwood Theme Park', Date = '2019-08-27', DatePrecision = '1' },
			{ File = 'File:Speed The Ride (Oakwood Theme Park) 2019 02.jpg',
			  Attraction = 'Speed The Ride#Titan (Walygator Sud-Ouest)',
			  Via = 'Titan (Walygator Sud-Ouest)',
			  Park = 'Oakwood Theme Park', Date = '2019-08-27', DatePrecision = '1' },
			{ File = 'File:Speed The Ride (Oakwood Theme Park) 2010 01.jpg',
			  Attraction = 'Speed The Ride', Via = 'Speed The Ride',
			  Park = 'Oakwood Theme Park', Date = '2010-06-29', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Oakwood Theme Park'), rows = { { PageName = 'Oakwood Theme Park' } } },
	}))

	local r = ImageGallery.imagesFor('Titan (Walygator Sud-Ouest)')
	eq(r.total, 2, 'duplicate collapsed')
	eq(#r.groups[1].rows, 2, 'and not left in the group rows')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — gap gate survives both probes', function()
	-- Neither probe answers: the page has no photos of any kind, which is what
	-- the fill-me prompt gates on. subjectKind stays nil so a caller cannot
	-- mistake "no photos" for "not a park".
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({}))

	local r = ImageGallery.imagesFor('Some Photoless Coaster')
	eq(r.total, 0, 'nothing gathered')
	eq(r.lead, nil, 'no lead to promote')
	eq(r.subjectKind, nil, 'kind undetermined rather than guessed')
	eq(r.showHeaders, false, 'no headers on an empty result')
end)

--------------------------------------------------------------------------------
-- The collation guard. Cargo's tables are case- and accent-insensitive, so a
-- gather is handed rows about pages that merely look like this one. Ten pairs of
-- articles on the wiki are twins by that measure.
--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — a case-twin\'s photo is not this page\'s', function()
	-- Live pair: SpinOsaurus at Funland Hayling Island, and Spinosaurus. Two
	-- different rides; one photo, tagged to the second. It came back twice, by
	-- two independent routes — the join paired "Spinosaurus" with the page
	-- SpinOsaurus, and the WHERE selected Spinosaurus's own _pageData row — so
	-- fixing either side alone would have left the photo showing.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('SpinOsaurus'), rows = {
			{ File = 'File:Spinosaurus (Funland Hayling Island) 2022 01.jpg',
			  Attraction = 'Spinosaurus', Via = 'SpinOsaurus', Target = 'SpinOsaurus',
			  Park = 'Funland Hayling Island', Date = '2022-08-01', DatePrecision = '1' },
			{ File = 'File:Spinosaurus (Funland Hayling Island) 2022 01.jpg',
			  Attraction = 'Spinosaurus', Via = 'Spinosaurus', Target = 'Spinosaurus',
			  Park = 'Funland Hayling Island', Date = '2022-08-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
	}))

	local r = ImageGallery.imagesFor('SpinOsaurus')
	eq(r.total, 0, 'neither route counts as a photo of this ride')
	eq(r.lead, nil, 'the infobox slot stays empty rather than borrowing one')
	eq(r.subjectKind, nil, 'and nothing gathered means no kind is claimed')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — the ride it IS tagged to still gets it', function()
	-- The mirror image, and the half that must not regress: Spinosaurus keeps its
	-- own photo, and the newer one belonging to its twin does not lead.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Spinosaurus'), rows = {
			{ File = 'File:SpinOsaurus (Funland Hayling Island) 2024 01.jpg',
			  Attraction = 'SpinOsaurus', Via = 'SpinOsaurus', Target = 'SpinOsaurus',
			  Park = 'Funland Hayling Island', Date = '2024-08-01', DatePrecision = '1' },
			{ File = 'File:Spinosaurus (Funland Hayling Island) 2022 01.jpg',
			  Park = 'Funland Hayling Island', Date = '2022-08-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Funland Hayling Island'),
		  rows = { { PageName = 'Funland Hayling Island' } } },
	}))

	local r = ImageGallery.imagesFor('Spinosaurus')
	eq(r.total, 1, 'its own photo survives the guard')
	eq(r.lead.file, 'File:Spinosaurus (Funland Hayling Island) 2022 01.jpg',
		'and leads, though the twin\'s is newer')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — accents are a difference too', function()
	-- The collation folds accents as well as case, so Vértigo (Parque de
	-- Atracciones de Madrid) and Vertigo are twins on the same terms. Lua's '=='
	-- compares bytes, which is what makes one test cover both.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Vertigo'), rows = {
			{ File = 'File:Vértigo (Parque de Atracciones de Madrid) 2019 01.jpg',
			  Attraction = 'Vértigo', Via = 'Vertigo', Target = 'Vertigo',
			  Park = 'Parque de Atracciones de Madrid',
			  Date = '2019-01-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
	}))

	eq(ImageGallery.imagesFor('Vertigo').total, 0, 'an accented title is a different title')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — a twin\'s past locations do not move this ride', function()
	-- The past-locations read is keyed on _pageName and just as blind. Left
	-- unguarded, the twin's stint at the park this ride is standing in would mark
	-- the group former and hang the twin's era dates on it.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('SpinOsaurus'), rows = {
			{ File = 'File:SpinOsaurus 2024 01.jpg', Park = 'Funland Hayling Island',
			  Date = '2024-08-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			{ PageName = 'Spinosaurus', Park = '[[Funland Hayling Island]]',
			  Ordering = '1', Opened = '2015-01-01', Closed = '2023-01-01' },
		} },
		{ match = isResolve('Funland Hayling Island'),
		  rows = { { PageName = 'Funland Hayling Island' } } },
	}))

	local r = ImageGallery.imagesFor('SpinOsaurus')
	eq(r.total, 1, 'its own photo is gathered')
	eq(r.groups[1].present, true, 'the twin\'s stint does not make this park former')
	eq(r.groups[1].closed, nil, 'nor lend it the twin\'s era dates')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — the park probe carries the same guard', function()
	-- Photos OF a park join on I.Park, a scalar rather than a list, and the
	-- collation is no kinder there: same two routes in, same two tests.
	cargo.reset(); ImageGallery._resetCache()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Ventura Park'), rows = {} },
		{ match = isParkImagesQuery('Ventura Park'), rows = {
			{ File = 'File:Ventura park entrance.jpg', Park = 'Ventura park',
			  Via = 'Ventura Park', Target = 'Ventura Park',
			  Date = '2012-03-24', DatePrecision = '1', Type = 'Park' },
			{ File = 'File:Ventura park midway.jpg', Park = 'Ventura park',
			  Via = 'Ventura park', Target = 'Ventura park',
			  Date = '2013-03-24', DatePrecision = '1', Type = 'Park' },
		} },
	}))

	local r = ImageGallery.imagesFor('Ventura Park')
	eq(r.total, 0, 'a photo filed under a differently-cased park is not this park\'s')
	eq(r.subjectKind, nil, 'and the page is not declared a park on the strength of it')
end)

--------------------------------------------------------------------------------
-- Render surface. Assertions are on emitted markup, so these break loudly if
-- the structure shifts under the CSS.
--------------------------------------------------------------------------------
local function has(hay, needle, msg)
	ok(tostring(hay):find(needle, 1, true) ~= nil, msg)
end
local function hasNot(hay, needle, msg)
	ok(tostring(hay):find(needle, 1, true) == nil, msg)
end
local function countOf(hay, needle)
	local n, from = 0, 1
	while true do
		local s = tostring(hay):find(needle, from, true)
		if not s then return n end
		n = n + 1; from = s + 1
	end
end

--- A relocated ride: two parks, one of them past, and enough photos at the
--- current park to overflow the cap.
local function relocatedResponder(currentCount)
	local rows = {}
	for i = 1, currentCount do
		rows[#rows + 1] = { File = string.format('File:Cyclone AC %02d.jpg', i),
			Park = 'Adventure Cove', Date = '2020-05-01', DatePrecision = '1' }
	end
	rows[#rows + 1] = { File = 'File:Cyclone PP 01.jpg', Park = 'Pierpoint Park',
		Date = '2005-07-09', DatePrecision = '1', Description = 'Lift hill' }
	return responder({
		{ match = isAttractionQuery('Cyclone'), rows = rows },
		{ match = isPastQuery, rows = {
			{ PageName = 'Cyclone', Park = '[[Pierpoint Park]]',
			  Opened = '1998-04-01', Closed = '2012-10-28' },
		} },
		{ match = isResolve('Adventure Cove'), rows = { { PageName = 'Adventure Cove' } } },
		{ match = isResolve('Pierpoint Park'), rows = { { PageName = 'Pierpoint Park' } } },
	})
end

local function freshGallery()
	cargo.reset(); ImageGallery._resetCache()
	ImageGallery._resetRenderClaim(); ImageGallery._resetSubjectClaim()
	ImageGallery._resetUploadClaim(); ImageGallery._resetSubjectNames()
	ImageGallery._resetDisplayNames()
end

--- The display-name lookup: the only query that reaches for Amusement_Parks.
local function isNameQuery(tables)
	return (tables or ''):find('Amusement_Parks=PARK', 1, true) ~= nil
end

--- A frame carrying args plus the real frame surface, so extensionTag resolves
--- the way it does under #invoke.
local function frameWith(args)
	return setmetatable({ args = args or {} }, { __index = H.frame })
end

battery('ImageGallery.gallery — grouped, capped, headers shown for two parks', function()
	freshGallery()
	cargo.setResponder(relocatedResponder(13))

	local out = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	-- No gallery-level header: the cards are the whole block, each naming its own
	-- location and carrying its own upload button.
	hasNot(out, 'template-image-gallery__head', 'no header above the cards')
	hasNot(out, '14 total', 'and no page-wide total')
	eq(countOf(out, 'template-image-gallery__card'), 2, 'one CollapsibleCard per park')
	has(out, 't-collapsible-card', 'locations render as collapsible cards')
	-- The gadget scopes a clicked cell to its location with closest() on this
	-- class, so every location wrapper must carry it whatever shape it takes.
	eq(countOf(out, 'template-image-gallery__group'), 2, 'each card is a lightbox group')
	-- No infobox threaded a name in this battery, so the card title falls back to
	-- the page name; the shape "<name> at [[park]]" is what matters.
	has(out, 'Cyclone at [[Adventure Cove]]', 'current card titled name-at-park')
	has(out, 'template-image-gallery__era--current', 'current era styling hook')
	has(out, 'template-image-gallery__era--former', 'former era styling hook')
	has(out, 'former · 1998–2012', 'era span from past-location dates')

	-- Two locations, so six cells each. The current park has 13 photos, which
	-- overflows: five photos and the tile, filling one whole row of six.
	eq(countOf(out, 'link=File:Cyclone AC'), 5, 'five photos plus the tile fill the row')
	has(out, 'template-image-gallery__cell--more', 'last cell is the tile, not a photo')
	-- 13 at Adventure Cove, 1 at Pierpoint. The tile counts its own location,
	-- so the overlay it opens can be that location's — a page-wide 14 here
	-- would promise the Pierpoint photo the Adventure Cove overlay won't show.
	has(out, 'View all 13', 'tile counts its own location')
	hasNot(out, 'View all 14', 'not the page-wide total')
	has(out, 'data-image-gallery-park="Adventure Cove"', 'tile names the location it opens')
	eq(countOf(out, 'template-image-gallery__cell--more'), 1,
		'only the overflowing group gets one')

	-- The icon goes through Module:Icon like every other icon on the wiki,
	-- masked so it inherits the tile's colour instead of carrying its own fill.
	has(out, 'TI-Layout-grid.svg', 'tile carries the layout-grid icon')
	has(out, 't-icon--mask', 'rendered as a recolourable mask, not a thumbnail')
	eq(countOf(out, 'link=File:Cyclone PP'), 1, 'the under-cap group shows every photo')

	has(out, 'alt=Lift hill', 'description becomes alt text, not a visible caption')
	hasNot(out, 'gallerytext', 'no caption markup at all')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — one location gets the full twelve', function()
	-- The cap is not fixed: undivided, a group gets two rows of six rather than
	-- the one row it would get if the photos were split across parks.
	freshGallery()
	local rows = {}
	for i = 1, 20 do
		rows[#rows + 1] = { File = string.format('File:W%02d.jpg', i),
			Park = 'Holiday World', Date = '2024-07-06', DatePrecision = '1' }
	end
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Watubee'), rows = rows },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Holiday World'), rows = { { PageName = 'Holiday World' } } },
	}))

	local out = ImageGallery.gallery(frameWith({ page = 'Watubee' }))
	eq(countOf(out, 'link=File:W'), 11, 'eleven photos and the tile make twelve cells')
	has(out, 'View all 20', 'tile carries the true total')
	hasNot(out, 'template-image-gallery__grouphead', 'still no header for a single location')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — exactly at the cap shows no tile', function()
	-- The off-by-one that matters: 12 photos in one group is 12 photos, not 11
	-- and a tile promising a twelfth that is already on screen.
	freshGallery()
	local rows = {}
	for i = 1, 12 do
		rows[#rows + 1] = { File = string.format('File:W%02d.jpg', i),
			Park = 'Holiday World', Date = '2024-07-06', DatePrecision = '1' }
	end
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Watubee'), rows = rows },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Holiday World'), rows = { { PageName = 'Holiday World' } } },
	}))

	local out = ImageGallery.gallery(frameWith({ page = 'Watubee' }))
	eq(countOf(out, 'link=File:W'), 12, 'all twelve shown')
	hasNot(out, 'template-image-gallery__cell--more', 'nothing hidden, so no tile')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — single park suppresses headers', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Watubee'), rows = {
			{ File = 'File:W1.jpg', Park = 'Holiday World', Date = '2024-07-06',
			  DatePrecision = '1' },
			{ File = 'File:W2.jpg', Park = 'Holiday World', Date = '2023-07-06',
			  DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Holiday World'), rows = { { PageName = 'Holiday World' } } },
	}))

	local out = ImageGallery.gallery(frameWith({ page = 'Watubee' }))
	hasNot(out, 'template-image-gallery__grouphead', 'no header naming the only park')
	hasNot(out, '2 total', 'no page-wide total anywhere')
	has(out, 'template-image-gallery__grid', 'own grid, not a native gallery')
	has(out, 'link=File:W1.jpg', 'each cell still links to its File page')

	-- A lone location still gets its card: the card is the gallery's visible
	-- shape, and a bare grid read as loose content rather than a section.
	has(out, 't-collapsible-card', 'a lone location is still carded')
	eq(countOf(out, 'template-image-gallery__card'), 1, 'exactly one card')
	eq(countOf(out, 'template-image-gallery__group'), 1, 'and one scoped lightbox group')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — first occurrence wins, later ones stand down', function()
	-- The behaviour {{Image gallery}} relies on: inline placement in the prose
	-- expands before the navplate's copy, so the navplate renders nothing.
	freshGallery()
	cargo.setResponder(relocatedResponder(2))

	local first  = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	local second = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	ok(#first > 0, 'first occurrence renders')
	eq(second, '', 'second occurrence renders nothing at all')

	ImageGallery._resetRenderClaim()
	local third = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	ok(#third > 0, 'claim released for the next page parse')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — the render claim is not the read memo', function()
	-- The infobox reads imagesFor for its lead image and +N chip, and expands
	-- before everything else on the page. If it consumed the latch the page
	-- would lose its gallery entirely.
	freshGallery()
	cargo.setResponder(relocatedResponder(2))

	local read = ImageGallery.imagesFor('Cyclone')
	ok(read.lead ~= nil, 'infobox gets its lead')
	eq(read.total, 3, 'and its chip count')

	local out = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	ok(#out > 0, 'gallery still renders after the infobox has read')

	-- ...and it cost nothing extra: the memo served the second caller.
	local imagesQueries = 0
	for _, c in ipairs(cargo.calls) do
		if c.tables == IMAGES_TABLES then imagesQueries = imagesQueries + 1 end
	end
	eq(imagesQueries, 1, 'infobox and gallery share one Cargo read')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — gap prompt, and it claims the page too', function()
	freshGallery()
	cargo.setResponder(responder({}))

	local out = ImageGallery.gallery(frameWith({ page = 'Some Photoless Coaster' }))
	has(out, 'template-image-gallery--prompt', 'prompt state styled distinctly')
	has(out, 'No photos of Some Photoless Coaster yet', 'prompt names the subject')
	has(out, 'If you have one, add it.', 'invites an upload rather than just reporting absence')
	hasNot(out, 'template-image-gallery__head', 'no count header with nothing to count')

	-- One dashed box, and the whole box is the drop zone: the trigger hook sits
	-- on the --prompt root, not on a second inner bordered prompt.
	has(out, 'template-image-gallery--prompt imageWizardDrop', 'whole block is the drop zone')
	has(out, 'TI-Camera-plus.svg', 'camera icon on the prompt')
	has(out, 'Upload a photo', 'a real Upload button, not just a text link')
	has(out, 'Coasterpedia:Image Wizard', 'button keeps a no-JS / anon fallback link')

	-- Otherwise a page with no photos would show the prompt twice: once inline
	-- and again in the navplate.
	eq(ImageGallery.gallery(frameWith({ page = 'Some Photoless Coaster' })), '',
		'the prompt claims the page like a real gallery')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — one photo prompts for a second instead of gridding', function()
	-- The one photo is already the infobox's lead image. A card and a grid below
	-- it would show the reader the same picture twice, so the gallery proper
	-- starts at two and the block asks for the photo that would start it.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Lonely'), rows = {
			{ File = 'File:L1.jpg', Park = 'Holiday World', Date = '2024-07-06',
			  DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Holiday World'), rows = { { PageName = 'Holiday World' } } },
	}))

	local out = ImageGallery.gallery(frameWith({ page = 'Lonely' }))
	has(out, 'Only one photo of Lonely so far', 'says what is actually true')
	has(out, 'If you have another, add it.', 'asks for the one that would make a gallery')

	-- Same surface as the empty state, and the same drop zone.
	has(out, 'template-image-gallery--prompt imageWizardDrop', 'whole block is the drop zone')
	has(out, 'TI-Camera-plus.svg', 'camera icon on the prompt')
	has(out, 'Upload a photo', 'a real Upload button, not just a text link')

	-- Nothing of the grid survives: no card, no cell, no scoped payload, and no
	-- mount point (the gadget makes its own for the infobox's lead image).
	hasNot(out, 'template-image-gallery__cell', 'no grid')
	hasNot(out, 't-collapsible-card', 'no location card')
	hasNot(out, 'imagelightbox-data', 'no scoped payload with nothing to page through')
	hasNot(out, 'class="imageLightbox"', 'no mount point either')

	-- And it claims the page, so the navplate copy does not prompt again.
	eq(ImageGallery.gallery(frameWith({ page = 'Lonely' })), '',
		'the prompt claims the page like a real gallery')

	-- The infobox is unaffected: it still shows that photo, and the read is the
	-- same memo the prompt used.
	local slot = ImageGallery.infoboxSlot('Lonely')
	eq(slot.leadFile, 'File:L1.jpg', 'infobox still leads with the photo')
	eq(slot.chip, nil, 'and still shows no +N chip at one photo')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — defaults to the page it is on', function()
	freshGallery()
	H.setCurrentTitle('Watubee')
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Watubee'), rows = {
			{ File = 'File:W1.jpg', Park = 'Holiday World', Date = '2024-07-06',
			  DatePrecision = '1' },
			{ File = 'File:W2.jpg', Park = 'Holiday World', Date = '2023-07-06',
			  DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Holiday World'), rows = { { PageName = 'Holiday World' } } },
	}))

	local out = ImageGallery.gallery(frameWith({}))
	-- The card title is what names the subject now, so it is also what proves the
	-- gather ran against the current page rather than nothing.
	has(out, 'Watubee at [[Holiday World]]', 'no page= needed at the call site')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — a hostile description cannot break the grid', function()
	-- Description is a Wikitext column. A pipe inside alt= starts a new image
	-- parameter and a bracket closes the link early, so one bad row would
	-- corrupt every cell after it.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Watubee'), rows = {
			{ File = 'File:W1.jpg', Park = 'Holiday World', Date = '2024-07-06',
			  DatePrecision = '1',
			  Description = 'Front [[view]]|thumb|right {{template}}' },
			{ File = 'File:W2.jpg', Park = 'Holiday World', Date = '2023-07-06',
			  DatePrecision = '1', Description = '' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Holiday World'), rows = { { PageName = 'Holiday World' } } },
	}))

	local out = ImageGallery.gallery(frameWith({ page = 'Watubee' }))
	has(out, 'alt=Front view thumb right template', 'wikitext characters stripped from alt')
	eq(countOf(out, 'template-image-gallery__cell'), 2, 'both cells survive the bad row')
	has(out, 'alt=Photo of Watubee', 'empty description falls back to the subject')
end)

--------------------------------------------------------------------------------
-- The lightbox handoff. The contract the gadget depends on is that a payload is
-- scoped to one location group: the grids are split per location, so the
-- overlay a grid opens must not be able to page into another location's photos.

battery('ImageGallery.gallery — one payload per location, each holding only its own', function()
	freshGallery()
	cargo.setResponder(relocatedResponder(13))

	local out = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	eq(countOf(out, 'class="imagelightbox-data '), 2, 'one payload per group, not one per page')

	-- Pull each per-location payload's JSON object directly, so the check does
	-- not depend on the surrounding card markup — only that each payload is
	-- scoped to its own location.
	local blocks = {}
	for json in out:gmatch('imagelightbox%-data[ "].-(%b{})') do
		blocks[#blocks + 1] = json
	end
	eq(#blocks, 2, 'both group payloads matched')

	local ac = blocks[1]:find('Cyclone AC', 1, true) and blocks[1] or blocks[2]
	local pp = ac == blocks[1] and blocks[2] or blocks[1]

	has(ac, '"park":"Adventure Cove"', 'payload names its own location')
	hasNot(ac, 'Cyclone PP', 'and cannot reach the other location\'s photo')
	has(pp, '"park":"Pierpoint Park"', 'the former-location payload names its own')
	hasNot(pp, 'Cyclone AC', 'and cannot reach the current location\'s photos')
	has(pp, '"era":"former · 1998–2012"', 'era travels with the payload for the overlay header')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — the payload carries the overflow the grid does not', function()
	-- The whole reason the tile exists. 13 photos at Adventure Cove, six cells:
	-- five rendered plus the tile. The overlay has to be able to show all 13
	-- without going back to the API for the eight it never drew.
	freshGallery()
	cargo.setResponder(relocatedResponder(13))

	local out = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	eq(countOf(out, 'link=File:Cyclone AC'), 5, 'five photos drawn')
	eq(countOf(out, '"title":"File:Cyclone AC'), 13, 'all thirteen in the payload')
	has(out, 'Cyclone AC 13.jpg', 'including one the grid never rendered')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — cells carry their index into the payload', function()
	freshGallery()
	cargo.setResponder(relocatedResponder(13))

	local out = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	has(out, 'data-image-gallery-index="0"', 'first cell is index zero')
	has(out, 'data-image-gallery-index="4"', 'fifth cell indexed')
	hasNot(out, 'data-image-gallery-index="5"', 'the sixth cell is the tile, not a photo')
	-- The tile opens the set at the top, so "view all" and clicking a photo are
	-- one path in the gadget rather than two.
	has(out, 'cell--more" data-image-gallery-index="0"', 'tile opens at the start of the set')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — one mount point per gallery', function()
	freshGallery()
	cargo.setResponder(relocatedResponder(13))

	local out = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	-- Not one per group: the overlay is shared and takes its photos from
	-- whichever group was clicked. Two fixed-position overlays would buy nothing.
	eq(countOf(out, 'class="imageLightbox"'), 1, 'exactly one mount point')
	-- It must not wrap the grids: Vue replaces a mount element's contents, so the
	-- mount is an empty sibling that follows the location cards.
	has(out, '<div class="imageLightbox"></div>', 'mount is an empty sibling, not a wrapper')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — a hostile description cannot break the payload', function()
	-- Same threat as the grid battery, different blast radius: inside the JSON a
	-- bracket pair becomes a link and a quote pair becomes italics, and the
	-- gadget's JSON.parse then fails for the entire group rather than one cell.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Watubee'), rows = {
			{ File = 'File:W1.jpg', Park = 'Holiday World', Date = '2024-07-06',
			  DatePrecision = '1',
			  Description = "Lift [[hill]] {{tmpl}} a|b ''emph''",
			  Author = '[[User:ExampleOak|ExampleOak]]' },
			-- A second, innocent photo: one photo alone renders the prompt, and
			-- the payload under test only exists once there is a grid.
			{ File = 'File:W2.jpg', Park = 'Holiday World', Date = '2023-07-06',
			  DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Holiday World'), rows = { { PageName = 'Holiday World' } } },
	}))

	local out = ImageGallery.gallery(frameWith({ page = 'Watubee' }))
	local data = out:match('imagelightbox%-data[ "].-(%b{})') or ''
	hasNot(data, '[[', 'no link markup survives into the JSON')
	hasNot(data, '{{', 'no template markup either')
	hasNot(data, '|', 'no pipes')
	hasNot(data, "''", 'no italic markup')
	has(data, '"author":"ExampleOak"', 'author cleaned at the transport boundary')
	has(data, '"name":"W1.jpg"', 'namespace stripped for Special:FilePath')
	has(data, '"title":"File:W1.jpg"', 'full title kept for the File page link')
end)

--------------------------------------------------------------------------------
-- The lightbox gadget's structural contract, in both gallery shapes. It resolves
-- a clicked cell with cell.closest('.template-image-gallery__group') and then
-- reads '.imagelightbox-data' INSIDE that element. Dropping the group class
-- during the card redesign silently killed every gallery lightbox open (the
-- infobox kept working, since it reads its own page-level payload), so this
-- pins the nesting rather than merely the presence of the two classes.
battery('ImageGallery.gallery — every location wraps its own payload (gadget contract)', function()
	-- Several locations: the wrapper is the card.
	freshGallery()
	cargo.setResponder(relocatedResponder(2))
	local many = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	eq(countOf(many, 'template-image-gallery__group'), 2, 'one wrapper per location')
	-- Each wrapper must OPEN before the payload it owns: prove the payload is a
	-- descendant by matching from the group class through to its data div.
	local nested = 0
	for _ in many:gmatch('template%-image%-gallery__group.-imagelightbox%-data') do
		nested = nested + 1
	end
	eq(nested, 2, 'each location payload sits inside its own wrapper')

	-- One location: the wrapper is that location's card, same contract. Two
	-- photos, because one alone renders the prompt and there is then no grid for
	-- the gadget to resolve a click in.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Watubee'), rows = {
			{ File = 'File:W1.jpg', Park = 'Holiday World', Date = '2024-07-06',
			  DatePrecision = '1' },
			{ File = 'File:W2.jpg', Park = 'Holiday World', Date = '2023-07-06',
			  DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Holiday World'), rows = { { PageName = 'Holiday World' } } },
	}))
	local one = ImageGallery.gallery(frameWith({ page = 'Watubee' }))
	ok(one:find('template%-image%-gallery__group.-imagelightbox%-data') ~= nil,
		'the single-location card holds its payload too')
	ok(one:find('template%-image%-gallery__group.-template%-image%-gallery__cell') ~= nil,
		'and its cells, so closest() reaches it from a click')
end)

--------------------------------------------------------------------------------
-- The infobox threads the clean subject name in (via uploadSubject) and the
-- gallery reads it for its current-location card title. Each card also carries
-- its own "Upload a photo" button, which opens the in-place wizard defaulted to
-- that card's location.
battery('ImageGallery.gallery — threaded name + per-card upload button', function()
	freshGallery()
	-- The infobox runs first and stashes the display name for this page.
	ImageGallery.uploadSubject({ page = 'Cyclone', kind = 'coaster',
		name = 'The Cyclone', parkRaw = '[[Adventure Cove]]' })
	cargo.setResponder(relocatedResponder(2))

	local out = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	has(out, 'The Cyclone at [[Adventure Cove]]', 'current card uses the threaded name')
	hasNot(out, 'Photos of', 'no gallery heading at all any more')
	-- The former location has no as-of-then name in the mock, so it falls back to
	-- the threaded current name — still name-at-park, never the bare page title.
	has(out, 'The Cyclone at [[Pierpoint Park]]', 'former card falls back to the current name')

	-- One upload button per location card, each in its own card header.
	eq(countOf(out, 'Upload a photo'), 2, 'one upload button per location')
	eq(countOf(out, 'template-image-gallery__upload'), 2, 'each wrapped for the gadget')
	has(out, 'imageWizardDrop', 'buttons carry the in-place wizard hook')
	has(out, 'TI-Camera-plus.svg', 'and the camera icon')

	-- Each button nominates its own location, so an old photo added from the
	-- former-location card defaults to that stint rather than today's park.
	has(out, 'data-imagewizard-park="Adventure Cove"', 'current card nominates its park')
	has(out, 'data-imagewizard-park="Pierpoint Park"', 'former card nominates its own')

	-- The parks still have to be looked up, but the subject does not: a name
	-- already in hand is never asked about.
	for _, c in ipairs(cargo.calls) do
		if isNameQuery(c.tables) then
			hasNot(c.args.where or '', "'Cyclone'", 'a threaded name is not asked for again')
		end
	end
end)

--------------------------------------------------------------------------------
-- Nothing threads in production: the infobox and {{Image gallery}} are separate
-- {{#invoke:}}s, and module state does not survive the boundary between them.
-- So the name has to come back off Cargo, where the infobox stored it — and it
-- has to reach the empty-state prompt, which is the surface that addresses the
-- reader by name on exactly the pages with no photos to show.
battery('ImageGallery.gallery — the name comes back off Cargo, not the title', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = function(t) return isNameQuery(t) end, rows = {
			{ Page = 'Swing Time (Glüsing & Fuchs)',
			  N_coaster = '', N_ride = 'Swing Time', N_slide = '', N_park = '' },
		} },
	}))

	local out = ImageGallery.gallery(frameWith({ page = 'Swing Time (Glüsing & Fuchs)' }))
	has(out, 'No photos of Swing Time yet', 'the prompt names the subject, not the page')
	hasNot(out, 'No photos of Swing Time (Glüsing', 'the disambiguator never reaches the reader')
end)

--------------------------------------------------------------------------------
-- A park title is disambiguated as often as an attraction one, and the card
-- heading is a sentence: "Scenic Railway at Luna Park", with the link still
-- pointed at the page that holds the article.
battery('ImageGallery.gallery — the card names the park, and links the page', function()
	freshGallery()
	local PAGE = 'Scenic Railway (Luna Park Melbourne)'
	local PARK = 'Luna Park (Australia-Melbourne)'
	cargo.setResponder(responder({
		{ match = isAttractionQuery(PAGE), rows = {
			{ File = 'File:SR 01.jpg', Park = PARK, Date = '2019-01-01', DatePrecision = '1' },
			{ File = 'File:SR 02.jpg', Park = PARK, Date = '2018-01-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve(PARK), rows = { { PageName = PARK } } },
		{ match = function(t) return isNameQuery(t) end, rows = {
			{ Page = PAGE, N_coaster = 'Scenic Railway' },
			{ Page = PARK, N_park ='Luna Park' },
		} },
	}))

	local out = ImageGallery.gallery(frameWith({ page = PAGE }))
	has(out, 'Scenic Railway at [[' .. PARK .. '|Luna Park]]',
		'heading reads as a sentence, link still lands on the park page in one hop')
	-- The wizard files a photo against the park PAGE, so the button is untouched
	-- by any of this — the display name never becomes an identifier.
	has(out, 'data-imagewizard-park="' .. PARK .. '"', 'the upload button still names the page')

	-- Subject and park came back together: the card count must not be the query
	-- count, or a well-travelled ride would pay a query per stint.
	local nameQueries = 0
	for _, c in ipairs(cargo.calls) do
		if isNameQuery(c.tables) then nameQueries = nameQueries + 1 end
	end
	eq(nameQueries, 1, 'one lookup covers every name on the block')

	-- The infobox's sanitiser lets brackets and pipes reach Cargo, and this name
	-- is about to become the label half of a piped link.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery(PAGE), rows = {
			{ File = 'File:SR 01.jpg', Park = PARK, Date = '2019-01-01', DatePrecision = '1' },
			{ File = 'File:SR 02.jpg', Park = PARK, Date = '2018-01-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve(PARK), rows = { { PageName = PARK } } },
		{ match = function(t) return isNameQuery(t) end, rows = {
			{ Page = PAGE, N_coaster = 'Scenic Railway' },
			{ Page = PARK, N_park ='Luna]] Park|x' },
		} },
	}))
	out = ImageGallery.gallery(frameWith({ page = PAGE }))
	has(out, 'at [[' .. PARK .. '|Luna Park x]]', 'a hostile name is flattened, not obeyed')
end)

--------------------------------------------------------------------------------
-- A park Cargo holds no name for — plain text, a red link — keeps the plain
-- link it has always had rather than rendering a pipe to itself.
battery('ImageGallery.gallery — an unknown park keeps its bare link', function()
	freshGallery()
	cargo.setResponder(relocatedResponder(2))

	local out = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	has(out, 'Cyclone at [[Adventure Cove]]', 'no name, no pipe')
	hasNot(out, '[[Adventure Cove|', 'and certainly not piped to itself')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.displayNameFor — one read per page, whichever table holds it', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = function(t) return isNameQuery(t) end, rows = {
			{ Page = 'Alton Towers (Staffordshire)',
			  N_coaster = '', N_ride = '', N_slide = '', N_park = 'Alton Towers' },
		} },
	}))

	eq(ImageGallery.displayNameFor('Alton Towers (Staffordshire)'), 'Alton Towers',
		'a park page reads its name from Amusement_Parks')
	eq(ImageGallery.displayNameFor('Alton Towers (Staffordshire)'), 'Alton Towers',
		'and the answer is memoised')
	local nameQueries = 0
	for _, c in ipairs(cargo.calls) do
		if isNameQuery(c.tables) then nameQueries = nameQueries + 1 end
	end
	eq(nameQueries, 1, 'the second caller is served from the memo')

	-- A page Cargo has no row for at all — a preview, or a page saved seconds
	-- ago — keeps today's behaviour rather than rendering a blank.
	freshGallery()
	cargo.setResponder(responder({}))
	eq(ImageGallery.displayNameFor('Brand New Ride (Somewhere)'),
		'Brand New Ride (Somewhere)', 'no Cargo row falls back to the page title')
end)

--------------------------------------------------------------------------------
-- A former location that DOES carry an as-of-then name shows it rather than the
-- current name: "Flashback", not "Boomerang".
battery('ImageGallery.gallery — former location shows its as-of-then name', function()
	freshGallery()
	ImageGallery.uploadSubject({ page = 'Boomerang (X)', kind = 'coaster',
		name = 'Boomerang', parkRaw = '[[Six Flags St. Louis]]' })
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Boomerang (X)'), rows = {
			{ File = 'File:B1.jpg', Park = 'Six Flags St. Louis', Date = '2015-06-01',
			  DatePrecision = '1' },
			{ File = 'File:F1.jpg', Park = 'Six Flags Over Texas', Date = '2010-06-01',
			  DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			{ PageName = 'Boomerang (X)', Name = 'Flashback',
			  Park = '[[Six Flags Over Texas]]', Opened = '1989-03-18',
			  Closed = '2012-09-03' },
		} },
		{ match = isResolve('Six Flags St. Louis'), rows = { { PageName = 'Six Flags St. Louis' } } },
		{ match = isResolve('Six Flags Over Texas'), rows = { { PageName = 'Six Flags Over Texas' } } },
	}))

	local out = ImageGallery.gallery(frameWith({ page = 'Boomerang (X)' }))
	has(out, 'Boomerang at [[Six Flags St. Louis]]', 'current card: current name')
	has(out, 'Flashback at [[Six Flags Over Texas]]', 'former card: the name it bore there')
	hasNot(out, 'Boomerang at [[Six Flags Over Texas]]', 'former card does not use the current name')
end)

--------------------------------------------------------------------------------
-- Travelling spells.
--
-- A photo names the spell of the subject it belongs to by the park it was taken
-- at OR by the showman running the ride — never both — and on an old travelling
-- ride very often by neither. Three cases, and they have to stay apart: keying
-- only on park collapses all three into one pile that then reports itself as the
-- subject's CURRENT location.
--------------------------------------------------------------------------------

battery('ImageGallery.imagesFor — Euro-Star: unplaced photos are their own group, not "current"', function()
	-- The live shape. Euro-Star toured Germany 1995–2007 for an owner the wiki
	-- has never named, stood at Gorky Park 2008–2011, and has been at Anapa Park
	-- Jungle since 2019. The Oktoberfest photos carry no park and no operator;
	-- the Gorky ones carry their park; nothing has been shot at Anapa.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Euro-Star'), rows = {
			-- Deliberately the NEWEST rows, so the banding has to beat date order.
			{ File = 'File:Euro-Star (Oktoberfest 2007) 1.jpg', Park = '', Operator = '',
			  Date = '2007-10-07', DatePrecision = '1' },
			{ File = 'File:Euro-Star (Oktoberfest 2006) 1.jpg', Park = '', Operator = '',
			  Date = '2006-09-22', DatePrecision = '1' },
			{ File = 'File:Gorky Park (Moscow) Euro Star 1.jpg', Park = 'Gorky Park (Moscow)',
			  Date = '2006-05-24', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			{ PageName = 'Euro-Star', Park = '[[Gorky Park (Moscow)|Gorky Park]]',
			  Location = 'Moscow, Moscow, Russia', Opened = '2008-01-01',
			  Closed = '2011-01-01', Ordering = '1' },
			-- Neither park nor operator: the spell exists, but nothing a photo
			-- could carry would name it.
			{ PageName = 'Euro-Star', Park = '', Owner = '', Location = 'Travelling',
			  Opened = '1995-07-20', Closed = '2007-01-01', Ordering = '2' },
		} },
		{ match = isResolve('Gorky Park (Moscow)'), rows = { { PageName = 'Gorky Park (Moscow)' } } },
	}))

	local r = ImageGallery.imagesFor('Euro-Star')
	eq(r.total, 3, 'every photo gathered')
	eq(#r.groups, 2, 'the spell we can place and the pile we cannot, kept apart')
	eq(r.groups[1].park, 'Gorky Park (Moscow)', 'the placed spell leads')
	eq(r.groups[1].present, false, 'Gorky is a spell the ride has left')
	eq(r.groups[2].unknown, true, 'no park and no operator -> unplaced')
	eq(r.groups[2].present, false,
		'unplaced is NOT current -- six Oktoberfest photos read as a Russian park')
	eq(r.groups[2].park, nil, 'and no park is invented for it to be current at')
	eq(r.lead.file, 'File:Gorky Park (Moscow) Euro Star 1.jpg',
		'the lead is a photo we can place, though an unplaced one is newer')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — a named showman is a spell of its own', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Euro Coaster'), rows = {
			{ File = 'File:EC now.jpg', Park = 'Freizeitpark X',
			  Date = '2020-01-01', DatePrecision = '1' },
			{ File = 'File:EC 2012.jpg', Park = '', Operator = 'Buwalda',
			  Date = '2012-05-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			-- Stored wikilinked, as 70-odd live stints are, while Images stores the
			-- same showman plain. The two only meet once the markup is off.
			{ PageName = 'Euro Coaster', Park = '', Owner = '[[Buwalda]]',
			  Location = 'Travelling', Opened = '2008-01-01', Closed = '2015-01-01',
			  Ordering = '1' },
		} },
		{ match = isResolve('Freizeitpark X'), rows = { { PageName = 'Freizeitpark X' } } },
	}))

	local r = ImageGallery.imagesFor('Euro Coaster')
	eq(#r.groups, 2, 'the park and the tour are two spells')
	eq(r.groups[1].present, true, 'the park is where it stands now')
	eq(r.groups[2].operator, 'Buwalda', 'the tour is keyed on the showman, unwrapped')
	eq(r.groups[2].park, nil, 'and carries no park to be linked as a venue')
	eq(r.groups[2].present, false, 'the tour is a spell it has left')
	eq(r.groups[2].unknown, false, 'a named showman is placed, not unplaced')
	eq(r.groups[2].closed, '2015-01-01', 'era dates carried from the stint')
	eq(r.lead.file, 'File:EC now.jpg', 'the current spell still leads')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.imagesFor — the older convention: a showman written into park=', function()
	-- Before |operator= existed, a travelling stint put the showman straight into
	-- park= as unlinked text with |location=Travelling beside it. Both conventions
	-- have to reach the same key, and neither may render him as a venue.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Speed Buzz'), rows = {
			{ File = 'File:SB 2009.jpg', Park = 'John Wheatley',
			  Date = '2009-06-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			{ PageName = 'Speed Buzz', Park = 'John Wheatley', Location = 'Travelling',
			  Opened = '2005-01-01', Closed = '2011-01-01', Ordering = '1' },
		} },
		{ match = isResolve('John Wheatley'), rows = { { PageName = 'John Wheatley' } } },
	}))

	local r = ImageGallery.imagesFor('Speed Buzz')
	eq(#r.groups, 1, 'one spell, however it was written down')
	eq(r.groups[1].operator, 'John Wheatley', 'read as the showman he is')
	eq(r.groups[1].park, nil, 'not as a park, however park-shaped the column was')
	eq(r.groups[1].present, false, 'and it is a spell the ride has left')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — "with" the showman; the unplaced card says so', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Euro-Star'), rows = {
			{ File = 'File:ES ok1.jpg', Date = '2007-10-07', DatePrecision = '1' },
			{ File = 'File:ES ok2.jpg', Date = '2006-09-22', DatePrecision = '1' },
			{ File = 'File:ES ob.jpg', Operator = 'Oscar Bruch',
			  Date = '2005-01-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			{ PageName = 'Euro-Star', Park = '', Owner = '[[Oscar Bruch]]',
			  Location = 'Travelling', Opened = '1995-07-20', Closed = '2007-01-01',
			  Ordering = '1' },
		} },
	}))

	local out = ImageGallery.gallery(frameWith({ page = 'Euro-Star' }))
	has(out, 'Euro-Star with Oscar Bruch', 'the showman card reads "with", not "at"')
	hasNot(out, 'with [[Oscar Bruch',
		'and does not link him -- Images.Operator is a String, not a Page')
	has(out, 'location not recorded', 'the unplaced card says what it does not know')
	has(out, 'era--unknown', 'and takes its own modifier, not --former')
	hasNot(out, 'era--current', 'nothing here claims to be the current location')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — the per-card upload button carries the spell, not just a park', function()
	-- Every travelling spell has an empty park, so park alone cannot tell one
	-- showman's era from another's: the in-place picker would preselect whichever
	-- park-less stint it listed first.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Two Tours'), rows = {
			{ File = 'File:TT a.jpg', Operator = 'Alex Crow',
			  Date = '2015-01-01', DatePrecision = '1' },
			{ File = 'File:TT b.jpg', Operator = 'Mitchell Wilmot',
			  Date = '2005-01-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			{ PageName = 'Two Tours', Park = '', Owner = 'Mitchell Wilmot',
			  Location = 'Travelling', Ordering = '1' },
		} },
	}))

	local out = ImageGallery.gallery(frameWith({ page = 'Two Tours' }))
	has(out, 'data-imagewizard-operator="Alex Crow"', 'the current tour names its showman')
	has(out, 'data-imagewizard-operator="Mitchell Wilmot"', 'the former tour names its own')
	has(out, 'data-imagewizard-park=""', 'a travelling spell still says it has no park')
end)

--------------------------------------------------------------------------------
-- Surfaces 1 + 2: the infobox image slot.  infoboxSlot returns data only —
-- Module:Infobox renders it. These prove the domain rules; the typed→base
-- render wiring is proven in Infobox-harness/harness/drive_imageslot.lua.
--------------------------------------------------------------------------------

battery('ImageGallery.infoboxSlot — one photo: current-park lead, no chip', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Watubee'), rows = {
			{ File = 'File:Watubee 01.png', Park = 'Holiday World',
			  Date = '2024-07-06', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Holiday World'), rows = { { PageName = 'Holiday World' } } },
	}))
	local slot = ImageGallery.infoboxSlot('Watubee')
	eq(slot.leadFile, 'File:Watubee 01.png', 'the current-park photo is the auto-lead')
	eq(slot.chip, nil, 'one photo -> no chip')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.infoboxSlot — two+ photos: chip counts the total', function()
	freshGallery()
	cargo.setResponder(relocatedResponder(13))   -- 13 current + 1 former = 14
	local slot = ImageGallery.infoboxSlot('Cyclone')
	eq(slot.leadFile, 'File:Cyclone AC 01.jpg', 'newest current-park photo leads')
	eq(slot.total, 14, 'total exposed so the caller can gate the lightbox trigger')
	ok(slot.chip ~= nil, 'chip present at two or more')
	eq(slot.chip.text, '14 photos', 'the total, not total-minus-lead')
	eq(slot.chip.count, 14, 'count carried for callers')
	eq(slot.chip.class, 'imageLightboxAll', 'hooks the whole-subject lightbox trigger')
	has(slot.chip.title, 'View all 14 photos', 'accessible title')
end)

-- |image= still naming a file that has since moved. Reef's |image=Cyclone (The
-- Wave Coventry).jpg redirects to its one documented photo, and read "2 photos".
local function movedFileResponder(photos, moved)
	local base = responder({
		{ match = isAttractionQuery('Reef'), rows = photos },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('The Wave Coventry'), rows = { { PageName = 'The Wave Coventry' } } },
		{ match = function(t, f) return t == 'Images=I' and (f or ''):find('File', 1, true) ~= nil end,
			rows = function(_, _, args)
				for _, row in ipairs(photos) do
					if (args.where or ''):find(row.File, 1, true) then return { row } end
				end
				return {}
			end },
	})
	local asked = {}
	cargo.setResponder(function(tables, fields, args)
		if tables == '_pageData' and (args.where or ''):find('_pageNamespace = 6', 1, true) then
			asked[#asked + 1] = args.where
			local out = {}
			for from, to in pairs(moved) do
				-- The collation folds accents, so an answer can name another title.
				if (args.where or ''):find('"' .. from .. '"', 1, true) then
					out[#out + 1] = { PageTitle = from, Target = 'File:' .. to }
				end
			end
			return out
		end
		return base(tables, fields, args)
	end)
	return asked
end

local REEF_PHOTO = { File = 'File:Cyclone & The Reef 2020 01.jpg', Park = 'The Wave Coventry',
	Date = '2020-01-14', DatePrecision = '1' }

battery('ImageGallery.infoboxSlot — a moved |image= is the photo it moved to, not a second one', function()
	freshGallery()
	movedFileResponder({ REEF_PHOTO }, { ['Cyclone Old.jpg'] = 'Cyclone & The Reef 2020 01.jpg' })
	local slot = ImageGallery.infoboxSlot('Reef', 'Cyclone Old.jpg')
	eq(slot.setTotal, 1, 'one photo, however it is named')
	eq(slot.chip, nil, 'no chip for one photo')
	eq(slot.manualTitle, 'File:Cyclone & The Reef 2020 01.jpg', 'the title the set lists it under')

	local payload = ImageGallery.subjectPayload('Reef', 'Cyclone Old.jpg')
	hasNot(payload, 'Cyclone Old', 'the old name is not a photo in the lightbox')
	has(payload, 'Cyclone &amp; The Reef 2020 01.jpg', 'the real one is')
end)

battery('ImageGallery.infoboxSlot — a moved |image= outside the set adopts under its real title', function()
	freshGallery()
	movedFileResponder({ REEF_PHOTO, { File = 'File:Elsewhere New.jpg', Park = 'The Wave Coventry', Date = '2019-01-01', DatePrecision = '1' } },
		{ ['Elsewhere Old.jpg'] = 'Elsewhere New.jpg' })
	local result = { groups = { { rows = { { file = REEF_PHOTO.File } } } } }
	eq(require('Module:ImageGallery/data').adoptedTitle(result, 'Elsewhere Old.jpg'), 'File:Elsewhere New.jpg',
		'adopted as the moved file, so its Images row credits it')
end)

battery('ImageGallery.infoboxSlot — a hand-set file that never moved still adopts', function()
	freshGallery()
	movedFileResponder({ REEF_PHOTO }, {})
	local slot = ImageGallery.infoboxSlot('Reef', 'A Ride Nearby.jpg')
	eq(slot.setTotal, 2, 'the documented photo plus the adopted one')
	eq(slot.chip.text, '2 photos', 'and the chip counts both')
	eq(slot.manualTitle, 'File:A Ride Nearby.jpg', 'under its own title')
end)

battery('ImageGallery.infoboxSlot — the redirect check only runs when the title misses', function()
	freshGallery()
	local asked = movedFileResponder({ REEF_PHOTO }, {})
	local slot = ImageGallery.infoboxSlot('Reef', 'Cyclone & The Reef 2020 01.jpg')
	eq(slot.setTotal, 1, 'an exact match is the same photo')
	eq(#asked, 0, 'and costs no query')

	freshGallery()
	asked = movedFileResponder({ REEF_PHOTO }, {})
	ImageGallery.infoboxSlot('Reef', 'A Ride Nearby.jpg')
	ImageGallery.subjectPayload('Reef', 'A Ride Nearby.jpg')
	eq(#asked, 1, 'the slot and the payload share one lookup')

	freshGallery()
	asked = movedFileResponder({}, {})
	eq(ImageGallery.infoboxSlot('Reef', 'A Ride Nearby.jpg').manualTitle, nil, 'no photos, nothing to open')
	eq(#asked, 0, 'and no lookup')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.infoboxSlot — a relocated ride leads with its last home', function()
	-- Every photo is at the ride's past location; nothing at a current park. An
	-- old photo of the right ride beats a placeholder, so the slot falls back to
	-- the newest shot at the park it left rather than showing nothing.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Titan (Walygator Sud-Ouest)'), rows = {
			{ File = 'File:Speed 01.jpg', Park = 'Oakwood Theme Park',
			  Date = '2019-06-01', DatePrecision = '1' },
			{ File = 'File:Speed 02.jpg', Park = 'Oakwood Theme Park',
			  Date = '2018-06-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			{ PageName = 'Titan (Walygator Sud-Ouest)', Park = '[[Oakwood Theme Park]]',
			  Opened = '2006', Closed = '2019', Ordering = '1' },
		} },
		{ match = isResolve('Oakwood Theme Park'),
		  rows = { { PageName = 'Oakwood Theme Park' } } },
	}))
	local slot = ImageGallery.infoboxSlot('Titan (Walygator Sud-Ouest)')
	eq(slot.leadFile, 'File:Speed 01.jpg', 'newest former-park photo leads')
	ok(slot.chip ~= nil, 'and the historical photos are still advertised')
	eq(slot.chip.text, '2 photos', 'chip counts them')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.infoboxSlot — the cascade walks back through Ordering', function()
	-- Three stints, none of them current, and the newest UPLOAD is from the
	-- oldest stint. Ordering decides, not the photo date: the ride's most
	-- recently left park (Ordering 1) leads.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Wanderer'), rows = {
			{ File = 'File:Wanderer at first park.jpg', Park = 'First Park',
			  Date = '2024-06-01', DatePrecision = '1' },
			{ File = 'File:Wanderer at second park.jpg', Park = 'Second Park',
			  Date = '2015-06-01', DatePrecision = '1' },
			{ File = 'File:Wanderer at last park 2012.jpg', Park = 'Last Park',
			  Date = '2012-06-01', DatePrecision = '1' },
			{ File = 'File:Wanderer at last park 2011.jpg', Park = 'Last Park',
			  Date = '2011-06-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			{ PageName = 'Wanderer', Park = '[[Last Park]]',   Ordering = '1' },
			{ PageName = 'Wanderer', Park = '[[Second Park]]', Ordering = '2' },
			{ PageName = 'Wanderer', Park = '[[First Park]]',  Ordering = '3' },
		} },
		{ match = isResolve('Last Park'),   rows = { { PageName = 'Last Park' } } },
		{ match = isResolve('Second Park'), rows = { { PageName = 'Second Park' } } },
		{ match = isResolve('First Park'),  rows = { { PageName = 'First Park' } } },
	}))
	local slot = ImageGallery.infoboxSlot('Wanderer')
	eq(slot.leadFile, 'File:Wanderer at last park 2012.jpg',
		'Ordering 1 wins, newest photo within it')

	local result = ImageGallery.imagesFor('Wanderer')
	eq(result.groups[1].park, 'Last Park',   'gallery groups follow the same cascade')
	eq(result.groups[2].park, 'Second Park', 'then the stint before it')
	eq(result.groups[3].park, 'First Park',  'then the one before that')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.infoboxSlot — a current park still outranks every stint', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Homebody'), rows = {
			{ File = 'File:Homebody former.jpg', Park = 'Old Park',
			  Date = '2024-06-01', DatePrecision = '1' },
			{ File = 'File:Homebody current.jpg', Park = 'New Park',
			  Date = '2001-06-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			{ PageName = 'Homebody', Park = '[[Old Park]]', Ordering = '1' },
		} },
		{ match = isResolve('Old Park'), rows = { { PageName = 'Old Park' } } },
		{ match = isResolve('New Park'), rows = { { PageName = 'New Park' } } },
	}))
	local slot = ImageGallery.infoboxSlot('Homebody')
	eq(slot.leadFile, 'File:Homebody current.jpg',
		'the current park leads even when its photo is much older')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.infoboxSlot — no photos: nothing to show', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Photoless'),
		  rows = { { File = '', Park = '', Date = '' } } },
		{ match = isPastQuery, rows = {} },
	}))
	local slot = ImageGallery.infoboxSlot('Photoless')
	eq(slot.leadFile, nil, 'no lead')
	eq(slot.chip, nil, 'no chip')
	eq(slot.total, 0, 'zero total -> caller renders no lightbox trigger either')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.infoboxSlot — the read is shared, the render claim is not', function()
	-- The infobox expands before the gallery. It must consume the same memoised
	-- gather WITHOUT taking the render claim, or the gallery lower down the page
	-- would render nothing.
	freshGallery()
	cargo.setResponder(relocatedResponder(2))
	ImageGallery.infoboxSlot('Cyclone')
	local callsAfterSlot = #cargo.calls
	local out = ImageGallery.gallery(frameWith({ page = 'Cyclone' }))
	has(out, 'template-image-gallery__card', 'gallery still renders after the infobox read')
	-- The name lookup is the one read the gallery adds: the infobox never needs
	-- it (it holds the name already) and it does not survive the invoke that
	-- would have handed it over, so the gallery asks Cargo for it once.
	local extra = {}
	for i = callsAfterSlot + 1, #cargo.calls do extra[#extra + 1] = cargo.calls[i] end
	eq(#extra, 1, 'one added query, not a second gather')
	ok(isNameQuery(extra[1] and extra[1].tables), 'and it is the name lookup')
end)

--------------------------------------------------------------------------------
-- The whole-subject payload that makes the infobox chip + lead trigger work
-- with no {{Image gallery}} on the page.
--------------------------------------------------------------------------------

battery('ImageGallery.subjectPayload — sections + photos, page-wide', function()
	freshGallery()
	cargo.setResponder(relocatedResponder(2))   -- current park (2) + former (1)
	local out = ImageGallery.subjectPayload('Cyclone')
	has(out, 'class="imagelightbox-subject ', 'its own class, not the per-group one')
	hasNot(out, 'imagelightbox-data"', 'not the per-group payload')
	has(out, '"subject":"Cyclone"', 'names the subject')
	has(out, '"sections":', 'page-wide, sectioned by park')
	has(out, '"park":"Adventure Cove"', 'current park section')
	has(out, '"park":"Pierpoint Park"', 'former park section')
	has(out, '"title":"File:Cyclone AC 01.jpg"', 'carries the photos')
	has(out, 'display:none', 'hidden — data only')
end)

--------------------------------------------------------------------------------
-- A Description may hold rendered HTML: {{Information |description=}} takes a
-- template, and a licence card expands to nested divs. Unstripped and truncated
-- mid-tag, those divs were parsed as real elements that never closed, and every
-- element after the payload became a child of a display:none div — the article
-- vanished. Two defences, tested together: plainText strips the tags, and
-- escapePayload leaves nothing the parser can read as markup either way.
battery('ImageGallery.subjectPayload — a description carrying HTML cannot break out', function()
	freshGallery()
	local card = '<div class="card-container"> <div class="card-row"> '
		.. '<div class="card" style=""> <div class="card-top">'
		.. '<div class="license-body"><div class="license-image"> '
		.. 'File:Commons logo.png 40px link= </div> <div class="license-text">'
		.. 'This file was taken from Wikimedia Commons. Link: '
		.. 'https://commons.wikimedia.org/wiki/File:Aldeia.jpg.</div>'
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Kilimanjaro'), rows = {
			{ File = 'File:Kilimanjaro.jpg', Park = 'Aldeia das Aguas',
			  Date = '2020-06-23', DatePrecision = '1', Description = card },
		} },
		{ match = isResolve('Aldeia das Aguas'),
		  rows = { { PageName = 'Aldeia das Aguas' } } },
	}))
	local out = ImageGallery.subjectPayload('Kilimanjaro')
	local body = out:match('^<div[^>]*>(.*)</div>$') or out
	hasNot(body, '<', 'nothing the parser can open a tag with')
	hasNot(body, 'class="card', 'the card markup is gone, not merely escaped')
	has(out, 'This file was taken from Wikimedia Commons',
		'the words survive — only the markup is stripped')
	has(out, '"title":"File:Kilimanjaro.jpg"', 'the photo is still carried')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.subjectPayload — emitted once per page', function()
	freshGallery()
	cargo.setResponder(relocatedResponder(2))
	local first = ImageGallery.subjectPayload('Cyclone')
	local second = ImageGallery.subjectPayload('Cyclone')
	ok(first ~= '', 'first infobox emits it')
	eq(second, '', 'a second infobox on the same page does not repeat it')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.subjectPayload — nothing to emit when there are no photos', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Photoless'),
		  rows = { { File = '', Park = '', Date = '' } } },
		{ match = isPastQuery, rows = {} },
	}))
	eq(ImageGallery.subjectPayload('Photoless'), '', 'no photos -> no payload')
end)

--------------------------------------------------------------------------------
-- The manually-set infobox image, adopted into the lightbox set.
--
-- Live case: PortAventura Park leads with a photo of Dragon Khan, which is
-- documented against the coaster (Type = Roller coaster) and so is NOT in the
-- park's own set — the park has exactly one establishing shot. Before adoption
-- the chip never appeared (1 < 2) and clicking Dragon Khan popped up the park
-- photo, because the gadget could not find the displayed file in the set.
--------------------------------------------------------------------------------

-- The single-file lookup that fetches an adopted photo's credit. Images alone,
-- no join, so it cannot be confused with either gather.
local function isFileQuery(title)
	return function(t, _, args)
		return t == 'Images=I'
			and (((args or {}).where or '')
				:find('I._pageName = "' .. title .. '"', 1, true) ~= nil)
	end
end

local DRAGON_KHAN = 'File:Dragon Khan skyline from PortAventura Park.jpg'
local PARK_SHOT   = 'File:Photo of Port Aventura resort from a train.jpg'

--- PortAventura Park as the wiki holds it, plus the Dragon Khan row the adoption
--- reaches for. A park page finds nothing under the attraction probe and falls
--- through to the park one, so both are answered.
local function portAventuraResponder()
	return responder({
		{ match = isAttractionQuery('PortAventura Park'), rows = {} },
		{ match = isParkImagesQuery('PortAventura Park'), rows = {
			{ File = PARK_SHOT, Park = 'PortAventura Park', Type = 'Park',
			  Date = '2024-10-21', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('PortAventura Park'),
		  rows = { { PageName = 'PortAventura Park' } } },
		{ match = isFileQuery(DRAGON_KHAN), rows = {
			{ File = DRAGON_KHAN, Park = 'PortAventura Park', Type = 'Roller coaster',
			  Date = '2025-05-16', DatePrecision = '1',
			  Author = '[[User:ExampleOak|ExampleOak]]',
			  Description = 'Dragon Khan skyline from PortAventura Park' },
		} },
	})
end

battery('ImageGallery.fileTitle — one spelling for the trigger and the payload', function()
	local ft = ImageGallery.fileTitle
	eq(ft('Dragon Khan skyline.jpg'), 'File:Dragon Khan skyline.jpg',
		'a bare manual param gains the namespace')
	eq(ft('File:Dragon Khan skyline.jpg'), 'File:Dragon Khan skyline.jpg',
		'a value that already carries it is left alone')
	eq(ft('file:Dragon_Khan_skyline.jpg'), 'File:Dragon Khan skyline.jpg',
		'underscores and a lowercase namespace normalise')
	eq(ft('dragon khan skyline.jpg'), 'File:Dragon khan skyline.jpg',
		'only the first letter is case-folded, as MediaWiki does it')
	eq(ft('[[:File:Dragon Khan skyline.jpg]]'), 'File:Dragon Khan skyline.jpg',
		'a wikilinked value unwraps')
	eq(ft(nil), nil, 'no image')
	eq(ft('   '), nil, 'an empty param is no image')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.infoboxSlot — a park leading with a ride photo gets a chip', function()
	freshGallery()
	cargo.setResponder(portAventuraResponder())
	local slot = ImageGallery.infoboxSlot('PortAventura Park',
		'Dragon Khan skyline from PortAventura Park.jpg')
	eq(slot.total, 1, 'one documented photo of the park itself')
	eq(slot.setTotal, 2, 'the hand-set ride photo joins the set')
	ok(slot.chip ~= nil, 'so there is now something to advertise')
	eq(slot.chip.text, '2 photos', 'and the chip counts what the overlay will hold')
	eq(slot.chip.count, 2, 'count agrees')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.infoboxSlot — a documented manual image is not double-counted', function()
	-- The ordinary ride page: |image= names one of the subject's own photos, so
	-- there is nothing to adopt and the count is unchanged.
	freshGallery()
	cargo.setResponder(relocatedResponder(13))   -- 13 current + 1 former = 14
	local slot = ImageGallery.infoboxSlot('Cyclone', 'Cyclone AC 01.jpg')
	eq(slot.total, 14, 'documented total')
	eq(slot.setTotal, 14, 'already in the set — no adoption')
	eq(slot.chip.text, '14 photos', 'chip unchanged')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.infoboxSlot — a lone hand-set image invents no chip', function()
	-- Nothing documented means no lightbox at all (the caller gates on total),
	-- so a chip reading "1 photo" would be advertising a set that never opens.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Photoless'),
		  rows = { { File = '', Park = '', Date = '' } } },
		{ match = isPastQuery, rows = {} },
	}))
	local slot = ImageGallery.infoboxSlot('Photoless', 'Some manual photo.jpg')
	eq(slot.total, 0, 'nothing documented')
	eq(slot.setTotal, 0, 'and nothing to adopt it into')
	eq(slot.chip, nil, 'no chip')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.subjectPayload — the adopted image leads the set', function()
	freshGallery()
	cargo.setResponder(portAventuraResponder())
	local out = ImageGallery.subjectPayload('PortAventura Park',
		'Dragon Khan skyline from PortAventura Park.jpg')
	has(out, '"title":"' .. DRAGON_KHAN .. '"', 'the displayed photo is in the set')
	has(out, '"title":"' .. PARK_SHOT .. '"', 'alongside the park\'s own')
	ok(out:find(DRAGON_KHAN, 1, true) < out:find(PARK_SHOT, 1, true),
		'and it comes first, so the lead trigger opens on itself at index 0')
	has(out, '"park":"PortAventura Park"', 'one section — the park')
	has(out, '"author":"ExampleOak"', 'credited from its own Images row')
	has(out, '"caption":"Dragon Khan skyline from PortAventura Park"',
		'and described, as the ride\'s own gallery would show it')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.subjectPayload — an undocumented manual image still adopts', function()
	-- A file with no Images row at all. It arrives with nothing but its title,
	-- which is still better than the overlay opening on a different photo.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('PortAventura Park'), rows = {} },
		{ match = isParkImagesQuery('PortAventura Park'), rows = {
			{ File = PARK_SHOT, Park = 'PortAventura Park', Type = 'Park',
			  Date = '2024-10-21', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('PortAventura Park'),
		  rows = { { PageName = 'PortAventura Park' } } },
	}))
	local out = ImageGallery.subjectPayload('PortAventura Park', 'Undocumented shot.jpg')
	has(out, '"title":"File:Undocumented shot.jpg"', 'adopted on its title alone')
	ok(out:find('File:Undocumented shot.jpg', 1, true) < out:find(PARK_SHOT, 1, true),
		'still leads the set')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.subjectPayload — nothing to adopt costs no query', function()
	freshGallery()
	cargo.setResponder(relocatedResponder(2))
	ImageGallery.subjectPayload('Cyclone', 'Cyclone AC 01.jpg')
	for _, c in ipairs(cargo.calls) do
		ok(not isFileQuery('File:Cyclone AC 01.jpg')(c.tables, c.fields, c.args),
			'a manual image already in the set is never looked up')
	end
end)

--------------------------------------------------------------------------------
-- Phase 5, in-place: what a photo dropped on this page depicts. Proves the
-- payload the image wizard reads to skip its Subject stage; the render wiring
-- (which slot shows a prompt at all) is proven in the Infobox harness.
--------------------------------------------------------------------------------

battery('ImageGallery.uploadSubject — a ride: the page is the ride, the param is the park', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isResolve('Alton Towers'), rows = { { PageName = 'Alton Towers' } } },
	}))
	local out = ImageGallery.uploadSubject({
		page = 'Nemesis (Alton Towers)', kind = 'coaster',
		name = 'Nemesis', parkRaw = '[[Alton Towers]]',
	})
	has(out, 'class="imagewizard-subject ', 'its own class, not the lightbox payload')
	has(out, 'display:none', 'hidden — data only')
	has(out, '"page":"Nemesis (Alton Towers)"', 'names the page for the purge/reload')
	has(out, '"label":"Nemesis"', 'display name carried for the "not this?" escape')
	has(out, '"type":"coaster"', 'the infobox IS the classification — no Cargo lookup')
	-- Fragment-matched rather than whole-string: JSON key order is the encoder's
	-- business, and the harness's is not the wiki's.
	local rides = out:match('"rides":%[(%b{})') or ''
	has(rides, '"page":"Nemesis (Alton Towers)"', 'the ride is the page itself')
	has(rides, '"name":"Nemesis"', 'titled by its display name, as the picker would have')
	local park = out:match('"park":(%b{})') or ''
	has(park, '"page":"Alton Towers"', 'wikilink unwrapped to a page title')
	has(park, '"name":"Alton Towers"', 'named by it too')
	hasNot(out, '"parkNone":true', 'a ride with a park is not park-less')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.uploadSubject — the park param is resolved through redirects', function()
	-- Same trap the gather has: an article may name the park by an old title.
	-- The wizard would have stored the picker's canonical page, so this must too.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isResolve('Adlabs Imagica'), rows = { { PageName = 'Imagicaa' } } },
	}))
	local out = ImageGallery.uploadSubject({
		page = 'Nitro (Imagicaa)', kind = 'coaster',
		name = 'Nitro', parkRaw = '[[Adlabs Imagica]]',
	})
	has(out:match('"park":(%b{})') or '', '"page":"Imagicaa"', 'redirect followed')
	hasNot(out, 'Adlabs', 'the old title is not what gets filed')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.uploadSubject — a ride that never moved carries no location list', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isResolve('Alton Towers'), rows = { { PageName = 'Alton Towers' } } },
		{ match = isPastQuery, rows = {} },
	}))
	local out = ImageGallery.uploadSubject({
		page = 'Nemesis (Alton Towers)', kind = 'coaster',
		name = 'Nemesis', parkRaw = '[[Alton Towers]]',
	})
	hasNot(out, '"locations"', 'no past locations -> no picker, no list emitted')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.uploadSubject — a relocated ride lists current + former parks', function()
	-- The load-bearing case: an old photo must be filable against the park the
	-- ride was AT, not today's. Current leads (the default); a former stint
	-- follows with its year span AND the name the ride bore then ("Speed: No
	-- Limits"), which drives the FILE TITLE. The ride PAGE is untouched in every
	-- location — the attraction edge links the current article, redirect-free.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isResolve('Walygator Sud-Ouest'), rows = { { PageName = 'Walygator Sud-Ouest' } } },
		{ match = isPastQuery, rows = {
			{ PageName = 'Titan (Walygator Sud-Ouest)', Name = 'Speed: No Limits',
			  Park = '[[Oakwood Theme Park]]',
			  Opened = '2006-04-13', Closed = '2024-01-01',
			  Opened__precision = '1', Closed__precision = '3' },
		} },
		{ match = isResolve('Oakwood Theme Park'), rows = { { PageName = 'Oakwood Theme Park' } } },
	}))
	local out = ImageGallery.uploadSubject({
		page = 'Titan (Walygator Sud-Ouest)', kind = 'coaster',
		name = 'Titan', parkRaw = '[[Walygator Sud-Ouest]]',
	})
	local locs = out:match('"locations":(%b[])') or ''
	has(locs, '"present":true', 'the current location is in the list')
	has(locs, '"page":"Walygator Sud-Ouest"', 'and carries the current park')
	has(locs, '"page":"Oakwood Theme Park"', 'the former park is offered too')
	has(locs, '"era":"2006–2024"', 'with its year span, for the picker label')
	-- Current must come first: it is the default and the common answer.
	local curAt = locs:find('Walygator', 1, true)
	local oakAt = locs:find('Oakwood', 1, true)
	ok(curAt and oakAt and curAt < oakAt, 'current location leads the list')
	-- Each location carries the ride's name AS OF THEN — current entry the current
	-- name, the former entry its old name — for the file title.
	has(locs, '"rideName":"Speed: No Limits"', 'the former stint carries its era name')
	has(locs, '"rideName":"Titan"', 'the current entry carries the current name')
	-- The subject default is still the CURRENT park and the CURRENT name; the
	-- ride PAGE is the current article in every case (redirect-free edge).
	local subj = out:match('"subject":(%b{})') or ''
	has(subj, '"page":"Walygator Sud-Ouest"',
		'the preset park is the current one; the picker re-points it on demand')
	has(subj, '"page":"Titan (Walygator Sud-Ouest)"', 'the attraction edge is the current page')
	has(subj, '"name":"Titan"', 'and the preset name is the current one')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.uploadSubject — a travelling ride can still file against a former park', function()
	-- No current park (parkNone), but two former stints. The current location is
	-- a valid answer too — "no specific park, travelling now" — so it still leads.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isPastQuery, rows = {
			{ PageName = 'Zyklon (showman)', Park = '[[Older Fair]]', Opened = '1990', Closed = '1999' },
			{ PageName = 'Zyklon (showman)', Park = '[[Newer Fair]]', Opened = '2001', Closed = '2010' },
		} },
		{ match = isResolve('Older Fair'), rows = { { PageName = 'Older Fair' } } },
		{ match = isResolve('Newer Fair'), rows = { { PageName = 'Newer Fair' } } },
	}))
	local out = ImageGallery.uploadSubject({
		page = 'Zyklon (showman)', kind = 'coaster', name = 'Zyklon',
		-- no park param at all -> parkNone (a genuinely park-less travelling ride)
		parkRaw = nil,
	})
	local locs = out:match('"locations":(%b[])') or ''
	has(locs, '"parkNone":true', 'the travelling "now" is a selectable no-park answer')
	has(locs, '"page":"Newer Fair"', 'both former stints listed')
	has(locs, '"page":"Older Fair"', 'both former stints listed')
	-- Newest stint first among formers.
	local newAt = locs:find('Newer Fair', 1, true)
	local oldAt = locs:find('Older Fair', 1, true)
	ok(newAt and oldAt and newAt < oldAt, 'most-recently-opened former stint leads the formers')
	-- These stints have no recorded Name, so the ride name falls back to the
	-- primary — never blank, so the title always has something to read.
	has(locs, '"rideName":"Zyklon"', 'a nameless stint falls back to the primary name')
	hasNot(locs, '"rideName":""', 'and never emits an empty name')

	-- A stint with a SHOWMAN rather than a park offers the same choice, but what
	-- moves with it is the operator. Filing it as a park wrote the showman into
	-- Images.Park and dropped the photo in his category. This is the Speed Buzz
	-- case on the in-place surface: travelling now with one showman, previously
	-- with another, both pickable.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isPastQuery, rows = {
			{ PageName = 'Speed Buzz (Jonathan Wheatley)', Park = 'John Wheatley',
			  Location = 'Travelling', Opened = '2007' },
			{ PageName = 'Speed Buzz (Jonathan Wheatley)', Park = '[[Ocean Beach Pleasure Park]]',
			  Location = 'South Shields', Opened = '2021', Closed = '2021' },
		} },
		{ match = isResolve('Ocean Beach Pleasure Park'), rows = { { PageName = 'Ocean Beach Pleasure Park' } } },
	}))
	local sb = ImageGallery.uploadSubject({
		page = 'Speed Buzz (Jonathan Wheatley)', kind = 'ride', name = 'Speed Buzz',
		parkRaw = 'Jonathan Wheatley', locationRaw = 'Travelling',
	})
	local sbLocs = sb:match('"locations":(%b[])') or ''
	has(sbLocs, '"operator":"Jonathan Wheatley"', 'the current travelling spell carries its showman')
	has(sbLocs, '"operator":"John Wheatley"', 'the earlier travelling spell carries its own')
	has(sbLocs, '"page":"Ocean Beach Pleasure Park"', 'a linked loan stint is still a park')
	hasNot(sbLocs, '"page":"John Wheatley"', 'a showman is never offered as a park')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.uploadSubject — a park page never gets a location list', function()
	freshGallery()
	local out = ImageGallery.uploadSubject({
		page = 'Holiday World', kind = 'park', name = 'Holiday World',
	})
	hasNot(out, '"locations"', 'a park is its own subject — nowhere else to file it')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.uploadSubject — a park page is its own subject', function()
	freshGallery()
	local out = ImageGallery.uploadSubject({
		page = 'Holiday World & Splashin\' Safari', kind = 'park',
		name = 'Holiday World',
	})
	has(out, '"type":"park"', 'an establishing shot of the park')
	local park = out:match('"park":(%b{})') or ''
	-- &amp;, not &: every payload is HTML-escaped on the way out so a description
	-- carrying markup cannot break out of the hidden div. The gadget reads
	-- textContent, which decodes this back before JSON.parse.
	has(park, '"page":"Holiday World &amp; Splashin\' Safari"', 'the page itself is the subject')
	has(park, '"name":"Holiday World"', 'shown by its display name')
	hasNot(out, '"rides"', 'no ride key at all — there is no attraction to file it under')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.uploadSubject — a park-less ride answers "no park"', function()
	-- A travelling / standalone attraction. Leaving park merely absent would read
	-- as an unanswered question; parkNone is the answer the Subject stage records.
	freshGallery()
	local out = ImageGallery.uploadSubject({
		page = 'The London Eye', kind = 'ride', name = 'The London Eye',
	})
	has(out, '"parkNone":true', 'no park is an answer, not a gap')
	hasNot(out, '"park":{', 'and no park object to contradict it')

	-- The showman rides along, under either convention, so an in-place upload
	-- records the same `operator=` the wizard's no-park search would.
	freshGallery()
	local newer = ImageGallery.uploadSubject({
		page = 'Speed Buzz (Jonathan Wheatley)', kind = 'ride', name = 'Speed Buzz',
		ownerRaw = 'Jonathan Wheatley',
	})
	has(newer, '"operator":"Jonathan Wheatley"', 'operator param carries the showman')

	-- Older convention: the showman IS the park param, beside |location=Travelling
	-- (Module:Travelling.classify, DR-006 rule 1).
	freshGallery()
	local older = ImageGallery.uploadSubject({
		page = 'Speed Buzz (Joe White)', kind = 'ride', name = 'Speed Buzz',
		parkRaw = 'Joe White (UK)', locationRaw = 'Travelling',
	})
	has(older, '"operator":"Joe White (UK)"', 'an unlinked park text + Travelling is the showman')
	has(older, '"parkNone":true', 'and still no park')

	freshGallery()
	local stored = ImageGallery.uploadSubject({
		page = 'Cresta Run (Gerry Cottle)', kind = 'ride', name = 'Cresta Run',
		parkRaw = 'Gerry Cottle (UK)', locationRaw = 'In storage',
	})
	has(stored, '"operator":"Gerry Cottle (UK)"', 'a stored travelling ride keeps its showman')

	freshGallery()
	local plainPark = ImageGallery.uploadSubject({
		page = 'Bell', kind = 'ride', name = 'Bell',
		parkRaw = 'Wiener Prater', locationRaw = 'Vienna',
	})
	has(plainPark, '"parkNone":true', 'a venue with no article is no park')
	hasNot(plainPark, '"operator"',
		'and no showman: beside a place, unlinked park text is the venue (DR-006 rule 5)')
	hasNot(plainPark, '"page":"Wiener Prater"', 'so nothing is filed against a park that may not exist')

	-- At a REAL park there is no showman to record, even if the page names one.
	freshGallery()
	local atPark = ImageGallery.uploadSubject({
		page = 'Nemesis', kind = 'coaster', name = 'Nemesis',
		parkRaw = '[[Alton Towers]]', ownerRaw = 'Merlin Entertainments',
	})
	hasNot(atPark, '"operator"', 'a ride at a park records a park, not an operator')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.uploadSubject — emitted once per page, and only for a known kind', function()
	freshGallery()
	local first = ImageGallery.uploadSubject({ page = 'Watubee', kind = 'water slide', name = 'Watubee' })
	local second = ImageGallery.uploadSubject({ page = 'Watubee', kind = 'water slide', name = 'Watubee' })
	has(first, '"type":"water slide"', 'the first infobox emits it')
	eq(second, '', 'a past-location infobox lower down does not repeat it')

	freshGallery()
	eq(ImageGallery.uploadSubject({ page = 'Chessington World of Adventures', kind = 'resort' }), '',
		'an infobox the wizard has no subject type for gets nothing, not a guess')
	eq(ImageGallery.uploadSubject({ page = '', kind = 'ride' }), '', 'and neither does a nameless page')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.uploadSubject — a hostile display name cannot break the payload', function()
	freshGallery()
	local out = ImageGallery.uploadSubject({
		page = 'Th13teen', kind = 'coaster',
		name = "Th13teen {{tmpl}} [[link|piped]] ''emph''",
	})
	hasNot(out, '[[', 'no link markup survives into the JSON')
	hasNot(out, '{{', 'no template markup either')
	hasNot(out, '|', 'no pipes')
	has(out, '"label":"Th13teen tmpl link piped emph"', 'flattened, not dropped')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.uploadPrompt — an invitation, hooked for the gadget', function()
	local prompt = ImageGallery.uploadPrompt()
	eq(prompt.class, 'imageWizardDrop', 'the trigger hook the gadget binds to')
	eq(prompt.text, 'Add a photo', 'asks for the photo, does not report its absence')
	eq(prompt.href, 'Coasterpedia:Image Wizard', 'and still works with no JS at all')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.gallery — the empty prompt is a second upload trigger', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Photoless'),
		  rows = { { File = '', Park = '', Date = '' } } },
		{ match = isPastQuery, rows = {} },
	}))
	local out = ImageGallery.gallery(frameWith({ page = 'Photoless' }))
	has(out, 'imageWizardDrop', 'the prompt carries the trigger hook')
	has(out, 'Coasterpedia:Image Wizard', 'and a working link underneath it')
end)

--------------------------------------------------------------------------------
-- ImageGallery.leadFilesFor — the batched lead lookup the list surfaces use.
-- Same answer as infoboxSlot, three queries for a whole page of rows.
--------------------------------------------------------------------------------
-- Batched shapes, told apart from the per-page ones by the IN list.
local function isBatchImages(t, _, args)
	return t == IMAGES_TABLES and ((args or {}).where or ''):find('IN (', 1, true) ~= nil
end
local function isBatchPast(t, _, args)
	return t == 'Roller_Coaster_Past_Locations'
		and ((args or {}).where or ''):find('IN (', 1, true) ~= nil
end
local function isBatchResolve(t, _, args)
	return t == '_pageData' and ((args or {}).where or ''):find('_pageTitle IN (', 1, true) ~= nil
end
local function queryCount(tableMatch)
	local n = 0
	for _, call in ipairs(cargo.calls) do
		if tableMatch(call.tables, call.fields, call.args) then n = n + 1 end
	end
	return n
end

battery('ImageGallery.leadFilesFor — one query per page of rows, not per row', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isBatchImages, rows = {
			-- Newest first, as the query's ORDER BY delivers them.
			{ Subject = 'Wanderer', File = 'File:Wanderer old park.jpg', Park = 'Old Park' },
			{ Subject = 'Settled',  File = 'File:Settled 2020.jpg',      Park = 'Home Park' },
			{ Subject = 'Wanderer', File = 'File:Wanderer home.jpg',     Park = 'Home Park' },
			{ Subject = 'Settled',  File = 'File:Settled 2001.jpg',      Park = 'Home Park' },
		} },
		{ match = isBatchPast, rows = {
			{ PageName = 'Wanderer', Park = '[[Old Park]]', Ordering = '1' },
		} },
		{ match = isBatchResolve, rows = {
			{ Title = 'Old Park',  PageName = 'Old Park' },
			{ Title = 'Home Park', PageName = 'Home Park' },
		} },
	}))

	local leads = ImageGallery.leadFilesFor({ 'Wanderer', 'Settled', 'Photoless' })
	eq(leads.Wanderer, 'File:Wanderer home.jpg',
		'the current park wins over a newer photo at a former one')
	eq(leads.Settled, 'File:Settled 2020.jpg', 'newest photo at the only park')
	eq(leads.Photoless, nil, 'a subject with no photo is simply absent')
	eq(#cargo.calls, 3, 'three queries for the whole batch')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.leadFilesFor — the cascade holds in the batch too', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isBatchImages, rows = {
			{ Subject = 'Wanderer', File = 'File:Wanderer first.jpg',  Park = 'First Park' },
			{ Subject = 'Wanderer', File = 'File:Wanderer second.jpg', Park = 'Second Park' },
			{ Subject = 'Wanderer', File = 'File:Wanderer last.jpg',   Park = 'Last Park' },
		} },
		{ match = isBatchPast, rows = {
			{ PageName = 'Wanderer', Park = '[[Last Park]]',   Ordering = '1' },
			{ PageName = 'Wanderer', Park = '[[Second Park]]', Ordering = '2' },
			{ PageName = 'Wanderer', Park = '[[First Park]]',  Ordering = '3' },
		} },
		{ match = isBatchResolve, rows = {
			{ Title = 'First Park',  PageName = 'First Park' },
			{ Title = 'Second Park', PageName = 'Second Park' },
			{ Title = 'Last Park',   PageName = 'Last Park' },
		} },
	}))
	local leads = ImageGallery.leadFilesFor({ 'Wanderer' })
	eq(leads.Wanderer, 'File:Wanderer last.jpg',
		'no current park: the most recently left stint leads, newest photo first')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.leadFilesFor — a former park recorded under a redirect', function()
	-- The photos are filed under the park's current title; the past-locations row
	-- names the old one. Both go through one resolve query, so the stint is
	-- recognised as former and does not masquerade as the current park.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isBatchImages, rows = {
			{ Subject = 'Mover', File = 'File:Mover at funplex.jpg',
			  Park = 'The Funplex Myrtle Beach' },
			{ Subject = 'Mover', File = 'File:Mover at fun spot.jpg',
			  Park = 'Fun Spot America (Kissimmee)' },
		} },
		{ match = isBatchPast, rows = {
			{ PageName = 'Mover', Park = '[[Funplex Myrtle Beach]]', Ordering = '1' },
		} },
		{ match = isBatchResolve, rows = {
			{ Title = 'The Funplex Myrtle Beach',    PageName = 'The Funplex Myrtle Beach' },
			{ Title = 'Funplex Myrtle Beach',        PageName = 'The Funplex Myrtle Beach' },
			{ Title = 'Fun Spot America (Kissimmee)', PageName = 'Fun Spot America (Kissimmee)' },
		} },
	}))
	local leads = ImageGallery.leadFilesFor({ 'Mover' })
	eq(leads.Mover, 'File:Mover at fun spot.jpg',
		'the redirect-titled stint still ranks as former')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.leadFilesFor — a park asks for photos OF the park', function()
	freshGallery()
	local parkGuard, joinUsed = nil, nil
	cargo.setResponder(responder({
		{ match = isBatchImages, rows = function(_, _, args)
			parkGuard = args.where
			joinUsed  = args.join
			return { { Subject = 'Home Park', File = 'File:Home Park entrance.jpg',
			           Park = 'Home Park' } }
		end },
		{ match = isBatchResolve, rows = {
			{ Title = 'Home Park', PageName = 'Home Park' },
		} },
	}))
	local leads = ImageGallery.leadFilesFor({ 'Home Park' }, { kind = 'park' })
	eq(leads['Home Park'], 'File:Home Park entrance.jpg', 'the park photo leads')
	eq(joinUsed, 'I.Park = PD._pageName', 'joined on the park column')
	ok(parkGuard:find('Park', 1, true) ~= nil, 'and guarded on the Park type')
	eq(queryCount(isBatchPast), 0, 'a park has no past locations to cascade through')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.leadFilesFor — never asks the same question twice', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isBatchImages, rows = {
			{ Subject = 'Settled', File = 'File:Settled 2020.jpg', Park = 'Home Park' },
		} },
		{ match = isBatchPast, rows = {} },
		{ match = isBatchResolve, rows = {
			{ Title = 'Home Park', PageName = 'Home Park' },
			{ Title = 'Documented', PageName = 'Documented' },
		} },
	}))
	ImageGallery.leadFilesFor({ 'Settled', 'Photoless' })
	local firstRound = #cargo.calls
	local again = ImageGallery.leadFilesFor({ 'Settled', 'Photoless' })
	eq(again.Settled, 'File:Settled 2020.jpg', 'same answer from the memo')
	eq(again.Photoless, nil, 'and "no photo" is remembered as an answer too')
	eq(#cargo.calls, firstRound, 'no second round of queries')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.leadFilesFor — an infobox on the page has already paid', function()
	-- The full per-page gather ran first (an article rendering its own infobox);
	-- the batch must read its lead out of that memo rather than re-querying.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Settled'), rows = {
			{ File = 'File:Settled 2020.jpg', Park = 'Home Park',
			  Date = '2020-06-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {} },
		{ match = isResolve('Home Park'), rows = { { PageName = 'Home Park' } } },
	}))
	ImageGallery.infoboxSlot('Settled')
	local afterInfobox = #cargo.calls
	local leads = ImageGallery.leadFilesFor({ 'Settled' })
	eq(leads.Settled, 'File:Settled 2020.jpg', 'same photo the infobox promoted')
	eq(#cargo.calls, afterInfobox, 'and not one extra query')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.leadFilesFor — the batch guards identity too', function()
	-- The IN list is as blind as the per-page '=', so the twin's photo arrives
	-- twice again: once reached through this page's own _pageData row, once under
	-- the twin's own name. A browser row must not thumbnail either.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isBatchImages, rows = {
			{ Subject = 'SpinOsaurus', Via = 'SpinOsaurus', Attraction = 'Spinosaurus',
			  File = 'File:Spinosaurus 2022 01.jpg', Park = 'Funland Hayling Island' },
			{ Subject = 'Spinosaurus', Via = 'Spinosaurus', Attraction = 'Spinosaurus',
			  File = 'File:Spinosaurus 2022 01.jpg', Park = 'Funland Hayling Island' },
		} },
		{ match = isBatchPast, rows = {} },
		{ match = isBatchResolve, rows = {
			{ Title = 'Funland Hayling Island', PageName = 'Funland Hayling Island' },
		} },
	}))
	local leads = ImageGallery.leadFilesFor({ 'SpinOsaurus' })
	eq(leads.SpinOsaurus, nil, 'no lead borrowed from the twin')
	eq(leads.Spinosaurus, nil, 'and nothing filed under a page nobody asked about')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.leadFilesFor — a photo tagged with a redirect still leads', function()
	-- The guard tests the title the row was REACHED through, not the page name,
	-- which is the whole reason a redirect-tagged photo keeps working.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isBatchImages, rows = {
			{ Subject = 'Titan (Walygator Sud-Ouest)', Via = 'Speed The Ride',
			  Attraction = 'Speed The Ride', File = 'File:Speed The Ride 2019.jpg',
			  Park = 'Oakwood Theme Park' },
		} },
		{ match = isBatchPast, rows = {} },
		{ match = isBatchResolve, rows = {
			{ Title = 'Oakwood Theme Park', PageName = 'Oakwood Theme Park' },
		} },
	}))
	local leads = ImageGallery.leadFilesFor({ 'Titan (Walygator Sud-Ouest)' })
	eq(leads['Titan (Walygator Sud-Ouest)'], 'File:Speed The Ride 2019.jpg',
		'the redirect the photo is tagged with still reaches the page')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.leadFilesFor — nothing to look up', function()
	freshGallery()
	cargo.setResponder(responder({}))
	local leads = ImageGallery.leadFilesFor({})
	eq(next(leads), nil, 'empty in, empty out')
	eq(#cargo.calls, 0, 'and no query at all')
end)

--------------------------------------------------------------------------------
battery('ImageGallery.leadFilesFor — a tour ranks, an unplaced photo ranks last', function()
	-- The batch has to reach the SAME answer as the per-page gather, or a browser
	-- thumbnail and the infobox above it show two different photos of one ride.
	-- Both subjects here are travelling rides; both would have led with their
	-- newest photo while park was the only key.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isBatchImages, rows = {
			-- Newest first, as the ORDER BY delivers them.
			{ Subject = 'Toured',   File = 'File:Toured unplaced.jpg', Park = '', Operator = '' },
			{ Subject = 'Unplaced', File = 'File:Unplaced only.jpg',   Park = '', Operator = '' },
			{ Subject = 'Toured',   File = 'File:Toured now.jpg',    Park = '', Operator = 'Alex Crow' },
			{ Subject = 'Toured',   File = 'File:Toured before.jpg', Park = '', Operator = 'John Wall' },
		} },
		{ match = isBatchPast, rows = {
			{ PageName = 'Toured', Park = '', Owner = '[[John Wall]]',
			  Location = 'Travelling', Ordering = '1' },
		} },
		{ match = isBatchResolve, rows = {} },
	}))

	local leads = ImageGallery.leadFilesFor({ 'Toured', 'Unplaced' })
	eq(leads.Toured, 'File:Toured now.jpg',
		'the current tour beats both a former tour and a newer unplaced photo')
	eq(leads.Unplaced, 'File:Unplaced only.jpg',
		'an unplaced photo still leads when it is all the subject has')
end)

--------------------------------------------------------------------------------
-- Module:MainPage — the featured card, which now draws on the same lead photo.
--------------------------------------------------------------------------------
local MainPage = require('Module:MainPage')

-- The card picks one of four tables from the date, so fixtures match any of them.
local FEATURED_TABLES = {
	Rides = true, Roller_Coasters = true, Water_Slides = true, Amusement_Parks = true,
}
local function isCandidateQuery(t, _, args)
	return FEATURED_TABLES[t] == true and ((args or {}).orderBy or ''):find('RAND', 1, true) ~= nil
end
local function isFileLookup(t, _, args)
	return t == '_pageData' and ((args or {}).where or ''):find('_pageNamespace = 6', 1, true) ~= nil
end

--------------------------------------------------------------------------------
-- One spell rule, batched redirect resolution, one lead rank.
--------------------------------------------------------------------------------
local Travelling = require('Module:Travelling')

battery('Travelling.spell — only a wikilink names a park', function()
	local park, op = Travelling.spell('[[Alton Towers|The Towers]]', 'Merlin')
	eq(park, 'Alton Towers', 'a linked park is the park')
	eq(op, nil, 'and a ride at a park has no showman')
	park, op = Travelling.spell('Joe White (UK)', '')
	eq(park, nil, 'unlinked park text is not a park')
	eq(op, 'Joe White (UK)', 'it is the showman')
	park, op = Travelling.spell('Joe White (UK)', '[[Jonathan Wheatley]]')
	eq(op, 'Jonathan Wheatley', 'Owner wins over the unlinked-park fallback, markup off')
	park, op = Travelling.spell('', '')
	eq(park, nil, 'nothing recorded names no park')
	eq(op, nil, 'and no showman')
end)

battery('CargoUtils.resolvePageTitles — one query, exact titles only', function()
	cargo.reset()
	cargo.setResponder(function()
		return {
			{ Title = 'Speed The Ride (Oakwood)', PageName = 'Titan (Walygator Sud-Ouest)' },
			-- The IN is collation-blind: a twin it matched is not an answer.
			{ Title = 'Spinosaurus', PageName = 'Spinosaurus (Elsewhere)' },
		}
	end)
	local map = CargoUtils.resolvePageTitles({ 'Speed The Ride (Oakwood)', 'SpinOsaurus', 'Red Link', 'Red Link', '' })
	eq(#cargo.calls, 1, 'one query for every title')
	eq(map['Speed The Ride (Oakwood)'], 'Titan (Walygator Sud-Ouest)', 'a redirect resolves')
	eq(map['SpinOsaurus'], 'SpinOsaurus', 'a collation twin does not answer for it')
	eq(map['Spinosaurus'], nil, 'nor adds a title nobody asked about')
	eq(map['Red Link'], 'Red Link', 'a title with no page keeps itself')
	cargo.reset()
	eq(next(CargoUtils.resolvePageTitles({})), nil, 'nothing asked, nothing answered')
	eq(#cargo.calls, 0, 'and no query')
end)

battery('ImageSubjects.findNearbyParks — every park resolves in one lookup', function()
	cargo.reset()
	cargo.setResponder(responder({
		{ match = isTable('Amusement_Parks'), rows = {} },
		{ match = isTable('Roller_Coasters'), rows = {
			{ _pageName = 'A', Park = '[[Park One]]', Lat = '51.0', Lon = '-1.0' },
			{ _pageName = 'B', Park = '[[Park Two]]', Lat = '51.0', Lon = '-1.0' },
		} },
		{ match = isTable('Rides'), rows = {
			{ _pageName = 'C', Park = '[[Park One]]', Lat = '51.0', Lon = '-1.0' },
			{ _pageName = 'D', Park = 'A Showman', Lat = '51.0', Lon = '-1.0' },
		} },
		{ match = isTable('_pageData'), rows = { { Title = 'Park Two', PageName = 'Park 2' } } },
	}))
	local parks = ImageSubjects.findNearbyParks(51.0, -1.0)
	local resolves = 0
	for _, c in ipairs(cargo.calls) do
		if c.tables == '_pageData' then resolves = resolves + 1 end
	end
	eq(resolves, 1, 'one redirect lookup for the whole radius')
	local byPage = {}
	for _, pk in ipairs(parks) do byPage[pk.page] = pk end
	eq(byPage['Park One'] and #byPage['Park One'].via, 2, 'two attractions implicate one park')
	ok(byPage['Park 2'] ~= nil, 'a redirected park arrives under its page')
	ok(byPage['A Showman'] == nil, 'an unlinked park is not a candidate park')
end)

battery('ImageGallery — a stint numbered 0 still ranks behind the current spell', function()
	-- One rank function orders the per-page groups and picks the batch lead, so
	-- the infobox and a list thumbnail cannot disagree. Ordering 0 once tied the
	-- current spell in the batch while ranking behind it per page.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isAttractionQuery('Zero'), rows = {
			{ Subject = 'Zero', File = 'File:Zero old.jpg', Park = 'Old Park',
			  Date = '2020-01-01', DatePrecision = '1' },
			{ Subject = 'Zero', File = 'File:Zero now.jpg', Park = 'New Park',
			  Date = '2010-01-01', DatePrecision = '1' },
		} },
		{ match = isPastQuery, rows = {
			{ PageName = 'Zero', Park = '[[Old Park]]', Ordering = '0' },
		} },
	}))
	eq(ImageGallery.imagesFor('Zero').lead.file, 'File:Zero now.jpg',
		'the per-page gather leads at the current park')
	ImageGallery._resetCache()
	eq(ImageGallery.leadFilesFor({ 'Zero' })['Zero'], 'File:Zero now.jpg', 'and the batch agrees')
end)

battery('MainPage.random_article — an article with its own image still wins', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isCandidateQuery, rows = {
			{ PageTitle = 'Nemesis', Name = 'Nemesis', Image = 'Nemesis 2019.jpg' },
		} },
		{ match = isFileLookup, rows = {
			{ PageTitle = 'Nemesis 2019.jpg', PageName = 'File:Nemesis 2019.jpg' },
		} },
	}))
	local out = tostring(MainPage.random_article({}))
	has(out, 'home-featured', 'the card is rendered')
	has(out, '[[File:Nemesis 2019.jpg|frameless|500px|link=Nemesis]]', 'with its own image')
	has(out, 'Nemesis', 'and its name')
end)

--------------------------------------------------------------------------------
battery('MainPage.random_article — an imageless article can now be featured', function()
	-- The first candidate has no Image= and its file lookup finds nothing to
	-- resolve; the Images table supplies the photo instead. Before this, such an
	-- article could not be featured at all.
	freshGallery()
	cargo.setResponder(responder({
		{ match = isCandidateQuery, rows = {
			{ PageTitle = 'Undocumented', Name = 'Undocumented', Image = '' },
		} },
		-- Park = the subject itself, so the row passes whichever guard the batch
		-- applies: the card's table is drawn from the date, and a park subject's
		-- photo is one whose Images.Park IS the page.
		{ match = isBatchImages, rows = {
			{ Subject = 'Undocumented', File = 'File:Undocumented 2024.jpg',
			  Park = 'Undocumented' },
		} },
		{ match = isBatchPast, rows = {} },
		{ match = isBatchResolve, rows = { { Title = 'Undocumented', PageName = 'Undocumented' } } },
	}))
	local out = tostring(MainPage.random_article({}))
	has(out, '[[File:Undocumented 2024.jpg|frameless|500px|link=Undocumented]]',
		'the documented photo backs the card')
end)

--------------------------------------------------------------------------------
battery('MainPage.random_article — a candidate with no photo is passed over', function()
	freshGallery()
	cargo.setResponder(responder({
		{ match = isCandidateQuery, rows = {
			{ PageTitle = 'Photoless', Name = 'Photoless', Image = '' },
			{ PageTitle = 'Logo Only', Name = 'Logo Only', Image = 'Logo only logo.png' },
			{ PageTitle = 'Documented', Name = 'Documented', Image = '' },
		} },
		-- The logo file is filtered out by the lookup, so that candidate has
		-- nothing to show either.
		{ match = isFileLookup, rows = {} },
		-- Park = the subject, as above: the featured table depends on the date.
		{ match = isBatchImages, rows = {
			{ Subject = 'Documented', File = 'File:Documented.jpg', Park = 'Documented' },
		} },
		{ match = isBatchPast, rows = {} },
		{ match = isBatchResolve, rows = { { Title = 'Home Park', PageName = 'Home Park' } } },
	}))
	local out = tostring(MainPage.random_article({}))
	has(out, 'link=Documented', 'the pool walks on to the first candidate with a photo')
end)

--------------------------------------------------------------------------------
battery('MainPage.random_article — an empty pool renders nothing, not an error', function()
	freshGallery()
	cargo.setResponder(responder({}))
	eq(tostring(MainPage.random_article({})), '', 'no card, no fatal')
end)

--------------------------------------------------------------------------------
print(string.format('\n%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
