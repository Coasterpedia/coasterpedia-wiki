--[[
	Module:Roster

	Every attraction and park in a scope, one row each, for a surface small
	enough to list them rather than count and rank them: the sparse country page.

	Render-free, per the Module:ParkRoster contract. One query per table. Not
	Module:ParkRoster, which is keyed on one park page and walks its past
	locations; this takes any Scope and reads current rows only.

	`measured` is answered here so a renderer never has to know which table has
	which measurement columns. It is nil for parks, which have none to lack.

	See design-system/DR-004-scoped-aggregates.md §11.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local Records = require('Module:Records')
local Scope = require('Module:Scope')

local Roster = {}

--- A roster is for small scopes. The cap only stops a caller that got the scope
--- wrong from pulling a whole table.
local DEFAULT_LIMIT = 50

--- Columns beyond the shared set, asked for where the table has them. Which
--- tables have which is Module:Scope's registry: an unknown field kills the
--- whole query silently.
local OPTIONAL = { 'Park', 'Owner', 'Manufacturer', 'Category1', 'Closed' }

local function extraColumns(tableName)
	local entry = Scope.entry(tableName)
	if not entry then return nil end
	local out = {}
	for _, col in ipairs(OPTIONAL) do
		if entry.columns[col] then table.insert(out, col) end
	end
	return out
end

local function emptyToNil(v)
	if v == nil or v == '' then return nil end
	return v
end

--- The metric column of every measurement Module:Records ranks on a table, less
--- the counts and the years: an inversion count is not a dimension, and nor is
--- the opening year that ranks the oldest (an expression no alias can carry).
local function metricColumns(tableName)
	local out = {}
	for _, m in ipairs(Records.MEASURES[tableName] or {}) do
		if m.unit ~= 'count' and m.unit ~= 'year' then table.insert(out, m.metric) end
	end
	return out
end

--- @param scope table	a Module:Scope instance
--- @param opts table|nil  `attractionsOnly` and `tables` (names), passed to
---		   Scope:tables(); `limit` rows per table, 50 by default.
--- @return table[]	 one entry per table holding at least one row, in vocabulary
---			order: `{ kind, table, label, plural, rows = { { page, name, park,
---			owner, location, status, opened, openedPrecision, openedEdtf, opening,
---			openingPrecision, openingEdtf, closed, closedEdtf, image, manufacturer,
---			category, measured } } }`. The `…Edtf` fields are the date as written
---			(A9), set also when it is uncertain and the date itself is empty.
---			Blank fields come back nil. Rows are ordered by page name.
function Roster.forScope(scope, opts)
	checkType('Module:Roster.forScope', 1, scope, 'table')
	checkType('Module:Roster.forScope', 2, opts, 'table', true)
	opts = opts or {}

	local out = {}
	for _, entry in ipairs(scope:tables({ attractionsOnly = opts.attractionsOnly, names = opts.tables })) do
		local extra = extraColumns(entry.name)
		if extra then
			local fields = {
				'_pageName=Page', 'Name=Name', 'Location=Location', 'Status=Status',
				'Opened=Opened', 'Opening=Opening', 'Image=Image',
			}
			local hasClosed = false
			for _, col in ipairs(extra) do
				table.insert(fields, col .. '=' .. col)
				if col == 'Closed' then hasClosed = true end
			end
			if Scope.dateBounds(entry.name, 'Opened') then
				table.insert(fields, 'Opened_EDTF=OpenedEdtf')
			end
			if Scope.dateBounds(entry.name, 'Opening') then
				table.insert(fields, 'Opening_EDTF=OpeningEdtf')
			end
			if hasClosed and Scope.dateBounds(entry.name, 'Closed') then
				table.insert(fields, 'Closed_EDTF=ClosedEdtf')
			end
			local metrics = metricColumns(entry.name)
			for _, col in ipairs(metrics) do table.insert(fields, col .. '=M_' .. col) end
			-- Unqualified and last: Cargo takes a precision column in a SELECT
			-- list only in this form.
			table.insert(fields, 'Opened__precision=OpenedPrecision')
			table.insert(fields, 'Opening__precision=OpeningPrecision')

			local result = cargo.query(entry.name, table.concat(fields, ','), {
				where = scope:filter(entry.name),
				orderBy = '_pageName',
				limit = tostring(opts.limit or DEFAULT_LIMIT),
			})

			-- A page carrying two infoboxes stores two rows; it is one entry.
			local rows, seen = {}, {}
			for _, r in ipairs(result) do
				if r.Page and r.Page ~= '' and not seen[r.Page] then
					seen[r.Page] = true
					local measured
					if #metrics > 0 then
						measured = false
						for _, col in ipairs(metrics) do
							if (tonumber(r['M_' .. col]) or 0) > 0 then measured = true break end
						end
					end
					table.insert(rows, {
						page = r.Page,
						name = emptyToNil(r.Name),
						park = emptyToNil(r.Park),
						owner = emptyToNil(r.Owner),
						location = emptyToNil(r.Location),
						status = emptyToNil(r.Status),
						opened = emptyToNil(r.Opened),
						openedPrecision = emptyToNil(r.OpenedPrecision),
						openedEdtf = emptyToNil(r.OpenedEdtf),
						opening = emptyToNil(r.Opening),
						openingPrecision = emptyToNil(r.OpeningPrecision),
						openingEdtf = emptyToNil(r.OpeningEdtf),
						closed = emptyToNil(r.Closed),
						closedEdtf = emptyToNil(r.ClosedEdtf),
						image = emptyToNil(r.Image),
						manufacturer = emptyToNil(r.Manufacturer),
						category = emptyToNil(r.Category1),
						measured = measured,
					})
				end
			end

			if #rows > 0 then
				table.insert(out, {
					kind = entry.kind, table = entry.name,
					label = entry.label, plural = entry.plural, rows = rows,
				})
			end
		end
	end

	return out
end

return Roster
