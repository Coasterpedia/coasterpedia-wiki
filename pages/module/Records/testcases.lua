-- Module:Records/testcases
-- ScribuntoUnit test suite for Module:Records.
-- Run: python3 tools/test_lua.py Records

local ScribuntoUnit = require("Module:ScribuntoUnit")
local suite			= ScribuntoUnit.new()
local Records		= require("Module:Records")
local Scope			= require("Module:Scope")

local realCargoQuery = mw.ext.cargo.query

local function runWithMock(mockFn, fn)
	Records._resetStatusCache()
	mw.ext.cargo.query = mockFn
	local ok, err = pcall(fn)
	mw.ext.cargo.query = realCargoQuery
	if not ok then error(err, 0) end
end

--- Serves the distinct-status lookup and the per-measure record query apart,
--- since they hit the same table with different fields.
local function recordMock(statuses, rowsByMeasure)
	local state = { calls = {} }
	state.fn = function(tableName, fields, args)
		table.insert(state.calls, { table = tableName, fields = fields, args = args or {} })
		if fields == 'Status=Value' then
			local out = {}
			for _, v in ipairs(statuses) do table.insert(out, { Value = v }) end
			return out
		end
		for column, rows in pairs(rowsByMeasure) do
			if fields:find(column .. ' = Raw', 1, true) then return rows end
		end
		return {}
	end
	return state
end

--- The queries that rank a measure. Records also looks the winners up again by name
--- for their other details, and that query has an order of its own.
local function rankingCalls(mock)
	local out = {}
	for _, call in ipairs(mock.calls) do
		if call.args.orderBy and call.fields:find(' = Raw', 1, true) then table.insert(out, call) end
	end
	assert(#out > 0, 'no ranking query was made')
	return out
end

local STATUSES = { 'Operating', 'Defunct', 'Under construction', '' }

local function coasterRows()
	return {
		Height = { { Page = 'Top Thrill 2', Name = 'Top Thrill 2', Park = '[[Cedar Point]]',
					 Status = 'Operating', Units = 'imperial', Raw = '420', Value = '128' } },
		Speed  = { { Page = 'Top Thrill 2', Name = 'Top Thrill 2', Park = '[[Cedar Point]]',
					 Status = 'Operating', Units = 'imperial', Raw = '120', Value = '193' } },
		Track_Inversions = { { Page = 'The Smiler', Name = 'The Smiler', Park = '[[Alton Towers]]',
							   Status = 'Operating', Units = '', Raw = '14', Value = '14' } },
	}
end

local function byKey(rows)
	local out = {}
	for _, r in ipairs(rows) do out[r.key] = r end
	return out
end

-- ---------------------------------------------------------------------------
-- Ranking
-- ---------------------------------------------------------------------------

function suite:testRankingIsOnTheMetricColumn()
	-- The whole point. Height is feet in the USA and metres in Germany, so
	-- ordering on it ranks nonsense across any scope wider than one country.
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		Records.forScope(Scope.new(), { table = 'Roller_Coasters', measures = { 'height' } })
	end)
	for _, call in ipairs(rankingCalls(mock)) do
		self:assertEquals('Height_Metric DESC, _pageName ASC', call.args.orderBy)
	end
end

function suite:testRowCarriesBothTheMetricAndTheEnteredValue()
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		local rows = Records.forScope(Scope.new(), { table = 'Roller_Coasters', measures = { 'height' } })
		local entry = rows[1].entries[1]
		self:assertEquals(128, entry.value)	  -- metric, what the order means
		self:assertEquals(420, entry.raw)	  -- what the article said
		self:assertEquals('imperial', entry.units)
		self:assertEquals('Top Thrill 2', entry.name)
		self:assertEquals('[[Cedar Point]]', entry.park)
	end)
end

