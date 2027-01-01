-- Module:Counts/testcases
-- ScribuntoUnit test suite for Module:Counts.
-- Run via [[Special:BlankPage/ScribuntoConsole]] or the ScribuntoUnit test runner.

local ScribuntoUnit = require("Module:ScribuntoUnit")
local suite			= ScribuntoUnit.new()
local Counts		= require("Module:Counts")
local Scope			= require("Module:Scope")

local realCargoQuery = mw.ext.cargo.query

local function runWithMock(mockFn, fn)
	mw.ext.cargo.query = mockFn
	local ok, err = pcall(fn)
	mw.ext.cargo.query = realCargoQuery
	if not ok then error(err, 0) end
end

local function fixtureMock(fixtures)
	local state = { calls = {} }
	state.fn = function(tableName, fields, args)
		table.insert(state.calls, { table = tableName, fields = fields, args = args or {} })
		return fixtures[tableName] or {}
	end
	return state
end

local function byKind(rows)
	local out = {}
	for _, r in ipairs(rows) do out[r.kind] = r end
	return out
end

local function fixtures()
	return {
		Roller_Coasters = {
			{ Value = 'Operating', N = '207' },
			{ Value = 'Defunct', N = '26' },
			{ Value = 'Under construction', N = '11' },
		},
		Rides = { { Value = 'Operating', N = '800' } },
		Water_Slides = { { Value = 'operating', N = '334' } },
		Amusement_Parks = { { Value = 'Operating', N = '134' }, { Value = 'Defunct', N = '6' } },
	}
end

-- ---------------------------------------------------------------------------

