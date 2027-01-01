--[[
	Module:TimeSeries

	How many of each type in a scope fall in each year or decade of a date
	column: attractions by decade opened, parks by year closed.

	Render-free, per the Module:ParkRoster contract.

	See design-system/DR-004-scoped-aggregates.md §11.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local Scope = require('Module:Scope')

local TimeSeries = {}

local WIDTH = { year = 1, decade = 10 }

--- A row counts in a period only when its date certainly falls there, so
--- "1990s" counts in the 1990s, and "c. 1995" and "1989 or earlier" count
--- nowhere (Scope.datePeriod).
---
--- @param scope table	a Module:Scope instance
--- @param opts table|nil  `column` ('Opened' by default; must be a date on
---		   every table asked), `period` ('decade' or 'year'), and the
---		   Scope:tables() options `attractionsOnly`, `families`, `tables`.
--- @return table  `{ periods = { sorted numbers }, series = { { kind, table,
---			label, plural, counts = { [period] = n } } } }`. A period no table
---			reaches is absent from `periods`; a renderer wanting a fixed axis
---			reads counts[p] or 0.
function TimeSeries.forScope(scope, opts)
	checkType('Module:TimeSeries.forScope', 1, scope, 'table')
	checkType('Module:TimeSeries.forScope', 2, opts, 'table', true)
	opts = opts or {}
	local column = opts.column or 'Opened'
	local width = WIDTH[opts.period or 'decade'] or WIDTH.decade

	local seen, periods, series = {}, {}, {}
	for _, entry in ipairs(scope:tables({
		attractionsOnly = opts.attractionsOnly, families = opts.families, names = opts.tables,
	})) do
		local index, dated = Scope.datePeriod(entry.name, column, width)
		local bucket = width == 1 and index or (index .. '*' .. width)
		local rows = cargo.query(entry.name, bucket .. '=Period, COUNT(DISTINCT _pageID)=N', {
			where = scope:filter(entry.name) .. ' AND ' .. dated,
			groupBy = 'Period',
			having = 'Period IS NOT NULL',
			limit = '500',
		})

		local counts = {}
		for _, row in ipairs(rows) do
			local p = tonumber(row.Period)
			if p then
				counts[p] = (counts[p] or 0) + (tonumber(row.N) or 0)
				if not seen[p] then seen[p] = true; table.insert(periods, p) end
			end
		end
		table.insert(series, {
			kind = entry.kind, table = entry.name,
			label = entry.label, plural = entry.plural, counts = counts,
		})
	end

	table.sort(periods)
	return { periods = periods, series = series }
end

return TimeSeries
