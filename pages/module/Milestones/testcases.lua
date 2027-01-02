-- Module:Milestones/testcases
-- ScribuntoUnit test suite for Module:Milestones.

local ScribuntoUnit = require("Module:ScribuntoUnit")
local suite			= ScribuntoUnit.new()
local Milestones	= require("Module:Milestones")
local Scope			= require("Module:Scope")

local PENDING		= require("Module:SchemaState")._PENDING_STATE

local realCargoQuery = mw.ext.cargo.query

local function runWithMock(mockFn, fn)
	mw.ext.cargo.query = mockFn
	local ok, err = pcall(fn)
	mw.ext.cargo.query = realCargoQuery
	if not ok then error(err, 0) end
end

--- Answers each table's event query from `byTable`, the park-date lookup (the
--- Amusement_Parks query with no Name in its SELECT) from `parkDates`, and a
--- stint's current-table lookup (the one selecting _pageName) from `current`.
local function mock(spec)
	local state = { calls = {} }
	state.fn = function(tables, fields, args)
		table.insert(state.calls, { tables = tables, fields = fields, args = args })
		if fields:find('_pageName=Page', 1, true) then
			return (spec.current or {})[tables] or {}
		end
		if tables == 'Amusement_Parks' and not fields:find('Amusement_Parks.Name', 1, true) then
			return spec.parkDates or {}
		end
		return (spec.byTable or {})[tables:match('^[^,]+')] or {}
	end
	return state
end

local function pages(rows)
	local out = {}
	for _, r in ipairs(rows) do table.insert(out, r.page) end
	return table.concat(out, ',')
end