function suite:testUnitlessMeasureUsesOneColumnForBoth()
	-- Track_Inversions_Metric does not exist, which is why the pair is spelled
	-- out in the registry rather than derived by appending '_Metric'.
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		local rows = Records.forScope(Scope.new(), { table = 'Roller_Coasters', measures = { 'inversions' } })
		self:assertEquals('count', rows[1].unit)
		self:assertEquals(14, rows[1].entries[1].value)
	end)
	for _, call in ipairs(rankingCalls(mock)) do
		self:assertEquals('Track_Inversions DESC, _pageName ASC', call.args.orderBy)
	end
end

function suite:testNullAndZeroMeasurementsAreExcluded()
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		Records.forScope(Scope.new(), { table = 'Roller_Coasters', measures = { 'height' } })
	end)
	for _, call in ipairs(rankingCalls(mock)) do
		self:assertStringContains('Height_Metric IS NOT NULL', call.args.where, true)
		self:assertStringContains('Height_Metric > 0', call.args.where, true)
	end
end

function suite:testShuttlesAreExcludedFromCoasterHeightOnly()
	-- A shuttle's height is a launch tower, not a lift hill. Shuttle sits in
	-- Category2-4 on the live table, so all four columns are checked.
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		Records.forScope(Scope.new(), { table = 'Roller_Coasters', measures = { 'height', 'speed' } })
	end)
	for _, call in ipairs(mock.calls) do
		if call.args.orderBy == 'Height_Metric DESC, _pageName ASC' then
			for i = 1, 4 do
				self:assertStringContains('Category' .. i .. ' NOT LIKE "%Shuttle%"', call.args.where, true)
			end
			self:assertStringContains('Category4 IS NULL OR', call.args.where, true)
		elseif call.args.orderBy == 'Speed_Metric DESC, _pageName ASC' then
			self:assertNotStringContains('Shuttle', call.args.where, true)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Lifecycle
-- ---------------------------------------------------------------------------

function suite:testDefaultLifecycleIsLive()
	-- "Tallest" means tallest now: a defunct holder must not outrank a
	-- standing one.
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		Records.forScope(Scope.new(), { table = 'Roller_Coasters', measures = { 'height' } })
	end)
	for _, call in ipairs(rankingCalls(mock)) do
		self:assertStringContains('Status IN ("Operating")', call.args.where, true)
		self:assertNotStringContains('Defunct', call.args.where, true)
	end
end

function suite:testEndedIncludesTheBlankStatusArm()
	-- Status.group answers 'ended' for a blank status, but a blank has no name
	-- to match on, so that arm is spelled out.
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		Records.forScope(Scope.new(),
			{ table = 'Roller_Coasters', measures = { 'height' }, lifecycle = 'ended' })
	end)
	for _, call in ipairs(rankingCalls(mock)) do
		self:assertStringContains('Defunct', call.args.where, true)
		self:assertStringContains('Status IS NULL OR Status = ""', call.args.where, true)
	end
end

function suite:testAnyLifecycleAddsNoClause()
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		Records.forScope(Scope.new(),
			{ table = 'Roller_Coasters', measures = { 'height' }, lifecycle = 'any' })
	end)
	for _, call in ipairs(rankingCalls(mock)) do
		self:assertNotStringContains('Status IN', call.args.where, true)
	end
end

function suite:testStatusLookupIsSharedAcrossMeasures()
	-- Three measures on one table, one lookup: module state lives exactly as
	-- long as one {{#invoke:}}, which is one page render.
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		Records.forScope(Scope.new(),
			{ table = 'Roller_Coasters', measures = { 'height', 'speed', 'inversions' } })
	end)
	local lookups = 0
	for _, call in ipairs(mock.calls) do
		if call.fields == 'Status=Value' then lookups = lookups + 1 end
	end
	self:assertEquals(1, lookups)
end

-- ---------------------------------------------------------------------------
-- Selection
-- ---------------------------------------------------------------------------

function suite:testMeasuresAreReturnedInTheOrderAsked()
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		local rows = Records.forScope(Scope.new(),
			{ table = 'Roller_Coasters', measures = { 'speed', 'height' } })
		self:assertEquals('speed', rows[1].key)
		self:assertEquals('height', rows[2].key)
	end)
end

