-- Module:ManufacturerTally/testcases
-- ScribuntoUnit test suite for Module:ManufacturerTally.
-- Run via [[Special:BlankPage/ScribuntoConsole]] or the ScribuntoUnit test runner.

local ScribuntoUnit = require("Module:ScribuntoUnit")
local suite			= ScribuntoUnit.new()
local Tally			= require("Module:ManufacturerTally")
local Scope			= require("Module:Scope")

-- ---------------------------------------------------------------------------
-- Cargo mock
--
-- The tally is nothing but query-then-fold, so every test here drives it
-- through a fake mw.ext.cargo.query keyed by table name. Both the module and
-- Module:CargoUtils call cargo.query(...) fresh each time, so replacing the
-- .query FUNCTION on the shared table reaches both. Always restore, even on
-- the failure path.
-- ---------------------------------------------------------------------------

local realCargoQuery = mw.ext.cargo.query

local function runWithMock(mockFn, fn)
	mw.ext.cargo.query = mockFn
	local ok, err = pcall(fn)
	mw.ext.cargo.query = realCargoQuery
	if not ok then error(err, 0) end
end

--- Mock serving `fixtures` by table name and recording every call made.
--- @param fixtures table  tableName -> rows
--- @return table  `{ fn = <query function>, calls = <list> }`
local function fixtureMock(fixtures)
	local state = { calls = {} }
	state.fn = function(tableName, fields, args)
		table.insert(state.calls, { table = tableName, args = args or {} })
		return fixtures[tableName] or {}
	end
	return state
end

--- Index rows by target for assertions that do not care about position.
local function byTarget(rows)
	local out = {}
	for _, r in ipairs(rows) do out[r.target] = r end
	return out
end

-- Shared fixture: the live Germany shape, reduced.
local function germanyFixtures()
	return {
		Roller_Coasters = {
			{ Value = '[[Mack Rides]]', N = '32' },
			{ Value = '[[Zierer]]', N = '29' },
			-- The wiki really does carry this second spelling as its own row.
			{ Value = '[[Mack Rides|Mack Rides GmbH & Co KG]]', N = '1' },
		},
		Rides = {
			{ Value = '[[HUSS Park Attractions]]', N = '100' },
			{ Value = '[[Mack Rides]]', N = '97' },
			{ Value = '[[Mack Rides]] / [[Ihle]]', N = '5' },
		},
		Water_Slides = {
			{ Value = '[[Wiegand]]', N = '61' },
			{ Value = '[[Maurer Söhne]]', N = '4' },
			{ Value = '[[Maurer Rides]]', N = '6' },
		},
		_pageData = {
			{ Title = 'Maurer Söhne', PageName = 'Maurer Rides' },
			{ Title = 'Maurer Rides', PageName = 'Maurer Rides' },
		},
		-- The live wiki really does call this page's subject something else.
		Manufacturers = {
			{ Page = 'Mack Rides', Name = 'Mack Rides' },
			{ Page = 'Maurer Rides', Name = 'Maurer Rides GmbH' },
		},
	}
end

-- ---------------------------------------------------------------------------
-- Merging across tables
-- ---------------------------------------------------------------------------

function suite:testMergesAcrossTables()
	-- The whole reason this module exists: asked one table at a time, Mack
	-- Rides is 32 and fourth. Merged, it is first by a wide margin.
	local mock = fixtureMock(germanyFixtures())
	runWithMock(mock.fn, function()
		local rows = Tally.forScope(Scope.new())
		self:assertEquals('Mack Rides', rows[1].target)
		self:assertEquals(135, rows[1].total)
		self:assertEquals('HUSS Park Attractions', rows[2].target)
	end)
end

function suite:testPerKindSplitIsKept()
	-- A renderer needs the split to draw a stacked bar; the merge must not
	-- flatten it away.
	local mock = fixtureMock(germanyFixtures())
	runWithMock(mock.fn, function()
		local mack = byTarget(Tally.forScope(Scope.new()))['Mack Rides']
		self:assertEquals(33, mack.counts.coaster)
		self:assertEquals(102, mack.counts.ride)
		self:assertEquals(0, mack.counts.slide)
	end)
end

function suite:testSortedByTotalDescending()
	local mock = fixtureMock(germanyFixtures())
	runWithMock(mock.fn, function()
		local rows = Tally.forScope(Scope.new())
		for i = 2, #rows do
			self:assertEquals(true, rows[i - 1].total >= rows[i].total)
		end
	end)
end

-- ---------------------------------------------------------------------------
-- Folding
-- ---------------------------------------------------------------------------

function suite:testPipedDisplayTextFoldsToItsTarget()
	local mock = fixtureMock(germanyFixtures())
	runWithMock(mock.fn, function()
		local rows = byTarget(Tally.forScope(Scope.new()))
		self:assertEquals(nil, rows['Mack Rides GmbH & Co KG'])
	end)
end

function suite:testSlashJoinedValueCountsForEveryFirm()
	-- Manufacturer is a slash-joined String, not a Cargo list, so one row can
	-- contribute its count to more than one firm.
	local mock = fixtureMock(germanyFixtures())
	runWithMock(mock.fn, function()
		self:assertEquals(5, byTarget(Tally.forScope(Scope.new()))['Ihle'].total)
	end)
end

function suite:testRedirectsFoldIntoTheirTarget()
	local mock = fixtureMock(germanyFixtures())
	runWithMock(mock.fn, function()
		local rows = byTarget(Tally.forScope(Scope.new()))
		self:assertEquals(10, rows['Maurer Rides'].total)
		self:assertEquals(nil, rows['Maurer Söhne'])
	end)
end