function suite:testParksAreAskedFirst()
	local m = mock({})
	runWithMock(m.fn, function()
		Milestones.forScope(Scope.new(), { event = 'opened' })
	end)
	self:assertEquals('Amusement_Parks', m.calls[1].tables)
	self:assertEquals(4, #m.calls)
end

function suite:testEqualDatesBreakOnPrecisionThenPage()
	local m = mock({ byTable = {
		Rides = { { PageTitle = 'B', SortDate = '2026-01-01', Prec = '1' } },
		Roller_Coasters = {
			{ PageTitle = 'A', SortDate = '2026-01-01', Prec = '3' },
			{ PageTitle = 'C', SortDate = '2026-01-01', Prec = '1' },
			{ PageTitle = 'D', SortDate = '2026-02-01', Prec = '1' },
		},
	} })
	runWithMock(m.fn, function()
		local rows = Milestones.forScope(Scope.new(), { event = 'opening', order = 'asc' })
		-- The firm 1 January dates lead the year-only one stored as 1 January.
		self:assertEquals('B,C,A,D', pages(rows))
	end)
end

function suite:testCollapseIntoParkOnDateAndPrecision()
	local m = mock({
		byTable = {
			Amusement_Parks = { { PageTitle = 'Waterpark', SortDate = '2026-09-04', Prec = '1' } },
			Water_Slides = {
				{ PageTitle = 'Slide A', Park = '[[Waterpark]]', SortDate = '2026-09-04', Prec = '1' },
				{ PageTitle = 'Slide B', Park = '[[Waterpark|The park]]', SortDate = '2026-09-04', Prec = '1' },
				{ PageTitle = 'Later', Park = '[[Waterpark]]', SortDate = '2026-09-05', Prec = '1' },
			},
			Rides = { { PageTitle = 'Vague', Park = '[[Waterpark]]', SortDate = '2026-09-04', Prec = '3' } },
		},
		parkDates = { { PageTitle = 'Waterpark', SortDate = '2026-09-04', Prec = '1' } },
	})
	runWithMock(m.fn, function()
		local rows = Milestones.forScope(Scope.new(), { event = 'opened', collapseIntoPark = true })
		self:assertEquals('Later,Waterpark,Vague', pages(rows))
		for _, r in ipairs(rows) do
			if r.page == 'Waterpark' then self:assertEquals(2, r.collapsed) end
		end
	end)
end

function suite:testLimitAppliesAfterTheCollapse()
	local m = mock({
		byTable = {
			Amusement_Parks = { { PageTitle = 'P', SortDate = '2026-09-04', Prec = '1' } },
			Rides = {
				{ PageTitle = 'R1', Park = '[[P]]', SortDate = '2026-09-04', Prec = '1' },
				{ PageTitle = 'R2', Park = '[[P]]', SortDate = '2026-09-04', Prec = '1' },
				{ PageTitle = 'Other', Park = '[[Q]]', SortDate = '2026-09-01', Prec = '1' },
			},
		},
		parkDates = { { PageTitle = 'P', SortDate = '2026-09-04', Prec = '1' } },
	})
	runWithMock(m.fn, function()
		local rows = Milestones.forScope(Scope.new(), { event = 'opened', collapseIntoPark = true, limit = 2 })
		self:assertEquals('P,Other', pages(rows))
	end)
end

function suite:testWindowsAndPrecisionReachTheWhere()
	local m = mock({})
	runWithMock(m.fn, function()
		Milestones.forScope(Scope.new(), { event = 'opened', when = 'past', withinYears = 2, precision = 'day' })
		Milestones.forScope(Scope.new(), { event = 'closed', on = { month = 8, day = 19 } })
	end)
	local w = m.calls[2].args.where
	self:assertStringContains('Roller_Coasters.Opened <= CURDATE()', w, true)
	self:assertStringContains('INTERVAL 2 YEAR', w, true)
	self:assertStringContains('Roller_Coasters.Opened__precision <= 1', w, true)
	self:assertStringContains('_pageNamespace = 0', w, true)
	local on = m.calls[6].args.where
	self:assertStringContains('MONTH(Roller_Coasters.Closed) = 8 AND DAYOFMONTH(Roller_Coasters.Closed) = 19', on, true)
end

function suite:testFutureIsTheDatabaseClock()
	local m = mock({})
	runWithMock(m.fn, function()
		Milestones.forScope(Scope.new(), { event = 'opening', when = 'future' })
	end)
	self:assertStringContains('Amusement_Parks.Opening >= CURDATE()', m.calls[1].args.where, true)
end

function suite:testAVagueDateIsFutureUntilItsPeriodEnds()
	local m = mock({})
	runWithMock(m.fn, function()
		Milestones.forScope(Scope.new(), { event = 'opening', when = 'future' })
		Milestones.forScope(Scope.new(), { event = 'opened', when = 'past' })
	end)
	local w = m.calls[2].args.where
	self:assertStringContains("(Roller_Coasters.Opening >= CURDATE()"
		.. " OR (Roller_Coasters.Opening__precision = 2"
		.. " AND YEAR(Roller_Coasters.Opening) = YEAR(CURDATE())"
		.. " AND MONTH(Roller_Coasters.Opening) = MONTH(CURDATE()))"
		.. " OR (Roller_Coasters.Opening__precision = 3"
		.. " AND YEAR(Roller_Coasters.Opening) = YEAR(CURDATE())))", w, true)
	-- The past still goes by the stored date.
	self:assertNotStringContains('YEAR(CURDATE())', m.calls[6].args.where, true)
end

--- In December the year-only dates used to fill the list, A to Z.
function suite:testSoonestFirstPutsFirmDatesBeforeVagueOnes()
	local m = mock({ byTable = {
		Roller_Coasters = {
			{ PageTitle = 'A year', SortDate = '2027-01-01', Prec = '3' },
			{ PageTitle = 'B next year', SortDate = '2028-01-01', Prec = '3' },
			{ PageTitle = 'C firm next year', SortDate = '2028-03-05', Prec = '1' },
		},
		Rides = {
			{ PageTitle = 'D month', SortDate = '2027-02-01', Prec = '2' },
			{ PageTitle = 'E in that month', SortDate = '2027-02-19', Prec = '1' },
			{ PageTitle = 'F last day', SortDate = '2027-12-31', Prec = '1' },
			{ PageTitle = 'G last month', SortDate = '2027-12-01', Prec = '2' },
			{ PageTitle = 'H new year', SortDate = '2027-01-01', Prec = '1' },
		},
	} })
	local rows
	runWithMock(m.fn, function()
		rows = Milestones.forScope(Scope.new(), { event = 'opening', when = 'future', order = 'asc' })
	end)
	self:assertEquals('H new year,E in that month,D month,F last day,G last month,A year,'
		.. 'C firm next year,B next year', pages(rows))
end

--- Each table is cut to `fetch` rows before the merge, so the query has to
--- rank them the same way.
function suite:testSoonestFirstReachesTheQuery()
	local m = mock({})
	runWithMock(m.fn, function()
		Milestones.forScope(Scope.new(), { event = 'opening', when = 'future', order = 'asc' })
		Milestones.forScope(Scope.new(), { event = 'opened', inYear = 2026, order = 'asc' })
	end)
	self:assertEquals('YEAR(Rides.Opening) ASC, Rides.Opening__precision = 3 ASC,'
		.. ' MONTH(Rides.Opening) ASC, Rides.Opening__precision = 2 ASC,'
		.. ' Rides.Opening ASC, Rides._pageTitle ASC', m.calls[3].args.orderBy)
	self:assertNotStringContains('precision = 3', m.calls[7].args.orderBy, true)
end

function suite:testSelectOmitsColumnsATableLacks()
	local m = mock({})
	runWithMock(m.fn, function()
		Milestones.forScope(Scope.new(), { event = 'opened', stints = true })
	end)
	for _, call in ipairs(m.calls) do
		if call.tables == 'Amusement_Parks' then
			self:assertNotStringContains('.Park=', call.fields, true)
		elseif call.tables == 'Roller_Coaster_Past_Locations' then
			self:assertNotStringContains('.Image=', call.fields, true)
		end
	end
end

--- Firms and products are articles too, so "recently created" asks for them.
local CREATED_TABLES = 'Amusement_Parks Roller_Coasters Rides Water_Slides Manufacturers'
	.. ' Roller_Coaster_Products Ride_Products Water_Slide_Products'

local function tablesAsked(m)
	local out = {}
	for _, call in ipairs(m.calls) do table.insert(out, (call.tables:match('^[^,]+'))) end
	return table.concat(out, ' ')
end

function suite:testCreatedJoinsPageDataAndAsksEveryArticleTable()
	local m = mock({})
	runWithMock(m.fn, function()
		Milestones.forScope(Scope.new(), { event = 'created' })
	end)
	self:assertEquals(CREATED_TABLES, tablesAsked(m))
	self:assertNotStringContains('.Park=', m.calls[1].fields, true)
	self:assertStringContains('Amusement_Parks._pageNamespace = 0', m.calls[1].args.where, true)
	self:assertEquals('Roller_Coasters,_pageData', m.calls[2].tables)
	self:assertStringContains('_pageData._creationDate=SortDate', m.calls[2].fields, true)
	self:assertNotStringContains('__precision', m.calls[2].fields, true)
	self:assertStringContains('Roller_Coasters._pageNamespace = 0', m.calls[2].args.where, true)
end

function suite:testCreatedNeverCollapsesIntoPark()
	local m = mock({ byTable = {
		Amusement_Parks = { { PageTitle = 'Waterpark', SortDate = '2026-09-04 10:00:00' } },
		Water_Slides = { { PageTitle = 'Slide A', Park = '[[Waterpark]]', SortDate = '2026-09-04 10:00:00' } },
	} })
	runWithMock(m.fn, function()
		local rows = Milestones.forScope(Scope.new(), { event = 'created', collapseIntoPark = true })
		self:assertEquals('Slide A,Waterpark', pages(rows))
		self:assertEquals(nil, rows[2].collapsed)
	end)
	-- No park-date lookup either: Amusement_Parks has no _creationDate column.
	self:assertEquals(CREATED_TABLES, tablesAsked(m))
end

function suite:testStintsTakeTheirCurrentTableKindAndName()
	local m = mock({
		byTable = { Roller_Coaster_Past_Locations = {
			{ PageTitle = 'Moved', Name = '', SortDate = '1990-05-01', Prec = '1' },
		} },
		current = { Rides = { { Page = 'Moved', Name = 'Moved Ride', X_Category1 = 'Carousel' } } },
	})
	runWithMock(m.fn, function()
		local rows = Milestones.forScope(Scope.new(), {
			event = 'opened', stints = true,
			fields = function(t) return t == 'Rides' and { 'Category1' } or nil end,
		})
		self:assertEquals(1, #rows)
		self:assertEquals(true, rows[1].stint)
		self:assertEquals('ride', rows[1].kind)
		self:assertEquals('Rides', rows[1].table)
		self:assertEquals('Moved Ride', rows[1].name)
		self:assertEquals('Carousel', rows[1].extra.Category1)
	end)
end

function suite:testSafeSwallowsAFailingTable()
	local calls = 0
	runWithMock(function(tables)
		calls = calls + 1
		if tables == 'Rides' then error('boom') end
		return {}
	end, function()
		self:assertEquals(0, #Milestones.forScope(Scope.new(), { event = 'opened', safe = true }))
	end)
	self:assertEquals(4, calls)
end

function suite:testOverdueIsADateWhosePeriodHasGone()
	local m = mock({})
	runWithMock(m.fn, function()
		Milestones.forScope(Scope.new(), { event = 'opening', when = 'overdue', order = 'asc',
			statuses = { 'under construction' } })
	end)
	local w = m.calls[3].args.where
	-- The exact opposite of 'future', so nothing is in both or in neither.
	self:assertStringContains('Rides.Opening IS NOT NULL AND NOT (Rides.Opening >= CURDATE()'
		.. ' OR (Rides.Opening__precision = 2', w, true)
	self:assertStringContains('Rides.Status = "under construction"', w, true)
	self:assertStringContains('Rides.Opening ASC', m.calls[3].args.orderBy, true)
end

--- Runs `fn` as if the Opening columns were in place on these tables.
local function withBounds(tables, fn)
	local was = {}
	for _, t in ipairs(tables) do was[t], PENDING[t] = PENDING[t], 'live' end
	local ok, err = pcall(fn)
	for t, s in pairs(was) do PENDING[t] = s end
	if not ok then error(err, 0) end
end
local ALL = { 'Amusement_Parks', 'Roller_Coasters', 'Rides', 'Water_Slides' }

function suite:testOpeningBoundsAreNotAskedForBeforeTheRebuild()
	local m = mock({})
	runWithMock(m.fn, function()
		for _, when in ipairs({ 'future', 'overdue', 'undated' }) do
			Milestones.forScope(Scope.new(), { event = 'opening', when = when, order = 'asc', collapseIntoPark = true })
		end
		Milestones.forScope(Scope.new(), { event = 'opening', inYear = 2028 })
	end)
	self:assertEquals(16, #m.calls)
	for _, c in ipairs(m.calls) do
		self:assertNotStringContains('Opening_', (c.fields .. c.args.where .. c.args.orderBy):gsub('Opening__', ''), true)
	end
	local open = mock({})
	runWithMock(open.fn, function()
		Milestones.forScope(Scope.new(), { event = 'opening', when = 'openEnded' })
	end)
	self:assertEquals(0, #open.calls)
end

function suite:testOpeningsAreListedByTheirBounds()
	local m = mock({})
	withBounds(ALL, function()
		runWithMock(m.fn, function()
			for _, when in ipairs({ 'future', 'overdue', 'openEnded', 'undated' }) do
				Milestones.forScope(Scope.new(), { event = 'opening', when = when, order = 'asc' })
			end
		end)
	end)
	local function where(i) return m.calls[i].args.where end
	self:assertStringContains('Rides.Opening_Latest >= CURDATE()', where(3), true)
	self:assertStringContains('Rides.Opening_Latest < CURDATE()', where(7), true)
	self:assertStringContains('Rides.Opening_EDTF IS NOT NULL AND Rides.Opening_Latest IS NULL', where(11), true)
	self:assertStringContains('Rides.Opening_EDTF IS NULL', where(15), true)
	for i = 1, 16 do
		-- "Late 2028" has no exact date, so asking for one would lose it.
		self:assertNotStringContains('Opening IS NOT NULL', where(i), true)
		self:assertNotStringContains('Opening__precision', where(i), true)
	end
	self:assertEquals('Rides.Opening_Latest ASC, Rides.Opening_Earliest DESC, Rides._pageTitle ASC', m.calls[3].args.orderBy)
	self:assertEquals('Rides.Opening_Earliest ASC, Rides._pageTitle ASC', m.calls[11].args.orderBy)
	self:assertStringContains('Rides.Opening_EDTF=Edtf', m.calls[3].fields, true)
end

--- Tables are rebuilt one at a time, so a list can hold rows of both sorts.
function suite:testVagueOpeningsSortByPeriodEndAcrossBothSchemas()
	local m = mock({ byTable = {
		Rides = {
			{ PageTitle = 'A year', SortDate = '2028-01-01', Prec = '3' },
			{ PageTitle = 'B firm', SortDate = '2028-10-05', Prec = '1' },
		},
		Water_Slides = {
			{ PageTitle = 'C early', SortDate = '', Prec = '', Edtf = '2028-37', Earliest = '2028-01-01', Latest = '2028-04-30' },
			{ PageTitle = 'D late', SortDate = '', Prec = '', Edtf = '2028-39', Earliest = '2028-09-01', Latest = '2028-12-31' },
			{ PageTitle = 'E range', SortDate = '', Prec = '', Edtf = '[2027..2029]', Earliest = '2027-01-01', Latest = '2029-12-31' },
		},
	} })
	withBounds({ 'Water_Slides' }, function()
		runWithMock(m.fn, function()
			local rows = Milestones.forScope(Scope.new(), { event = 'opening', when = 'future', order = 'asc' })
			self:assertEquals('C early,B firm,D late,A year,E range', pages(rows))
			self:assertEquals('2028-39', rows[3].edtf)
			self:assertEquals('3', rows[3].precision)
			self:assertEquals(nil, rows[4].edtf)
		end)
	end)
end

function suite:testAVagueOpeningCollapsesIntoItsPark()
	local late = { SortDate = '', Prec = '', Edtf = '2028-39', Earliest = '2028-09-01', Latest = '2028-12-31' }
	local function row(title, over)
		local r = { PageTitle = title }
		for k, v in pairs(late) do r[k] = v end
		for k, v in pairs(over or {}) do r[k] = v end
		return r
	end
	local m = mock({
		byTable = {
			Amusement_Parks = { row('Pool') },
			Water_Slides = {
				row('Same', { Park = '[[Pool]]' }),
				row('Year only', { Park = '[[Pool]]', SortDate = '2028-01-01', Prec = '3', Edtf = '2028', Earliest = '2028-01-01' }),
			},
		},
		parkDates = { { PageTitle = 'Pool', SortDate = '', Prec = '', Edtf = '2028-39' } },
	})
	withBounds(ALL, function()
		runWithMock(m.fn, function()
			local rows = Milestones.forScope(Scope.new(), { event = 'opening', when = 'future', order = 'asc', collapseIntoPark = true })
			self:assertEquals('Pool,Year only', pages(rows))
			self:assertEquals(1, rows[1].collapsed)
		end)
	end)
end

function suite:testUndatedRowsComeByTitle()
	local m = mock({ byTable = {
		Roller_Coasters = { { PageTitle = 'B', SortDate = '', Prec = '' } },
		Rides = { { PageTitle = 'A', SortDate = '', Prec = '' }, { PageTitle = 'C', SortDate = '', Prec = '' } },
	} })
	runWithMock(m.fn, function()
		local rows = Milestones.forScope(Scope.new(), { event = 'opening', when = 'undated',
			statuses = { 'under construction' } })
		self:assertEquals('A,B,C', pages(rows))
	end)
	local args = m.calls[3].args
	self:assertStringContains('(Rides.Opening IS NULL OR Rides.Opening = "")', args.where, true)
	self:assertNotStringContains('IS NOT NULL', args.where, true)
	self:assertStringContains('Rides.Status = "under construction"', args.where, true)
	self:assertNotStringContains('standing but not operating', args.where, true)
	self:assertEquals('Rides._pageTitle ASC', args.orderBy)
end

function suite:testCollapsedRowsAreKeptOnThePark()
	local m = mock({
		byTable = {
			Amusement_Parks = { { PageTitle = 'Waterpark', SortDate = '2026-09-04', Prec = '1' } },
			Water_Slides = {
				{ PageTitle = 'Slide A', Park = '[[Waterpark]]', SortDate = '2026-09-04', Prec = '1' },
				{ PageTitle = 'Slide B', Park = '[[Waterpark]]', SortDate = '2026-09-04', Prec = '1' },
			},
		},
		parkDates = { { PageTitle = 'Waterpark', SortDate = '2026-09-04', Prec = '1' } },
	})
	runWithMock(m.fn, function()
		local rows = Milestones.forScope(Scope.new(), { event = 'opened', collapseIntoPark = true })
		self:assertEquals('Waterpark', pages(rows))
		self:assertEquals('Slide A,Slide B', pages(rows[1].collapsedRows))
	end)
end

function suite:testInYearReadsTheEventColumn()
	local m = mock({})
	runWithMock(m.fn, function()
		Milestones.forScope(Scope.new(), { event = 'closed', inYear = 2023 })
	end)
	-- The year it certainly closed in, so both of its bounds.
	for i, t in ipairs({ 'Amusement_Parks', 'Roller_Coasters' }) do
		self:assertStringContains('YEAR(' .. t .. '.Closed_Earliest) >= 2023', m.calls[i].args.where, true)
		self:assertStringContains('YEAR(' .. t .. '.Closed_Latest) <= 2023', m.calls[i].args.where, true)
		self:assertNotStringContains('.Opened', m.calls[i].args.where, true)
	end
end

function suite:testTablesLimitsWhatIsAsked()
	local m = mock({})
	runWithMock(m.fn, function()
		Milestones.forScope(Scope.new(), { event = 'opened', tables = { 'Rides', 'Amusement_Parks' } })
	end)
	self:assertEquals(2, #m.calls)
	self:assertEquals('Amusement_Parks', m.calls[1].tables)
	self:assertEquals('Rides', m.calls[2].tables)
end

return suite
