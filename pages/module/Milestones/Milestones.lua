--[[
	Module:Milestones

	Dated events in a scope, merged across tables and ordered: what opened
	recently, what is opening soon, what opened or closed on this day in any
	year, which articles were written last. A product's `kind` is its class
	('coaster' for a coaster product), so `family` is what tells it from the
	attraction.

	Replaces Module:Upcoming, and the query halves of Module:NewAndUpcoming and
	Module:OnThisDay, which each carried their own copy of the precision rules,
	the tie-breaks and the park-day collapse.

	Render-free, per the Module:ParkRoster contract.

	Rules held here so that every surface agrees:

	* A DATE IS ONLY AS GOOD AS ITS PRECISION. Cargo keeps a year-only "2027" as
	  2027-01-01 with __precision 3 (0 date+time, 1 day, 2 month). Every row
	  carries its precision; `precision = 'day'` keeps only dates known to the
	  day, which any question about a particular day needs.
	* TIES BREAK ON PRECISION, THEN PAGE. Among equal dates the firm one leads,
	  so a genuine 1 January is never buried among the year-only dates stored
	  as 1 January.
	* AN ATTRACTION OPENING WITH ITS PARK IS THE PARK'S NEWS. `collapseIntoPark`
	  drops it and counts it on the park row. Matched on date AND precision:
	  a park known to the year and a coaster known to that 1 January are not
	  one event. Creation never collapses: a park and its rides written up on
	  the same afternoon are separate articles, each new.
	* "FUTURE" IS THE DATABASE'S CLOCK, via CURDATE(), for every caller.
	* A VAGUE DATE IS FUTURE UNTIL ITS PERIOD ENDS. Something due in "2027" is
	  still due in June, though Cargo stores it as 1 January. Soonest first
	  orders by the end of the period too, so the firm dates in a year come
	  before the ones that name only the year.
	* A VAGUE OPENING IS READ BY ITS BOUNDS, on a table that stores them
	  (Scope.dateBounds). "Late 2028" is due until the end of 2028. "2026 or
	  later" has no end, so it is never overdue and never soon: it is its own
	  `when`, 'openEnded'.

	See design-system/DR-004-scoped-aggregates.md §11.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')
local Scope = require('Module:Scope')
local FuzzyDate = require('Module:FuzzyDate')

local Milestones = {}

--- Which column each event reads, and which families it can be asked of. A
--- stint has no Opening, and is not an article of its own to have been created.
--- Firms and products have no Opened or Opening, but they are articles.
local EVENTS = {
	opened	= { column = 'Opened',  families = { 'park', 'attraction', 'stint' } },
	closed	= { column = 'Closed',  families = { 'park', 'attraction', 'stint' } },
	opening = { column = 'Opening', families = { 'park', 'attraction' } },
	created = { column = '_creationDate', families = { 'park', 'attraction', 'company', 'product' } },
}

--- Parks first, so a park and its attractions on one date read park-first
--- before the sort has anything to say about it.
local FAMILY_ORDER = { park = 1, attraction = 2, stint = 3, company = 4, product = 5 }

--- The columns each family carries, beyond the title, Name and date. Products
--- have no place at all and Manufacturers no Park: naming a column a table
--- lacks kills the whole query.
local FAMILY_FIELDS = {
	attraction = { 'Location', 'State', 'Country', 'Image', 'Park' },
	park	   = { 'Location', 'State', 'Country', 'Image' },
	stint	   = { 'Location', 'State', 'Country', 'Park', 'Owner' },
	company	   = { 'Country', 'Image' },
	product	   = { 'Manufacturer', 'Image' },
}

local DEFAULT_FETCH = 10

--------------------------------------------------------------------------------
-- Queries
--------------------------------------------------------------------------------

--- Table-qualified throughout, so the joined `created` query reuses it as is.
---
--- No precision column here: Cargo rejects a table-qualified Foo__precision in
--- a SELECT list (it accepts one in a WHERE), so it is appended unqualified,
--- which is unambiguous because only the `created` query joins, and it has none.
local function selectFields(entry, event, extra, bounded, listed)
	local t = entry.name
	local dateTable = event == 'created' and '_pageData' or t
	local fields = {
		t .. '._pageTitle=PageTitle',
		t .. '.Name=Name',
		dateTable .. '.' .. EVENTS[event].column .. '=SortDate',
	}
	for _, col in ipairs(FAMILY_FIELDS[entry.family]) do
		table.insert(fields, t .. '.' .. col .. '=' .. col)
	end
	if event == 'closed' then
		table.insert(fields, t .. '.Opened=OpenedOn')
		-- An uncertain opening ("1971 or earlier") still bounds how long it ran.
		if Scope.dateBounds(t, 'Opened') then
			table.insert(fields, t .. '.Opened_EDTF=OpenedEdtf')
			table.insert(fields, t .. '.Opened_Latest=OpenedLatest')
		end
	end
	for _, col in ipairs(extra or {}) do
		table.insert(fields, t .. '.' .. col .. '=X_' .. col)
	end
	if bounded then
		table.insert(fields, t .. '.' .. EVENTS[event].column .. '_EDTF=Edtf')
		table.insert(fields, t .. '.' .. EVENTS[event].column .. '_Earliest=Earliest')
	end
	if listed then
		table.insert(fields, t .. '.' .. EVENTS[event].column .. '_Latest=Latest')
	end
	local out = table.concat(fields, ',')
	if event ~= 'created' then
		out = out .. ',' .. EVENTS[event].column .. '__precision=Prec'
	end
	return out
end

--- Whether a query lists openings by their bounds: what is due, overdue, open
--- ended or undated. Only on a table that has them.
local function listsBounds(entry, event, opts)
	return event == 'opening' and opts.when ~= nil and opts.inYear == nil
		and Scope.dateBounds(entry.name, 'Opening')
end

--- Whether a query reads the date's bounds as well as the Date column: to list
--- openings, or to ask which year a date falls in, where "Summer 2022"
--- certainly counts for 2022 though it has no exact date. Every other question
--- needs a real date.
local function readsBounds(entry, event, opts)
	return listsBounds(entry, event, opts) or (opts.inYear ~= nil and event ~= 'created'
		and Scope.dateBounds(entry.name, EVENTS[event].column))
end

--- Each `when` of an opening in terms of its bounds. Every row is in exactly
--- one: an exact date has bounds too, and only an open end has no latest day.
local LISTED = {
	future	  = '%s_Latest >= CURDATE()',
	overdue	  = '%s_Latest < CURDATE()',
	openEnded = '%s_EDTF IS NOT NULL AND %s_Latest IS NULL',
	undated	  = '%s_EDTF IS NULL',
}

--- Not over yet, as SQL. Cargo refuses LAST_DAY(), so the current month and
--- year are matched by their parts.
local function notOver(col, event)
	local firm = col .. ' >= CURDATE()'
	if event == 'created' then return firm end
	local thisYear = 'YEAR(' .. col .. ') = YEAR(CURDATE())'
	return '(' .. firm
		.. ' OR (' .. col .. '__precision = 2 AND ' .. thisYear
		.. ' AND MONTH(' .. col .. ') = MONTH(CURDATE()))'
		.. ' OR (' .. col .. '__precision = 3 AND ' .. thisYear .. '))'
end

--- Whether the rows are wanted soonest first, which orders by period end.
local function soonestFirst(event, opts)
	return event ~= 'created' and opts.when == 'future' and opts.order == 'asc'
end

--- Period-end order as SQL, matching periodEnd() below: a table is cut to
--- `fetch` rows before the merge, so it has to put the same rows first.
local function soonestOrder(t, col)
	return table.concat({
		'YEAR(' .. col .. ') ASC',
		col .. '__precision = 3 ASC',
		'MONTH(' .. col .. ') ASC',
		col .. '__precision = 2 ASC',
		col .. ' ASC',
		t .. '._pageTitle ASC',
	}, ', ')
end

--- The same order where the bounds are stored: the narrowest date leads among
--- those ending together. An open end has no last day, so its first ranks it.
local function listedOrder(t, col, opts)
	if opts.when == 'openEnded' then
		return col .. '_Earliest ASC, ' .. t .. '._pageTitle ASC'
	end
	return col .. '_Latest ASC, ' .. col .. '_Earliest DESC, ' .. t .. '._pageTitle ASC'
end

--- The last day a date can mean. Only ever compared, so every month ends on
--- the 31st.
local function periodEnd(date, precision)
	if precision == '3' then return date:sub(1, 4) .. '-12-31' end
	if precision == '2' then return date:sub(1, 7) .. '-31' end
	return date:sub(1, 10)
end

local function buildWhere(scope, entry, event, opts)
	local t = entry.name
	local listed = listsBounds(entry, event, opts) and LISTED[opts.when]
	local col = t .. '.' .. EVENTS[event].column
	local parts = {}
	if event == 'created' then
		table.insert(parts, scope:filter(t, t))
		col = '_pageData._creationDate'
	else
		table.insert(parts, scope:filter(t))
		if listed then
			table.insert(parts, (listed:gsub('%%s', col)))
		elseif opts.when == 'undated' then
			table.insert(parts, '(' .. col .. ' IS NULL OR ' .. col .. ' = "")')
		elseif not opts.inYear then
			-- inYear below says the date is there, bounds or not.
			table.insert(parts, col .. ' IS NOT NULL')
		end
	end
	if opts.precision == 'day' and event ~= 'created' then
		table.insert(parts, col .. '__precision <= 1')
	end
	if listed then
		-- Said above, by the bounds.
	elseif opts.when == 'past' then
		table.insert(parts, col .. ' <= CURDATE()')
		if opts.withinYears then
			table.insert(parts, string.format('%s >= DATE_SUB(CURDATE(), INTERVAL %d YEAR)',
				col, tonumber(opts.withinYears) or 1))
		end
	elseif opts.when == 'future' then
		table.insert(parts, notOver(col, event))
	elseif opts.when == 'overdue' then
		table.insert(parts, 'NOT ' .. notOver(col, event))
	end
	if opts.statuses then
		local arms = {}
		for _, s in ipairs(opts.statuses) do
			table.insert(arms, cargoUtils.buildValueMatchClause(t .. '.Status', s))
		end
		table.insert(parts, '(' .. table.concat(arms, ' OR ') .. ')')
	end
	if opts.on then
		table.insert(parts, string.format('MONTH(%s) = %d AND DAYOFMONTH(%s) = %d',
			col, opts.on.month, col, opts.on.day))
	end
	-- Not Scope's `year`: that dimension is Opened, and a closing year has to
	-- read Closed. The event decides the column; this only picks the year.
	if opts.inYear and event == 'created' then
		table.insert(parts, string.format('YEAR(%s) = %d', col, opts.inYear))
	elseif opts.inYear then
		table.insert(parts, Scope.dateInYears(t, EVENTS[event].column,
			opts.inYear, opts.inYear, t .. '.'))
	end
	return table.concat(parts, ' AND ')
end

local function run(opts, ...)
	if opts.safe then
		local ok, result = pcall(cargo.query, ...)
		return (ok and type(result) == 'table') and result or {}
	end
	return cargo.query(...)
end

--- A stint row names a page whose type and current name live in the attraction
--- tables. One lookup per table for the whole set, not a three-way join, which
--- in Cargo is a LEFT JOIN and brings phantom rows with it.
local function resolveStints(rows, opts)
	local pages, seen = {}, {}
	for _, row in ipairs(rows) do
		if row.stint and not seen[row.page] then
			seen[row.page] = true
			table.insert(pages, row.page)
		end
	end
	if #pages == 0 then return end

	local found = {}
	for _, entry in ipairs(Scope.new():tables({ attractionsOnly = true })) do
		local fields = { '_pageName=Page', 'Name=Name' }
		local extra = opts.fields and opts.fields(entry.name) or {}
		for _, col in ipairs(extra) do table.insert(fields, col .. '=X_' .. col) end
		local result = run(opts, entry.name, table.concat(fields, ','), {
			where = '_pageName IN (' .. cargoUtils.quoteList(pages) .. ') AND _pageNamespace = 0',
			groupBy = '_pageID',
			limit = #pages,
		})
		for _, r in ipairs(result) do
			if r.Page and not found[r.Page] then
				local x = {}
				for _, col in ipairs(extra) do x[col] = r['X_' .. col] end
				found[r.Page] = { entry = entry, name = r.Name, extra = x }
			end
		end
	end

	for _, row in ipairs(rows) do
		local hit = row.stint and found[row.page]
		if hit then
			row.kind, row.table, row.label = hit.entry.kind, hit.entry.name, hit.entry.label
			row.currentName = hit.name
			row.name = row.name or cargoUtils.cleanName(hit.name) and hit.name or nil
			row.extra = hit.extra
		end
	end
end

--- The park a row names, as MediaWiki writes the title: underscores are
--- spaces and the first letter is capital. A bare name is taken as written.
--- None for a creation, which never collapses.
local function parkTitleOf(row)
	if row.kind == 'park' or row.event == 'created' then return nil end
	local raw = cargoUtils.extractLinkTarget(row.park) or cargoUtils.cleanName(row.park)
	local title = raw and mw.title.new(raw)
	return title and title.prefixedText or raw
end

--- Each row's park as the page it resolves to, so a ride linking its park
--- through a redirect or a working name still folds into the park's row.
--- One lookup for the whole set.
local function parkTitles(rows, opts)
	local named, titles, seen = {}, {}, {}
	for i, row in ipairs(rows) do
		local title = parkTitleOf(row)
		if title then
			named[i] = title
			if not seen[title] then
				seen[title] = true
				table.insert(titles, title)
			end
		end
	end
	local resolved = {}
	if #titles > 0 then
		if opts.safe then
			local ok, result = pcall(cargoUtils.resolvePageTitles, titles)
			resolved = ok and result or {}
		else
			resolved = cargoUtils.resolvePageTitles(titles)
		end
	end
	for i, title in pairs(named) do named[i] = resolved[title] or title end
	return named
end

--- Drop the attractions whose date is their park's date for the same event,
--- counting them on the park row when it is present, and keeping them there
--- as `collapsedRows` for a caller that names them.
---
--- The park table is asked directly rather than read off the rows already
--- merged in: those are capped at a fetch's worth, so a collapse built on them
--- would quietly stop working exactly when a list filled up.
local function collapseIntoPark(rows, opts)
	local parkOf = parkTitles(rows, opts)
	local byEvent = {}
	for i, row in ipairs(rows) do
		local title = parkOf[i]
		if title then
			byEvent[row.event] = byEvent[row.event] or { titles = {}, seen = {} }
			local set = byEvent[row.event]
			if not set.seen[title] then
				set.seen[title] = true
				table.insert(set.titles, title)
			end
		end
	end

	-- As EDTF, which holds the precision and tells "Late 2028" from "2028".
	local function stamp(edtf, date, precision)
		if edtf and edtf ~= '' then return edtf end
		return FuzzyDate.fromCargo(date, precision)
	end

	local parkStamps = {}
	for event, set in pairs(byEvent) do
		local col = EVENTS[event].column
		local edtf = event == 'opening' and Scope.dateBounds('Amusement_Parks', col)
			and col .. '_EDTF=Edtf,' or ''
		local result = run(opts, 'Amusement_Parks',
			'_pageTitle=PageTitle,' .. col .. '=SortDate,' .. edtf .. col .. '__precision=Prec', {
				where = '_pageTitle IN (' .. cargoUtils.quoteList(set.titles) .. ')'
					.. ' AND _pageNamespace = 0',
				groupBy = '_pageID',
				limit = #set.titles,
			})
		parkStamps[event] = {}
		for _, r in ipairs(result) do
			if r.PageTitle then parkStamps[event][r.PageTitle] = stamp(r.Edtf, r.SortDate, r.Prec) end
		end
	end

	local parkRows = {}
	for _, row in ipairs(rows) do
		if row.kind == 'park' then parkRows[row.event .. '\0' .. row.page] = row end
	end

	local kept = {}
	for i, row in ipairs(rows) do
		local title = parkOf[i]
		local parkStamp = title and parkStamps[row.event] and parkStamps[row.event][title]
		if parkStamp and parkStamp == stamp(row.edtf, row.date, row.precision) then
			local park = parkRows[row.event .. '\0' .. title]
			if park then
				park.collapsed = (park.collapsed or 0) + 1
				park.collapsedRows = park.collapsedRows or {}
				table.insert(park.collapsedRows, row)
			end
		else
			table.insert(kept, row)
		end
	end
	return kept
end

--------------------------------------------------------------------------------
-- Public
--------------------------------------------------------------------------------

--- @param scope table	a Module:Scope instance
--- @param opts table
---		   event|events	 'opened', 'closed', 'opening', 'created' (or a list)
---		   when			 'past' or 'future'; a month or a year is future until
---						 it ends. 'overdue' is a date whose whole period has
---						 gone, 'undated' no date at all, by page title, and
---						 'openEnded' an opening like "2026 or later" (no rows
---						 from a table without bounds)
---		   statuses		 only rows in these statuses, as written in Status
---		   withinYears	 with when = 'past', how far back
---		   on			 `{ month, day }`: that day in any year
---		   inYear		 a year: the event's own column falls in it
---		   precision	 'day' keeps only dates known to the day
---		   stints		 include past-location stints ('opened'/'closed' only)
---		   tables		 table names to ask, of those the scope applies to;
---						 parks collapse only when Amusement_Parks is among them
---		   collapseIntoPark  never applied to 'created' rows
---		   order		 'desc' (default) or 'asc'; 'asc' with when = 'future'
---						 is soonest first, by the end of each date's period
---		   fetch		 rows asked of each table (default 10); a caller that
---						 drops rows after the merge must fetch past what it shows
---		   limit		 rows returned after the merge; omit for all
---		   fields		 function(tableName) -> extra columns, returned in row.extra
---		   safe			 pcall every query: a failure costs rows, never the page
--- @return table[]	 `{ event, kind, family, table, label, stint, page, name,
---			park, owner, manufacturer, location, state, country, image, date, precision, edtf,
---			opened, openedLatest, extra, collapsed, collapsedRows }`. For a
---			closing, `openedLatest` is the latest an uncertain opening can be. With `inYear`, a date
---			certainly in that year but not exact comes back as its earliest day
---			at year precision, with `edtf` saying what was written. So does an
---			opening listed by `when`, with `earliest` and `latest` as well.
function Milestones.forScope(scope, opts)
	checkType('Module:Milestones.forScope', 1, scope, 'table')
	checkType('Module:Milestones.forScope', 2, opts, 'table')

	local events = opts.events or { opts.event }
	local rows = {}

	for _, event in ipairs(events) do
		local spec = EVENTS[event]
		if not spec then error('Module:Milestones: unknown event ' .. tostring(event)) end

		local families = {}
		for _, f in ipairs(spec.families) do
			if f ~= 'stint' or opts.stints then table.insert(families, f) end
		end
		local entries = scope:tables({ families = families, names = opts.tables })
		if opts.when == 'openEnded' then
			-- Without bounds nothing can say a date has no end.
			local bounded = {}
			for _, e in ipairs(entries) do
				if listsBounds(e, event, opts) then table.insert(bounded, e) end
			end
			entries = bounded
		end
		for i, e in ipairs(entries) do e.index = i end
		table.sort(entries, function(a, b)
			if FAMILY_ORDER[a.family] ~= FAMILY_ORDER[b.family] then
				return FAMILY_ORDER[a.family] < FAMILY_ORDER[b.family]
			end
			return a.index < b.index
		end)

		for _, entry in ipairs(entries) do
			local t = entry.name
			local listed = listsBounds(entry, event, opts)
			local extra = (entry.family ~= 'stint' and opts.fields) and opts.fields(t) or nil
			local tables = event == 'created' and (t .. ',_pageData') or t
			local qualified = (event == 'created' and '_pageData._creationDate' or (t .. '.' .. spec.column))
			local bounded = readsBounds(entry, event, opts)
			local orderBy = (bounded and ('COALESCE(' .. qualified .. ', ' .. qualified .. '_Earliest)') or qualified)
				.. (opts.order == 'asc' and ' ASC' or ' DESC')
			if event ~= 'created' and opts.order == 'asc' then
				orderBy = orderBy .. ', ' .. qualified .. '__precision ASC'
			end
			if soonestFirst(event, opts) then orderBy = soonestOrder(t, qualified) end
			if listed and (soonestFirst(event, opts) or opts.when == 'openEnded') then
				orderBy = listedOrder(t, qualified, opts)
			end
			if opts.when == 'undated' then orderBy = t .. '._pageTitle ASC' end
			local args = {
				where = buildWhere(scope, entry, event, opts),
				groupBy = entry.family == 'stint' and (t .. '._pageID,' .. t .. '.Ordering') or (t .. '._pageID'),
				orderBy = orderBy,
				limit = opts.fetch or DEFAULT_FETCH,
			}
			if event == 'created' then args.join = t .. '._pageID = _pageData._pageID' end

			for _, r in ipairs(run(opts, tables, selectFields(entry, event, extra, bounded, listed), args)) do
				local x = {}
				for _, col in ipairs(extra or {}) do x[col] = r['X_' .. col] end
				-- No exact date, but certainly this year ("Summer 2022"): it
				-- reads as the year, as a year-only date does.
				local date, precision = r.SortDate, r.Prec
				if (date == nil or date == '') and r.Earliest and r.Earliest ~= '' then
					date, precision = r.Earliest, '3'
				elseif (date == nil or date == '') and r.Latest and r.Latest ~= '' then
					date, precision = r.Latest, '3'
				end
				table.insert(rows, {
					event = event,
					kind = entry.kind,
					family = entry.family,
					table = t,
					label = entry.label,
					stint = entry.family == 'stint',
					page = r.PageTitle,
					name = r.Name ~= '' and r.Name or nil,
					park = r.Park,
					owner = r.Owner,
					manufacturer = r.Manufacturer,
					location = r.Location,
					state = r.State,
					country = r.Country,
					image = r.Image,
					date = date,
					precision = precision,
					-- EDTF as written, where the query read it.
					edtf = r.Edtf ~= '' and r.Edtf or nil,
					earliest = listed and r.Earliest ~= '' and r.Earliest or nil,
					latest = r.Latest ~= '' and r.Latest or nil,
					opened = r.OpenedOn,
					-- The latest an uncertain, non-approximate opening can be.
					openedLatest = (r.OpenedEdtf and r.OpenedEdtf ~= '' and not r.OpenedEdtf:find('[~?]')
						and r.OpenedLatest ~= '') and r.OpenedLatest or nil,
					extra = x,
				})
			end
		end
	end

	if opts.stints then resolveStints(rows, opts) end

	-- Cargo dates come back as 'YYYY-MM-DD[ HH:MM:SS]', so a string comparison
	-- is a date comparison.
	local asc = opts.order == 'asc'
	table.sort(rows, function(a, b)
		local da, db = a.date or '', b.date or ''
		if soonestFirst(a.event, opts) then da = a.latest or periodEnd(da, a.precision) end
		if soonestFirst(b.event, opts) then db = b.latest or periodEnd(db, b.precision) end
		if da ~= db then
			if asc then return da < db end
			return da > db
		end
		if soonestFirst(a.event, opts) then
			local sa, sb = a.earliest or a.date or '', b.earliest or b.date or ''
			if sa ~= sb then return sa > sb end
		end
		local pa, pb = a.precision or '', b.precision or ''
		if pa ~= pb then return pa < pb end
		return (a.page or '') < (b.page or '')
	end)

	-- Collapsing before the truncation, not after: a list meant to show ten
	-- things would otherwise show fewer for no reason the reader can see.
	if opts.collapseIntoPark then rows = collapseIntoPark(rows, opts) end

	if opts.limit and #rows > opts.limit then
		for i = #rows, opts.limit + 1, -1 do rows[i] = nil end
	end
	return rows
end

Milestones.EVENTS = EVENTS

return Milestones