function suite:testMeasureWithNoRowsIsOmitted()
	-- A scope with no coaster carrying a length has no longest coaster. The
	-- section that would have shown it simply is not there.
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		local rows = Records.forScope(Scope.new(),
			{ table = 'Roller_Coasters', measures = { 'height', 'length' } })
		self:assertEquals(1, #rows)
		self:assertEquals(nil, byKey(rows).length)
	end)
end

function suite:testUnknownMeasureKeyIsIgnored()
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		local rows = Records.forScope(Scope.new(),
			{ table = 'Roller_Coasters', measures = { 'height', 'nonsense' } })
		self:assertEquals(1, #rows)
	end)
end

function suite:testTableWithNoMeasuresYieldsNothing()
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		self:assertEquals(0, #Records.forScope(Scope.new(), { table = 'Amusement_Parks' }))
	end)
end

function suite:testScopeThatDoesNotApplyYieldsNothing()
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		-- A park scope does reach coasters; a table outside the registry does not.
		self:assertEquals(0, #Records.forScope(Scope.new(), { table = 'Nonsense' }))
	end)
end

function suite:testMeasuresForDescribesATable()
	local slides = Records.measuresFor('Water_Slides')
	self:assertEquals('length', slides[1].key)
	self:assertEquals('Longest', slides[1].label)
	self:assertEquals(0, #Records.measuresFor('Amusement_Parks'))
end

function suite:testRidesDiameterIsNotRankable()
	-- It has no _Metric pair, so it cannot be compared across articles.
	for _, m in ipairs(Records.measuresFor('Rides')) do
		self:assertNotStringContains('diameter', m.key, true)
	end
end

function suite:testScopeClauseReachesTheRecordQuery()
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		Records.forScope(Scope.new({ country = 'Germany' }),
			{ table = 'Roller_Coasters', measures = { 'height' } })
	end)
	for _, call in ipairs(rankingCalls(mock)) do
		self:assertStringContains('Country = "Germany"', call.args.where, true)
		self:assertStringContains('_pageNamespace = 0', call.args.where, true)
	end
end

-- ---------------------------------------------------------------------------
-- Never built
-- ---------------------------------------------------------------------------

local WITH_CANCELLED = { 'Operating', 'Defunct', 'Cancelled', '' }

function suite:testCancelledIsExcludedAtEveryLifecycle()
	-- 'Cancelled' groups as ended, so without its own arm a "tallest ever
	-- built" ranking is topped by a project that was never built.
	for _, lifecycle in ipairs({ 'live', 'ended', 'any' }) do
		local mock = recordMock(WITH_CANCELLED, coasterRows())
		runWithMock(mock.fn, function()
			Records.forScope(Scope.new(),
				{ table = 'Roller_Coasters', measures = { 'height' }, lifecycle = lifecycle })
		end)
		for _, call in ipairs(rankingCalls(mock)) do
			self:assertStringContains('Status NOT IN ("Cancelled")', call.args.where, true)
		end
	end
end

function suite:testNeverBuiltArmKeepsUnstatusedRows()
	-- NOT IN is NULL for a NULL status, which would drop every row that has
	-- none -- the same trap the shuttle exclusion spells out.
	local mock = recordMock(WITH_CANCELLED, coasterRows())
	runWithMock(mock.fn, function()
		Records.forScope(Scope.new(),
			{ table = 'Roller_Coasters', measures = { 'height' }, lifecycle = 'any' })
	end)
	for _, call in ipairs(rankingCalls(mock)) do
		self:assertStringContains('Status IS NULL OR Status NOT IN', call.args.where, true)
	end
end

function suite:testNoNeverBuiltArmWhenTheTableHoldsNone()
	-- STATUSES has no cancelled row, so the arm would exclude nothing.
	local mock = recordMock(STATUSES, coasterRows())
	runWithMock(mock.fn, function()
		Records.forScope(Scope.new(),
			{ table = 'Roller_Coasters', measures = { 'height' }, lifecycle = 'any' })
	end)
	for _, call in ipairs(rankingCalls(mock)) do
		self:assertNotStringContains('NOT IN', call.args.where, true)
	end
end

return suite
