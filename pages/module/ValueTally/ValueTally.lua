--[[
	Module:ValueTally

	Group a plain or list-valued column across the scoped tables: ride types,
	slide classes, parks by country, a product's installations by restraint.

	Module:LinkTally's sibling. That one is for columns holding wikilinks, where
	a row belongs to the page the link resolves to; this one is for columns
	holding values, where a row belongs to the value as written.

	Render-free, per the Module:ParkRoster contract.

	See design-system/DR-004-scoped-aggregates.md §11.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')

local ValueTally = {}

--- Per-table ceiling. Merging needs every value, not a pre-merge top N.
local QUERY_LIMIT = 500

--- A Cargo list field cannot be grouped the plain way. It is virtual, so the
--- IS NULL / != '' guard is rejected outright and takes the whole query with it;
--- and grouping on it buckets "Body#Tube" apart from "Body" rather than counting
--- it under both. The helper table holds one row per member, which is the grain
--- being asked about -- so a slide offering two classes counts under each, and
--- the totals exceed the number of slides.
local function listQuery(scope, tableName, column, blank)
	local helper = tableName .. '__' .. column
	local where = scope:filter(tableName, tableName)
	if not blank then where = where .. ' AND ' .. helper .. "._value != ''" end
	return cargo.query(tableName .. ',' .. helper, helper .. '._value=Value, COUNT(*)=N', {
		join = tableName .. '._ID = ' .. helper .. '._rowID',
		where = where,
		groupBy = helper .. '._value',
		orderBy = 'N DESC',
		limit = tostring(QUERY_LIMIT),
	})
end

local function plainQuery(scope, tableName, column, blank)
	local where = scope:filter(tableName)
	if not blank then
		where = where .. ' AND ' .. column .. ' IS NOT NULL AND ' .. column .. " != ''"
	end
	return cargo.query(tableName, column .. '=Value, COUNT(DISTINCT _pageID)=N', {
		where = where,
		groupBy = column,
		orderBy = 'N DESC',
		limit = tostring(QUERY_LIMIT),
	})
end

--- @param scope table	a Module:Scope instance
--- @param column string
--- @param opts table  `tables` (required: names; the column must exist on each,
---		   because an unknown field kills the query silently), and optionally
---		   `list` (the column is a Cargo list field), `blank` (count rows with
---		   no value, as value ''), `fold` (false groups on the raw string rather
---		   than its cleaned display text), `order` ('count', the default, or
---		   'value'), `limit`, `also` (further columns holding more values of
---		   the same kind, such as Category2 to Category4: a page counts under
---		   each value it has, so the totals exceed the number of pages).
--- @return table[]	 `{ value, raw, total, counts = { [kind] = n } }`. `value` is
---			the display text, `raw` the first stored spelling seen.
function ValueTally.forScope(scope, column, opts)
	checkType('Module:ValueTally.forScope', 1, scope, 'table')
	checkType('Module:ValueTally.forScope', 2, column, 'string')
	checkType('Module:ValueTally.forScope', 3, opts, 'table')
	checkType('Module:ValueTally.forScope', 3, opts.tables, 'table')

	local fold = opts.fold ~= false
	local byKey, order = {}, {}

	for _, entry in ipairs(scope:tables({ families = { 'attraction', 'park', 'product' }, names = opts.tables })) do
		local query = opts.list and listQuery or plainQuery
		local columns = { column }
		for _, extra in ipairs(opts.also or {}) do table.insert(columns, extra) end
		for _, from in ipairs(columns) do
			for _, row in ipairs(query(scope, entry.name, from, opts.blank)) do
				local raw = row.Value or ''
				-- Folding strips markup so "[[Mirror Maze]]" and "Mirror Maze" are one
				-- value. A plain column holds no link targets, so there is nothing
				-- here for DR-004 §5's rule against folding links to protect.
				local key = fold and (cargoUtils.cleanName(raw) or '') or raw
				local bucket = byKey[key]
				if not bucket then
					bucket = { value = key, raw = raw, total = 0, counts = {} }
					byKey[key] = bucket
					table.insert(order, bucket)
				end
				local n = tonumber(row.N) or 0
				bucket.counts[entry.kind] = (bucket.counts[entry.kind] or 0) + n
				bucket.total = bucket.total + n
			end
		end
	end

	table.sort(order, function(a, b)
		if opts.order ~= 'value' and a.total ~= b.total then return a.total > b.total end
		return a.value < b.value
	end)

	if opts.limit and #order > opts.limit then
		for i = #order, opts.limit + 1, -1 do order[i] = nil end
	end
	return order
end

return ValueTally
