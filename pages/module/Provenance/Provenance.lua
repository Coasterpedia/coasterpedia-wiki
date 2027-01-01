--[[
	Module:Provenance

	Where an attraction was before where it is now, and what it was called.

	Render-free, per the Module:ParkRoster contract. Three questions:

	* previousLocations(pages): every past-location stint of each page, and the
	  latest one. An attraction's Opened is the date at its CURRENT location,
	  so "opened in 2023" holds a 1970s waltzer that changed showman that year.
	  Whether a page has stints at all is what separates new from moved, and
	  on the 2023 rides that is 119 of 253.
	* movedByYear(scope): the same test counted for every year at once, for
	  Module:YearHub.
	* renames(opts): attractions that took a new name at the same location in a
	  year, from the History rows Module:Infobox writes for nameN.

	Rules held here:

	* THE LATEST STINT IS THE LATEST CLOSED, not Ordering 1. Ordering is the
	  order the infobox lists them in, and editors do not always list newest
	  first: the Chair-O-Plane at Helter Skelter Fun Park left Raymond Richmond
	  in 2022, at Ordering 2, and a loan that ended in 2020 at Ordering 1.
	  Undated stints come after dated ones, lowest Ordering first.
	* A RENAME IS OF SOMETHING THAT HAD OPENED. Hyperia's name starts in 2023
	  after "Project Exodus", which was a working name before it opened in
	  2024. The attraction's Opened must be before the new name's Start.
	* A RENAME IS AT THE SAME LOCATION. History's Position counts per location
	  (LocationOrdering), so the previous name is Position 2 at
	  LocationOrdering 0. A name carried at a past location is a move, and
	  previousLocations answers that one.

	See design-system/DR-004-scoped-aggregates.md §11.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')
local Scope = require('Module:Scope')

local Provenance = {}

--- Pages per IN list. A year's rides are a few hundred titles; batching keeps
--- each query's WHERE a sane length.
local BATCH = 100

--- Stints read per batch. The most any page carries is in the low tens.
local STINT_LIMIT = 5000

local function run(opts, ...)
	if opts and opts.safe then
		local ok, result = pcall(cargo.query, ...)
		return (ok and type(result) == 'table') and result or {}
	end
	return cargo.query(...)
end

local function nonEmpty(value)
	if value == nil or value == '' then return nil end
	return value
end

--- The latest an uncertain opening can be, or nil when the date is approximate
--- ("c. 1975") or has no latest ("1990 or later").
local function certainLatest(row)
	local edtf = nonEmpty(row.OpenedEdtf)
	if not edtf or edtf:find('[~?]') then return nil end
	return nonEmpty(row.OpenedLatest)
end

--- Dated before undated; among dated, latest Closed first; then Ordering.
--- An uncertain closing ("1990s", "c. 1985") is dated by its bounds: this
--- orders one ride's own stints, and asserts nothing about a period.
local function laterFirst(a, b)
	local ca, cb = a.closedKey or '', b.closedKey or ''
	if (ca ~= '') ~= (cb ~= '') then return ca ~= '' end
	if ca ~= cb then return ca > cb end
	return (a.ordering or 0) < (b.ordering or 0)
end

--- Every past-location stint of each page.
---
--- @param pages string[]  page names, as Cargo's _pageName holds them
--- @param opts table|nil  `safe` to pcall every query
--- @return table  page -> `{ count, latest, stints }`, for pages with at least
---			one stint only. Each stint is `{ ordering, name, park, owner,
---			location, state, country, closed, closedEdtf, closedKey, precision }`,
---			raw wikitext as stored; `stints` is latest first.
function Provenance.previousLocations(pages, opts)
	checkType('Module:Provenance.previousLocations', 1, pages, 'table')
	checkType('Module:Provenance.previousLocations', 2, opts, 'table', true)

	local unique, seen = {}, {}
	for _, page in ipairs(pages) do
		if page and not seen[page] then
			seen[page] = true
			table.insert(unique, page)
		end
	end

	local byPage = {}
	local bounded = Scope.dateBounds(Scope.STINT_TABLE, 'Closed')
	for first = 1, #unique, BATCH do
		local batch = {}
		for i = first, math.min(first + BATCH - 1, #unique) do table.insert(batch, unique[i]) end
		local rows = run(opts, Scope.STINT_TABLE,
			'_pageName=Page,Ordering=Ordering,Name=Name,Park=Park,Owner=Owner,'
				.. 'Location=Location,State=State,Country=Country,Closed=Closed,'
				.. (bounded and 'Closed_EDTF=ClosedEdtf,Closed_Earliest=ClosedEarliest,Closed_Latest=ClosedLatest,' or '')
				.. 'Closed__precision=Prec', {
				where = '_pageName IN (' .. cargoUtils.quoteList(batch) .. ') AND _pageNamespace = 0',
				limit = STINT_LIMIT,
			})
		for _, r in ipairs(rows) do
			if r.Page then
				byPage[r.Page] = byPage[r.Page] or { stints = {} }
				table.insert(byPage[r.Page].stints, {
					ordering = tonumber(r.Ordering),
					name = nonEmpty(r.Name),
					park = nonEmpty(r.Park),
					owner = nonEmpty(r.Owner),
					location = nonEmpty(r.Location),
					state = nonEmpty(r.State),
					country = nonEmpty(r.Country),
					closed = nonEmpty(r.Closed),
					closedEdtf = nonEmpty(r.ClosedEdtf),
					-- What orders it: the exact date, else the latest it can be,
					-- else the earliest ("1990 or later").
					closedKey = nonEmpty(r.Closed) or nonEmpty(r.ClosedLatest) or nonEmpty(r.ClosedEarliest),
					precision = nonEmpty(r.Prec),
				})
			end
		end
	end

	for _, entry in pairs(byPage) do
		table.sort(entry.stints, laterFirst)
		entry.count = #entry.stints
		entry.latest = entry.stints[1]
	end
	return byPage
end

--- How many attractions of each year's Opened have a past location: moved,
--- not new. Module:TimeSeries' opened count less this is the year's new.
---
--- Joined on _pageID, never _pageName. Names compare case- and accent-blind,
--- so a name join pairs SpinOsaurus, a 2023 ride, with the stints of the
--- different page Spinosaurus. A stint is stored by its own attraction's
--- page, so the ID is exact.
---
--- Whole wiki only: Scope's clauses are unqualified, and Country, State, Park
--- and Opened are ambiguous once the stint table is joined.
---
--- @param scope table  an empty Module:Scope
--- @param opts table|nil  `tables` to keep; `safe`
--- @return table  table name -> { [year] = n }
function Provenance.movedByYear(scope, opts)
	checkType('Module:Provenance.movedByYear', 1, scope, 'table')
	checkType('Module:Provenance.movedByYear', 2, opts, 'table', true)
	opts = opts or {}
	if not scope:isEmpty() then
		error('Module:Provenance.movedByYear: whole wiki only; a scoped count needs qualified Scope clauses')
	end

	local out = {}
	for _, entry in ipairs(scope:tables({ attractionsOnly = true, names = opts.tables })) do
		local counts = {}
		-- The year Module:TimeSeries counts the same row in, so YearHub's
		-- "new" (opened less moved) subtracts like from like.
		local period, dated = Scope.datePeriod(entry.name, 'Opened', 1, 'A.')
		for _, r in ipairs(run(opts, entry.name .. '=A,' .. Scope.STINT_TABLE .. '=P',
			period .. '=Period,COUNT(DISTINCT A._pageID)=N', {
				join = 'A._pageID = P._pageID',
				where = scope:filter(entry.name, 'A') .. ' AND ' .. dated .. ' AND P._pageID IS NOT NULL',
				groupBy = 'Period',
				having = 'Period IS NOT NULL',
				limit = '500',
			})) do
			local year = tonumber(r.Period)
			if year then counts[year] = (counts[year] or 0) + (tonumber(r.N) or 0) end
		end
		out[entry.name] = counts
	end
	return out
end

--- Attractions of one table renamed at their current location in a year.
---
--- @param opts table  `year` and `table` (required); `safe`
--- @return table[]  `{ page, name, park, owner, location, state, country,
---			date, precision, previous = { name, start, finish,
---			startPrecision, finishPrecision } }`, by date, firm dates first.
function Provenance.renames(opts)
	checkType('Module:Provenance.renames', 1, opts, 'table')
	checkType('Module:Provenance.renames', 1, opts.table, 'string')
	local year = tonumber(opts.year)
	if not year then error('Module:Provenance.renames: a year is required') end

	local entry = Scope.entry(opts.table)
	if not entry or entry.family ~= 'attraction' then return {} end

	local current = run(opts, 'History',
		'_pageID=ID,_pageName=Page,Name=Name,Start=Start,Start__precision=Prec', {
			where = string.format('Type = "name" AND LocationOrdering = 0 AND Position = 1'
				.. ' AND YEAR(Start) = %d AND _pageNamespace = 0', year),
			limit = STINT_LIMIT,
		})
	if #current == 0 then return {} end

	local ids, byId = {}, {}
	for _, r in ipairs(current) do
		local id = tonumber(r.ID)
		if id and not byId[id] then
			byId[id] = r
			table.insert(ids, tostring(id))
		end
	end
	local idList = table.concat(ids, ',')

	local previous = {}
	for _, r in ipairs(run(opts, 'History',
		'_pageID=ID,Name=Name,Start=Start,Start__precision=StartPrec,'
			.. 'End=Finish,End__precision=FinishPrec', {
			where = 'Type = "name" AND LocationOrdering = 0 AND Position = 2'
				.. ' AND _pageID IN (' .. idList .. ')',
			limit = STINT_LIMIT,
		})) do
		local id = tonumber(r.ID)
		if id and not previous[id] then previous[id] = r end
	end

	local fields = { '_pageID=ID', '_pageName=Page', 'Name=Name', 'Park=Park',
		'Location=Location', 'State=State', 'Country=Country',
		'Opened=Opened', 'Opened__precision=OpenedPrec' }
	if entry.columns.Owner then table.insert(fields, 'Owner=Owner') end
	-- "1989 or earlier" had certainly opened by the end of 1989, though Opened
	-- is empty. The latest it can be is what a rename has to follow.
	if Scope.dateBounds(opts.table, 'Opened') then
		table.insert(fields, 'Opened_EDTF=OpenedEdtf')
		table.insert(fields, 'Opened_Latest=OpenedLatest')
	end
	local attractions = {}
	for _, r in ipairs(run(opts, opts.table, table.concat(fields, ','), {
			where = '_pageID IN (' .. idList .. ') AND _pageNamespace = 0',
			groupBy = '_pageID',
			limit = #ids,
		})) do
		local id = tonumber(r.ID)
		if id then attractions[id] = r end
	end

	local out = {}
	for _, idText in ipairs(ids) do
		local id = tonumber(idText)
		local now, before, a = byId[id], previous[id], attractions[id]
		local opened = a and (nonEmpty(a.Opened) or certainLatest(a))
		if now and before and a and opened and opened < now.Start then
			table.insert(out, {
				page = a.Page,
				name = nonEmpty(a.Name) or now.Name,
				park = nonEmpty(a.Park),
				owner = nonEmpty(a.Owner),
				location = nonEmpty(a.Location),
				state = nonEmpty(a.State),
				country = nonEmpty(a.Country),
				date = now.Start,
				precision = nonEmpty(now.Prec),
				previous = {
					name = before.Name,
					start = nonEmpty(before.Start),
					finish = nonEmpty(before.Finish),
					startPrecision = nonEmpty(before.StartPrec),
					finishPrecision = nonEmpty(before.FinishPrec),
				},
			})
		end
	end

	table.sort(out, function(a, b)
		if a.date ~= b.date then return a.date < b.date end
		local pa, pb = a.precision or '', b.precision or ''
		if pa ~= pb then return pa < pb end
		return (a.page or '') < (b.page or '')
	end)
	return out
end

return Provenance
