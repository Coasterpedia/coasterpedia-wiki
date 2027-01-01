-- Module:Provenance/testcases
-- ScribuntoUnit test suite for Module:Provenance.

local ScribuntoUnit = require("Module:ScribuntoUnit")
local suite			= ScribuntoUnit.new()
local Provenance	= require("Module:Provenance")

local realCargoQuery = mw.ext.cargo.query

local function runWithMock(mockFn, fn)
	mw.ext.cargo.query = mockFn
	local ok, err = pcall(fn)
	mw.ext.cargo.query = realCargoQuery
	if not ok then error(err, 0) end
end

function suite:testLatestIsTheLatestClosedNotOrderingOne()
	runWithMock(function()
		return {
			{ Page = 'P', Ordering = '1', Park = 'Loan park', Closed = '2020-01-01', Prec = '3' },
			{ Page = 'P', Ordering = '2', Park = 'Last showman', Closed = '2022-01-01', Prec = '3' },
			{ Page = 'P', Ordering = '3', Park = 'Undated', Closed = '', Prec = '' },
		}
	end, function()
		local h = Provenance.previousLocations({ 'P' })
		self:assertEquals('Last showman', h.P.latest.park)
		self:assertEquals('Undated', h.P.stints[3].park)
		self:assertEquals(3, h.P.count)
	end)
end

function suite:testPagesGoInBatches()
	local calls = 0
	runWithMock(function() calls = calls + 1; return {} end, function()
		local pages = {}
		for i = 1, 250 do pages[i] = 'Page ' .. i end
		Provenance.previousLocations(pages)
	end)
	self:assertEquals(3, calls)
end

function suite:testAWorkingNameBeforeOpeningIsNotARename()
	runWithMock(function(tables, fields, args)
		if tables == 'History' and args.where:find('Position = 1', 1, true) then
			return {
				{ ID = '1', Page = 'Renamed', Name = 'New', Start = '2023-01-01', Prec = '3' },
				{ ID = '2', Page = 'Hyperia', Name = 'Hyperia', Start = '2023-01-01', Prec = '3' },
			}
		elseif tables == 'History' then
			return {
				{ ID = '1', Name = 'Old', Start = '2001-01-01', Finish = '2022-01-01' },
				{ ID = '2', Name = 'Project Exodus', Start = '2022-01-01', Finish = '2023-01-01' },
			}
		end
		return {
			{ ID = '1', Page = 'Renamed', Name = 'New', Opened = '2001-01-01' },
			{ ID = '2', Page = 'Hyperia', Name = 'Hyperia', Opened = '2024-05-24' },
		}
	end, function()
		local rows = Provenance.renames({ year = 2023, table = 'Rides' })
		self:assertEquals(1, #rows)
		self:assertEquals('Old', rows[1].previous.name)
	end)
end

return suite