function suite:testUnlinkedManufacturerStillTallies()
	-- Dropping a bare-text manufacturer would silently lose rows.
	local mock = fixtureMock({ Rides = { { Value = 'Unlinked Firm', N = '3' } } })
	runWithMock(mock.fn, function()
		local rows = Tally.forScope(Scope.new())
		self:assertEquals('Unlinked Firm', rows[1].target)
		self:assertEquals(3, rows[1].total)
	end)
end

function suite:testTiesBreakOnName()
	-- An unstable ranking would churn the parser cache on every re-render.
	local mock = fixtureMock({
		Roller_Coasters = { { Value = '[[B]]', N = '5' }, { Value = '[[A]]', N = '5' } },
	})
	runWithMock(mock.fn, function()
		self:assertEquals('A', Tally.forScope(Scope.new())[1].target)
	end)
end

-- ---------------------------------------------------------------------------
-- Display names
-- ---------------------------------------------------------------------------

function suite:testDisplayNameComesFromTheManufacturerArticle()
	-- The page is [[Maurer Rides]]; the article calls the firm Maurer Rides GmbH.
	-- A row has to carry both: the target to link to, the name to print.
	local mock = fixtureMock(germanyFixtures())
	runWithMock(mock.fn, function()
		local row = byTarget(Tally.forScope(Scope.new()))['Maurer Rides']
		self:assertEquals('Maurer Rides', row.target)
		self:assertEquals('Maurer Rides GmbH', row.display)
	end)
end

function suite:testDisplayFallsBackToThePageTitle()
	-- A redlinked manufacturer, or one whose article carries no infobox, has no
	-- Manufacturers row. It must keep its title rather than render blank.
	local mock = fixtureMock(germanyFixtures())
	runWithMock(mock.fn, function()
		self:assertEquals('Ihle', byTarget(Tally.forScope(Scope.new()))['Ihle'].display)
	end)
end

function suite:testDisplayIsAlwaysSet()
	local mock = fixtureMock(germanyFixtures())
	runWithMock(mock.fn, function()
		for _, row in ipairs(Tally.forScope(Scope.new())) do
			self:assertEquals('string', type(row.display))
		end
	end)
end

function suite:testNamesCanBeSkipped()
	local mock = fixtureMock(germanyFixtures())
	runWithMock(mock.fn, function()
		local rows = Tally.forScope(Scope.new(), { names = false })
		self:assertEquals('Maurer Rides', byTarget(rows)['Maurer Rides'].display)
	end)
	for _, call in ipairs(mock.calls) do
		self:assertNotStringContains('Manufacturers', call.table, true)
	end
end

function suite:testNamingCostsOneQueryAndRunsAfterTheLimit()
	-- Bounded by what is shown, not by the size of the scope.
	local mock = fixtureMock(germanyFixtures())
	runWithMock(mock.fn, function()
		Tally.forScope(Scope.new(), { limit = 2 })
	end)
	local naming = {}
	for _, call in ipairs(mock.calls) do
		if call.table == 'Manufacturers' then table.insert(naming, call) end
	end
	self:assertEquals(1, #naming)
	self:assertEquals('2', naming[1].args.limit)
end

-- ---------------------------------------------------------------------------
-- Querying
-- ---------------------------------------------------------------------------

function suite:testLimitAppliesAfterTheMerge()
	-- Taking a top N per table before merging would rank wrongly.
	local mock = fixtureMock({
		Roller_Coasters = {
			{ Value = '[[A]]', N = '9' }, { Value = '[[B]]', N = '8' }, { Value = '[[C]]', N = '7' },
		},
	})
	runWithMock(mock.fn, function()
		self:assertEquals(2, #Tally.forScope(Scope.new(), { limit = 2 }))
	end)
end

function suite:testNeverQueriesTheParkTable()
	local mock = fixtureMock({ Roller_Coasters = { { Value = '[[A]]', N = '1' } } })
	runWithMock(mock.fn, function()
		Tally.forScope(Scope.new())
	end)
	for _, call in ipairs(mock.calls) do
		self:assertNotStringContains('Amusement_Parks', call.table, true)
	end
end

function suite:testEveryAttractionQueryIsNamespaceGuarded()
	local mock = fixtureMock({ Roller_Coasters = { { Value = '[[A]]', N = '1' } } })
	runWithMock(mock.fn, function()
		Tally.forScope(Scope.new())
	end)
	local attraction = { Roller_Coasters = true, Rides = true, Water_Slides = true }
	for _, call in ipairs(mock.calls) do
		if attraction[call.table] then
			self:assertStringContains('_pageNamespace = 0', call.args.where or '', true)
		end
	end
end

function suite:testScopeClauseReachesTheQuery()
	local fixtures = { Roller_Coasters = { { Value = '[[A]]', N = '1' } } }
	local mock = fixtureMock(fixtures)
	runWithMock(mock.fn, function()
		Tally.forScope(Scope.new({ country = 'Germany' }))
	end)
	local seen = false
	for _, call in ipairs(mock.calls) do
		if call.table == 'Roller_Coasters' then
			seen = true
			self:assertStringContains('Country = "Germany"', call.args.where, true)
			self:assertStringContains('AND _pageNamespace = 0', call.args.where, true)
		end
	end
	self:assertEquals(true, seen)
end

function suite:testGroupsByManufacturer()
	local mock = fixtureMock({ Roller_Coasters = { { Value = '[[A]]', N = '1' } } })
	runWithMock(mock.fn, function()
		Tally.forScope(Scope.new())
	end)
	for _, call in ipairs(mock.calls) do
		if call.table == 'Roller_Coasters' then
			self:assertEquals('Manufacturer', call.args.groupBy)
		end
	end
end

return suite