function suite:testOneEntryPerTableInVocabularyOrder()
	local mock = fixtureMock(fixtures())
	runWithMock(mock.fn, function()
		local rows = Counts.forScope(Scope.new())
		self:assertEquals(4, #rows)
		self:assertEquals('coaster', rows[1].kind)
		self:assertEquals('ride', rows[2].kind)
		self:assertEquals('slide', rows[3].kind)
		self:assertEquals('park', rows[4].kind)
	end)
end

function suite:testTotalsAndLifecycleSplit()
	local mock = fixtureMock(fixtures())
	runWithMock(mock.fn, function()
		local coaster = byKind(Counts.forScope(Scope.new())).coaster
		self:assertEquals(244, coaster.total)
		self:assertEquals(207, coaster.byGroup.live)
		self:assertEquals(11, coaster.byGroup.transit)
		self:assertEquals(26, coaster.byGroup.ended)
	end)
end

function suite:testPartsAlwaysSumToTheTotal()
	-- Status.group is a total function, so this holds for any input -- including
	-- the statuses below, which are blank, unknown to the vocabulary, and
	-- oddly cased.
	local mock = fixtureMock({
		Roller_Coasters = {
			{ Value = 'Operating', N = '5' },
			{ Value = '', N = '3' },
			{ Value = 'Rumoured', N = '2' },
			{ Value = 'UNDER CONSTRUCTION', N = '4' },
		},
	})
	runWithMock(mock.fn, function()
		local c = byKind(Counts.forScope(Scope.new())).coaster
		self:assertEquals(14, c.total)
		self:assertEquals(c.total, c.byGroup.live + c.byGroup.transit + c.byGroup.ended)
	end)
end

function suite:testUnknownAndBlankStatusesGroupAsEnded()
	local mock = fixtureMock({
		Roller_Coasters = { { Value = '', N = '3' }, { Value = 'Rumoured', N = '2' } },
	})
	runWithMock(mock.fn, function()
		local c = byKind(Counts.forScope(Scope.new())).coaster
		self:assertEquals(5, c.byGroup.ended)
		self:assertEquals(0, c.byGroup.live)
	end)
end

function suite:testCaseInsensitiveStatusGrouping()
	local mock = fixtureMock({ Water_Slides = { { Value = 'operating', N = '334' } } })
	runWithMock(mock.fn, function()
		self:assertEquals(334, byKind(Counts.forScope(Scope.new())).slide.byGroup.live)
	end)
end

function suite:testEveryGroupKeyIsPresentEvenAtZero()
	-- A renderer must never have to test for nil.
	local mock = fixtureMock({ Rides = { { Value = 'Operating', N = '1' } } })
	runWithMock(mock.fn, function()
		local r = byKind(Counts.forScope(Scope.new())).ride
		self:assertEquals(0, r.byGroup.transit)
		self:assertEquals(0, r.byGroup.ended)
	end)
end

function suite:testTableLabelsComeThrough()
	local mock = fixtureMock(fixtures())
	runWithMock(mock.fn, function()
		local rows = byKind(Counts.forScope(Scope.new()))
		self:assertEquals('Water slides', rows.slide.plural)
		self:assertEquals('Roller coaster', rows.coaster.label)
		self:assertEquals('Water_Slides', rows.slide.table)
	end)
end

function suite:testAttractionsOnlyDropsParks()
	local mock = fixtureMock(fixtures())
	runWithMock(mock.fn, function()
		self:assertEquals(3, #Counts.forScope(Scope.new(), { attractionsOnly = true }))
	end)
end

function suite:testManufacturerScopeExcludesParks()
	local mock = fixtureMock(fixtures())
	runWithMock(mock.fn, function()
		for _, row in ipairs(Counts.forScope(Scope.new({ manufacturer = 'Mack Rides' }))) do
			self:assertNotStringContains('park', row.kind, true)
		end
	end)
end

function suite:testScopeClauseAndNamespaceGuardReachTheQuery()
	local mock = fixtureMock(fixtures())
	runWithMock(mock.fn, function()
		Counts.forScope(Scope.new({ country = 'Germany' }))
	end)
	local seen = false
	for _, call in ipairs(mock.calls) do
		if call.table == 'Roller_Coasters' then
			seen = true
			self:assertStringContains('Country = "Germany"', call.args.where, true)
			self:assertStringContains('AND _pageNamespace = 0', call.args.where, true)
			self:assertEquals('Status', call.args.groupBy)
		end
	end
	self:assertEquals(true, seen)
end

function suite:testOneQueryPerTable()
	local mock = fixtureMock(fixtures())
	runWithMock(mock.fn, function() Counts.forScope(Scope.new()) end)
	self:assertEquals(4, #mock.calls)
end

function suite:testTotalForOneKind()
	local mock = fixtureMock(fixtures())
	runWithMock(mock.fn, function()
		self:assertEquals(244, Counts.totalFor(Scope.new(), 'coaster'))
		self:assertEquals(0, Counts.totalFor(Scope.new(), 'nonsense'))
	end)
end

function suite:testByStatusIsRawAndLowerCased()
	runWithMock(fixtureMock(fixtures()).fn, function()
		local c = byKind(Counts.forScope(Scope.new())).coaster
		self:assertEquals(207, c.byStatus['operating'])
		self:assertEquals(11, c.byStatus['under construction'])
		self:assertEquals(218, Counts.sum(c, { 'operating', 'under construction' }))
	end)
end

function suite:testTablesOptionNarrowsTheQueries()
	local mock = fixtureMock(fixtures())
	runWithMock(mock.fn, function()
		self:assertEquals(1, #Counts.forScope(Scope.new(), { tables = { 'Rides' } }))
	end)
	self:assertEquals(1, #mock.calls)
	self:assertEquals('Rides', mock.calls[1].table)
end

function suite:testProductFamily()
	local mock = fixtureMock({})
	runWithMock(mock.fn, function()
		Counts.forScope(Scope.new(), { families = { 'product' } })
	end)
	self:assertEquals(3, #mock.calls)
	self:assertEquals('Roller_Coaster_Products', mock.calls[1].table)
end

function suite:testTotalForReusesRowsInHand()
	local mock = fixtureMock(fixtures())
	local rows
	runWithMock(mock.fn, function() rows = Counts.forScope(Scope.new()) end)
	local calls = #mock.calls
	runWithMock(mock.fn, function()
		self:assertEquals(140, Counts.totalFor(Scope.new(), 'park', rows))
	end)
	self:assertEquals(calls, #mock.calls)
end

return suite
