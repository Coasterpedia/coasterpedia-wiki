-- Module:ValueTally/testcases
-- ScribuntoUnit test suite for Module:ValueTally.

local ScribuntoUnit = require("Module:ScribuntoUnit")
local suite			= ScribuntoUnit.new()
local ValueTally	= require("Module:ValueTally")
local Scope			= require("Module:Scope")

local realCargoQuery = mw.ext.cargo.query

local function runWithMock(mockFn, fn)
	mw.ext.cargo.query = mockFn
	local ok, err = pcall(fn)
	mw.ext.cargo.query = realCargoQuery
	if not ok then error(err, 0) end
end

--- Rows per table, recording every call.
local function tableMock(byTable)
	local state = { calls = {} }
	state.fn = function(tables, fields, args)
		table.insert(state.calls, { tables = tables, fields = fields, args = args })
		return byTable[tables:match('^[^,]+')] or {}
	end
	return state
end

function suite:testMergesAcrossTablesOnDisplayText()
	local mock = tableMock({
		Roller_Coasters = { { Value = 'USA', N = '10' } },
		Rides = { { Value = '[[USA]]', N = '5' }, { Value = 'Germany', N = '7' } },
	})
	runWithMock(mock.fn, function()
		local rows = ValueTally.forScope(Scope.new(), 'Country', { tables = { 'Roller_Coasters', 'Rides' } })
		self:assertEquals(2, #rows)
		self:assertEquals('USA', rows[1].value)
		self:assertEquals(15, rows[1].total)
		self:assertEquals(10, rows[1].counts.coaster)
		self:assertEquals(5, rows[1].counts.ride)
		self:assertEquals('Germany', rows[2].value)
	end)
end

function suite:testFoldFalseKeepsStoredSpellingsApart()
	local mock = tableMock({ Rides = { { Value = '[[USA]]', N = '5' }, { Value = 'USA', N = '2' } } })
	runWithMock(mock.fn, function()
		local rows = ValueTally.forScope(Scope.new(), 'Country', { tables = { 'Rides' }, fold = false })
		self:assertEquals(2, #rows)
		self:assertEquals('[[USA]]', rows[1].raw)
	end)
end

function suite:testOnlyNamedTablesAreAsked()
	local mock = tableMock({})
	runWithMock(mock.fn, function()
		ValueTally.forScope(Scope.new(), 'Category1', { tables = { 'Rides' } })
	end)
	self:assertEquals(1, #mock.calls)
	self:assertEquals('Rides', mock.calls[1].tables)
end

function suite:testPlainColumnGuardsBlanksUnlessAsked()
	local mock = tableMock({})
	runWithMock(mock.fn, function()
		ValueTally.forScope(Scope.new(), 'Category1', { tables = { 'Rides' } })
		ValueTally.forScope(Scope.new(), 'Category1', { tables = { 'Rides' }, blank = true })
	end)
	self:assertStringContains("Category1 != ''", mock.calls[1].args.where, true)
	self:assertNotStringContains("Category1 != ''", mock.calls[2].args.where, true)
	self:assertStringContains('_pageNamespace = 0', mock.calls[2].args.where, true)
end

function suite:testAlsoCountsAPageUnderEachColumnsValue()
	local calls = {}
	runWithMock(function(tables, fields)
		table.insert(calls, fields)
		if fields:find('^Category1=') then return { { Value = 'Kiddie', N = '9' }, { Value = 'Spinning', N = '4' } } end
		return { { Value = 'Spinning', N = '7' } }
	end, function()
		local rows = ValueTally.forScope(Scope.new(), 'Category1', { tables = { 'Rides' }, also = { 'Category2' } })
		self:assertEquals(2, #rows)
		self:assertEquals('Spinning', rows[1].value)
		self:assertEquals(11, rows[1].total)
		self:assertEquals(11, rows[1].counts.ride)
	end)
	self:assertEquals(2, #calls)
end

function suite:testListColumnJoinsTheHelperTable()
	local mock = tableMock({ Water_Slides = { { Value = 'Body', N = '3' }, { Value = 'Tube', N = '2' } } })
	runWithMock(mock.fn, function()
		local rows = ValueTally.forScope(Scope.new(), 'Class', { tables = { 'Water_Slides' }, list = true })
		self:assertEquals(2, #rows)
	end)
	local call = mock.calls[1]
	self:assertEquals('Water_Slides,Water_Slides__Class', call.tables)
	self:assertEquals('Water_Slides._ID = Water_Slides__Class._rowID', call.args.join)
	-- A list field is virtual: IS NOT NULL against it kills the whole query.
	self:assertNotStringContains('Class IS NOT NULL', call.args.where, true)
	self:assertStringContains('Water_Slides._pageNamespace = 0', call.args.where, true)
end

function suite:testScopeReachesTheQuery()
	local mock = tableMock({})
	runWithMock(mock.fn, function()
		ValueTally.forScope(Scope.new({ country = 'Germany' }), 'Category1', { tables = { 'Rides' } })
	end)
	self:assertStringContains('Country = "Germany"', mock.calls[1].args.where, true)
end

function suite:testOrderByValueAndLimit()
	local mock = tableMock({ Rides = { { Value = 'b', N = '9' }, { Value = 'a', N = '1' }, { Value = 'c', N = '5' } } })
	runWithMock(mock.fn, function()
		local rows = ValueTally.forScope(Scope.new(), 'Category1', { tables = { 'Rides' }, order = 'value', limit = 2 })
		self:assertEquals(2, #rows)
		self:assertEquals('a', rows[1].value)
		self:assertEquals('b', rows[2].value)
	end)
end

return suite
