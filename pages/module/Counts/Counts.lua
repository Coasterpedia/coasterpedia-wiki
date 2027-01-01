--[[
    Module:Counts

    How many attractions of each type a scope holds, split by status.

    Render-free, per the Module:ParkRoster contract. One query per table: the
    counts and the status split come back together, because grouping by Status
    answers both at once.

    `byStatus` is the raw split and the one to reach for. How statuses bundle
    depends on the question -- "can I ride it" is operating alone, "can I
    photograph it" takes standing but not operating too, a chart wants its
    biggest slices and an Other -- so the bucketing belongs to the page asking
    (DR-004 §11). `byGroup` is Module:Status.group's answer -- the colour group, not a
    reader's question: its 'transit' is mostly standing but not operating and
    its 'ended' takes unknown. Nothing labels counts with it any more.

    See design-system/DR-004-scoped-aggregates.md §4 and §11.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local Status = require('Module:Status')

local Counts = {}

--- Distinct Status values per table is a short list, but a scope can hold
--- hundreds. Ordering by count keeps the cap harmless.
local QUERY_LIMIT = 500

--------------------------------------------------------------------------------

--- @param scope table  a Module:Scope instance
--- @param opts table|nil  `attractionsOnly`, `families` and `tables` (names),
---         passed to Scope:tables().
--- @return table[]  one entry per applicable table, in vocabulary order:
---         `{ kind, table, label, plural, total, byStatus, byGroup = { live,
---         transit, ended } }`. `byStatus` is keyed by the lower-cased status,
---         '' for none. `byGroup` always carries all three keys, zero included,
---         so a renderer never has to test for nil.
function Counts.forScope(scope, opts)
	checkType('Module:Counts.forScope', 1, scope, 'table')
	checkType('Module:Counts.forScope', 2, opts, 'table', true)
	opts = opts or {}

	local out = {}
	for _, entry in ipairs(scope:tables({
		attractionsOnly = opts.attractionsOnly, families = opts.families, names = opts.tables,
	})) do
		local rows = cargo.query(entry.name, 'Status=Value, COUNT(DISTINCT _pageID)=N', {
			where = scope:filter(entry.name),
			groupBy = 'Status',
			orderBy = 'N DESC',
			limit = tostring(QUERY_LIMIT),
		})

		local byStatus = {}
		local byGroup = { live = 0, transit = 0, ended = 0 }
		local total = 0
		for _, row in ipairs(rows) do
			local n = tonumber(row.N) or 0
			local key = (row.Value or ''):match('^%s*(.-)%s*$'):lower()
			byStatus[key] = (byStatus[key] or 0) + n
			-- A blank or unrecognised status groups as 'ended', which is what
			-- Status.group already answers -- no special case needed here.
			local group = Status.group(row.Value)
			byGroup[group] = (byGroup[group] or 0) + n
			total = total + n
		end

		table.insert(out, {
			kind = entry.kind,
			table = entry.name,
			label = entry.label,
			plural = entry.plural,
			total = total,
			byStatus = byStatus,
			byGroup = byGroup,
		})
	end

	return out
end

--- Sum `byStatus` over the statuses a question names.
--- @param row table  one entry from forScope
--- @param statuses string[]  lower-case status names
--- @return number
function Counts.sum(row, statuses)
	local n = 0
	for _, s in ipairs(statuses) do n = n + (row.byStatus[s] or 0) end
	return n
end

--- The single number for one kind, when a caller wants a headline rather than
--- the whole set.
--- @param scope table
--- @param kind string  'coaster', 'ride', 'slide' or 'park'
--- @param rows table[]|nil  a forScope result already in hand, to avoid asking again
--- @return number  0 when the scope does not reach that table.
function Counts.totalFor(scope, kind, rows)
	checkType('Module:Counts.totalFor', 1, scope, 'table')
	checkType('Module:Counts.totalFor', 2, kind, 'string')
	for _, row in ipairs(rows or Counts.forScope(scope)) do
		if row.kind == kind then return row.total end
	end
	return 0
end

return Counts
