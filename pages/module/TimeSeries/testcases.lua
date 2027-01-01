-- Module:TimeSeries/testcases
-- ScribuntoUnit test suite for Module:TimeSeries.

local ScribuntoUnit = require("Module:ScribuntoUnit")
local suite			= ScribuntoUnit.new()
local TimeSeries	= require("Module:TimeSeries")
local Scope			= require("Module:Scope")

local realCargoQuery = mw.ext.cargo.query

local function runWithMock(mockFn, fn)
	mw.ext.cargo.query = mockFn
	local ok, err = pcall(fn)
	mw.ext.cargo.query = realCargoQuery
	if not ok then error(err, 0) end
end

local function recorder(byTable)
	local state = { calls = {} }
	state.fn = function(tables, fields, args)
		table.insert(state.calls, { tables = tables, fields = fields, args = args })
		return byTable[tables] or {}
	end
	return state
end

function suite:testDecadesPerTableAndSortedPeriods()
	local mock = recorder({
		Roller_Coasters = { { Period = '2000', N = '4' }, { Period = '1990', N = '2' } },
		Rides = { { Period = '1980', N = '1' } },
	})
	runWithMock(mock.fn, function()
		local out = TimeSeries.forScope(Scope.new(), { attractionsOnly = true })
		self:assertEquals(3, #out.series)
		self:assertEquals('coaster', out.series[1].kind)
		self:assertEquals(4, out.series[1].counts[2000])
		self:assertEquals(1, out.series[2].counts[1980])
		self:assertDeepEquals({ 1980, 1990, 2000 }, out.periods)
	end)
	self:assertStringContains('FLOOR(YEAR(Opened)/10)*10=Period', mock.calls[1].fields, true)
	self:assertStringContains('Opened IS NOT NULL', mock.calls[1].args.where, true)
	self:assertStringContains('_pageNamespace = 0', mock.calls[1].args.where, true)
end

function suite:testYearPeriodAndOtherColumn()
	local mock = recorder({})
	runWithMock(mock.fn, function()
		TimeSeries.forScope(Scope.new(), { column = 'Closed', period = 'year', tables = { 'Amusement_Parks' } })
	end)
	self:assertEquals(1, #mock.calls)
	self:assertStringContains('YEAR(Closed)=Period', mock.calls[1].fields, true)
end

function suite:testScopeReachesTheQuery()
	local mock = recorder({})
	runWithMock(mock.fn, function()
		TimeSeries.forScope(Scope.new({ country = 'Germany' }), { tables = { 'Rides' } })
	end)
	self:assertStringContains('Country = "Germany"', mock.calls[1].args.where, true)
end

return suite
