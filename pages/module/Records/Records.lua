--[[
	Module:Records

	The record holders in a scope: tallest, fastest, longest, most inversions.

	Render-free, per the Module:ParkRoster contract. Each measure is one query,
	so a caller asks for the measures it will actually show.

	Two things this module exists to get right:

	* RANKING IS ALWAYS ON THE METRIC COLUMN. Every measurement is stored twice
	  -- Height as the article entered it, Height_Metric normalised -- because
	  an American coaster's Height is feet and a German one's is metres. Order
	  by the raw column and the ranking is nonsense across any scope wider than
	  one country. Both values come back on the row: the metric one is what the
	  order means, the raw one is what the article said.
	* "TALLEST" MEANS TALLEST NOW. The default lifecycle is 'live', so a defunct
	  record holder does not outrank an operating one. Asking for 'ended' or
	  'any' is how a page says "tallest ever built" -- which is a different
	  record, and worth showing beside the first.

	See design-system/DR-004-scoped-aggregates.md §4.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local Status = require('Module:Status')
local Scope = require('Module:Scope')
local cargoUtils = require('Module:CargoUtils')
local FuzzyDate = require('Module:FuzzyDate')
local CoasterTracks = require('Module:CoasterTracks')
local Continents = require('Module:Continents')

local Records = {}

--- What can be ranked, per table.
---
--- `column` is the value as entered, `metric` the normalised one the ordering
--- uses. They are the same field only where the measure carries no unit at all
--- (inversions), which is why the pair is spelled out rather than derived by
--- appending '_Metric' -- Track_Inversions_Metric does not exist.
---
--- The field names genuinely differ between tables for the same idea: a
--- coaster's or ride's drop is Tallest_Drop and a slide's is Drop_Height; a coaster's
--- length is Track_Length and a slide's is Length. Deriving them would be
--- guessing, and an unknown field kills a whole Cargo query silently.
---
--- Rides.Diameter is deliberately absent: it has no _Metric pair, so it cannot
--- be ranked comparably.
---
--- `exclude`, where present, is a WHERE arm the measure always carries.

--- A standing exclusion on a measure, declared ONCE and used two ways: as a
--- WHERE arm, and as a predicate over a fetched row.
---
--- The predicate is what lets a page offer the exclusion as a TOGGLE. A toggle
--- cannot re-query — it has to be instant and it has to work in a parser-cached
--- page — so the module fetches the rows the arm would drop, marks them, and
--- renders both answers for the reader to switch between. That needs the rule
--- in Lua as well as in SQL, and the two must not drift: a drifted pair would
--- keep excluding a row it had stopped marking, and the row would simply
--- vanish from both sides of the toggle.
---
--- The IS NULL arm is load-bearing in SQL: NOT LIKE on NULL is NULL, which
--- would drop an uncategorised row along with the ones meant. Its mirror here
--- is that a missing column simply does not match.
---
--- @param columns string[]  the category columns to test
--- @param word string	   the category value that triggers it
--- @return table  `{ word, label, columns, clause, matches(row) }`
local function categoryExclusion(columns, word)
	local arms = {}
	for _, column in ipairs(columns) do
		table.insert(arms, string.format('(%s IS NULL OR %s NOT LIKE "%%%s%%")',
			column, column, word))
	end
	return {
		word = word,
		label = word:lower(),
		columns = columns,
		clause = table.concat(arms, ' AND '),
		matches = function(row)
			for _, column in ipairs(columns) do
				local value = row[column]
				if value and value:find(word, 1, true) then return true end
			end
			return false
		end,
	}
end

--- Shuttles are left out of coaster height: a shuttle's height is a launch
--- tower, not a circuit's lift hill, and a rider never reaches the top of the
--- spike. Shuttle can sit in any of Category1-4, so every column is checked.
---
--- It applies to the SUCCESSION as well as the standings, which is a change
--- from how this was first built. A page that ranks by one definition of
--- "tallest" and then tells the history of another contradicts itself: a ride
--- that cannot appear in the table is shown above it as a former holder. One
--- page, one definition.
---
--- It is the page's default, not a law: whether a shuttle's launch tower counts
--- as height is an argument about the measure rather than a different set of
--- rides, so the page settles it with a toggle rather than forking a second
--- article over it. `includeExcluded` is what the toggle's other half asks for.
local SHUTTLE = categoryExclusion(
	{ 'Category1', 'Category2', 'Category3', 'Category4' }, 'Shuttle')
local NOT_SHUTTLE = SHUTTLE.clause

--- Inversions as the rider experiences them, falling back to the track's own
--- count where the article does not distinguish the two.
---
--- A 4th-dimension coaster rotates its riders through inversions the track does
--- not have: Eejanaika's track has three and its riders take fourteen. Ranking
--- on the track alone drops it off a list it has topped since 2006. 91 articles
--- carry a differing Rider_Inversions, almost all Boomerangs at three and six,
--- so this reshuffles far more of the list than the famous case.
---
--- An expression rather than a column, which Cargo takes in the field list, the
--- WHERE and the ORDER BY alike (checked live 2026-09-22). Both counts come
--- back on the row -- `raw` is the track's -- so a renderer can print "14 rider
--- · 3 track" where they differ and the article's footnote becomes the cell.
local INVERSIONS_RIDER =
	"IF(Rider_Inversions IS NULL OR Rider_Inversions = '', Track_Inversions, Rider_Inversions)"

local MEASURES = {
	Roller_Coasters = {
		{ key = 'height',	  label = 'Tallest',		unit = 'length', column = 'Height',			  metric = 'Height_Metric', exclude = NOT_SHUTTLE, excludes = SHUTTLE },
		{ key = 'speed',	  label = 'Fastest',		unit = 'speed',	 column = 'Speed',			  metric = 'Speed_Metric' },
		{ key = 'length',	  label = 'Longest',		unit = 'length', column = 'Track_Length',	  metric = 'Track_Length_Metric' },
		{ key = 'drop',		  label = 'Biggest drop',	unit = 'length', column = 'Tallest_Drop',	  metric = 'Tallest_Drop_Metric' },
		{ key = 'inversions', label = 'Most inversions', unit = 'count', column = 'Track_Inversions', metric = 'Track_Inversions' },

		--- Rider-counted inversions. A separate measure rather than a variant of
		--- the one above: the choice between them is a qualifier the page offers,
		--- and a caller asking for a key is simpler than a caller asking for a key
		--- plus a mode.
		{ key = 'inversionsRider', label = 'Most inversions', unit = 'count', column = 'Track_Inversions', metric = INVERSIONS_RIDER },

		--- Drop angle and peak g-force carry no unit, so column and metric are the
		--- same field -- the shape `inversions` already uses. Neither needs a
		--- sanity guard: checked live 2026-09-22, Angle tops out at 121.5 and
		--- GForce at 12, and the 12 is Flip Flap Railway, which really did that to
		--- people in 1895. No junk to exclude.
		{ key = 'angle',	  label = 'Steepest drop',	  unit = 'angle',  column = 'Angle',  metric = 'Angle' },
		{ key = 'gforce',	  label = 'Highest g-force',  unit = 'gforce', column = 'GForce', metric = 'GForce' },

		--- The one measure that is not a measurement. It orders ASCENDING --
		--- oldest is smallest -- and its value is a year, so `raw` comes back as
		--- the date the article entered and `value` as the year that orders it.
		--- Earliest on the wiki is Centrifugal Railway, 1842; nothing sits below
		--- it, so there is no floor to guard against either.
		---
		--- An uncertain opening ranks by the latest it can be, so "1971 or
		--- earlier" ranks as 1971 and never older than it certainly is; an
		--- approximate one ("c. 1950") is not ranked (Scope.dateOrder). `edtf`
		--- brings the date as written, for the renderer to print.
		{ key = 'opened',	  label = 'Oldest',			  unit = 'year',   column = 'Opened',
		  metric = 'YEAR(' .. Scope.dateOrder('Roller_Coasters', 'Opened', 'asc') .. ')', direction = 'asc',
		  edtf = Scope.dateBounds('Roller_Coasters', 'Opened') and 'Opened_EDTF' or nil },
	},
	Rides = {
		{ key = 'height', label = 'Tallest',	  unit = 'length', column = 'Height',		metric = 'Height_Metric' },
		{ key = 'speed',  label = 'Fastest',	  unit = 'speed',  column = 'Speed',		metric = 'Speed_Metric' },
		{ key = 'length', label = 'Longest',	  unit = 'length', column = 'Track_Length', metric = 'Track_Length_Metric' },
		{ key = 'drop',	  label = 'Biggest drop', unit = 'length', column = 'Tallest_Drop',	metric = 'Tallest_Drop_Metric' },
	},
	Water_Slides = {
		{ key = 'length', label = 'Longest',	  unit = 'length', column = 'Length',	   metric = 'Length_Metric' },
		{ key = 'height', label = 'Tallest',	  unit = 'length', column = 'Height',	   metric = 'Height_Metric' },
		{ key = 'drop',	  label = 'Biggest drop', unit = 'length', column = 'Drop_Height', metric = 'Drop_Height_Metric' },
	},
}

--- Distinct-status lists, keyed by table. Module state lives as long as one
--- {{#invoke:}}, which is exactly the span of one page render, so five measures
--- on one table share a single lookup.
local statusCache = {}

--- Columns a ranking row wants beside the figure, taken only from tables that
--- have them. Module:Scope's registry is the authority on which those are.
--- Columns a ranking wants beside the figure, taken only from tables that have
--- them: naming a column a table lacks kills the whole query silently.
---
--- Country rather than Location is what a ranking column wants. Location is
--- free text at whatever grain the author chose -- "Sandusky", "Salou,
--- Tarragona, Catalonia", "Xinjian, Nanchang, Jiangxi, China" -- so a column of
--- it cannot be read down or compared between rows. Country is one value from a
--- closed set, and it is the one that carries a flag.
local OPTIONAL_COLUMNS = { 'Location', 'Manufacturer', 'Country' }

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

--- A WHERE arm restricting `tableName` to one lifecycle group.
---
--- Built by asking the table which Status values it actually holds and running
--- each through Module:Status.group, rather than by restating STATUS_GROUP --
--- which that module's header forbids anything else from doing. It also means a
--- status nobody anticipated is handled the way the rest of the wiki handles
--- it, instead of being silently dropped.
---
--- @param tableName string
--- @param group string	 'live', 'transit' or 'ended'
--- @return string|nil	nil when no status in the table belongs to the group, so
---			the caller can skip the query rather than send a clause matching
---			nothing.
local function distinctStatuses(tableName)
	if not statusCache[tableName] then
		local rows = cargo.query(tableName, 'Status=Value', {
			where = '_pageNamespace = 0',
			groupBy = 'Status',
			limit = '500',
		})
		local values = {}
		for _, row in ipairs(rows) do table.insert(values, row.Value) end
		statusCache[tableName] = values
	end
	return statusCache[tableName]
end

local function lifecycleClause(tableName, group)
	local names, blank = {}, false
	for _, value in ipairs(distinctStatuses(tableName)) do
		if Status.group(value) == group then
			if value == nil or value == '' then
				blank = true
			else
				table.insert(names, '"' .. tostring(value):gsub('"', '\\"') .. '"')
			end
		end
	end

	-- A row with no status at all groups as 'ended' but has no name to match,
	-- so that arm has to be spelled out separately.
	local parts = {}
	if #names > 0 then table.insert(parts, 'Status IN (' .. table.concat(names, ', ') .. ')') end
	if blank then table.insert(parts, '(Status IS NULL OR Status = "")') end
	if #parts == 0 then return nil end
	return '(' .. table.concat(parts, ' OR ') .. ')'
end

--- A WHERE arm dropping the statuses that mean the thing was never built.
---
--- Carried at every lifecycle, 'any' included. 'cancelled' groups as ended, so
--- without this arm a "tallest ever built" ranking is topped by a project that
--- got no further than a press release -- Roller_Coasters holds one at 225.6 m,
--- half again the tallest coaster that exists. Which statuses these are is
--- Module:Status's to say, same as the lifecycle groups.
---
--- @param tableName string
--- @return string|nil	nil when the table holds no such status, so the caller
---			can skip an arm that would exclude nothing.
local function neverBuiltClause(tableName)
	local names = {}
	for _, value in ipairs(distinctStatuses(tableName)) do
		if value ~= nil and value ~= '' and not Status.wasBuilt(value) then
			table.insert(names, '"' .. tostring(value):gsub('"', '\\"') .. '"')
		end
	end
	if #names == 0 then return nil end
	-- NOT IN is NULL for a NULL status, which would drop every unstatused row.
	-- Same trap as NOT_SHUTTLE, and the IS NULL arm is equally load-bearing.
	return '(Status IS NULL OR Status NOT IN (' .. table.concat(names, ', ') .. '))'
end

--------------------------------------------------------------------------------
-- Records
--------------------------------------------------------------------------------

--- What can be ranked for a table, so a caller can offer the choice without
--- knowing the schema.
--- @param tableName string
--- @return table[]	 `{ key, label, unit, column }`; empty for a table with no
---			measures. `column` is the field as entered, which is also the
---			attraction browser's range filter key for the measure.
function Records.measuresFor(tableName)
	checkType('Module:Records.measuresFor', 1, tableName, 'string')
	local out = {}
	for _, m in ipairs(MEASURES[tableName] or {}) do
		table.insert(out, { key = m.key, label = m.label, unit = m.unit, column = m.column })
	end
	return out
end

--- The WHERE every query over a scope starts from: the scope, the lifecycle
--- asked for, and never anything that was never built.
--- @return string|nil  nil when no status in the table matches the lifecycle
local function baseWhere(scope, tableName, lifecycle)
	lifecycle = lifecycle or 'live'
	local base = scope:filter(tableName)

	if lifecycle ~= 'any' then
		local arms = {}
		for _, group in ipairs(type(lifecycle) == 'table' and lifecycle or { lifecycle }) do
			-- nil when the table holds no status in that group
			local clause = lifecycleClause(tableName, group)
			if clause then table.insert(arms, clause) end
		end
		if #arms == 0 then return nil end
		base = base .. ' AND (' .. table.concat(arms, ' OR ') .. ')'
	end

	-- Unconditional: a ranking is of things that exist, whatever lifecycle it asks for.
	local neverBuilt = neverBuiltClause(tableName)
	if neverBuilt then base = base .. ' AND ' .. neverBuilt end
	return base
end

--- @param scope table	a Module:Scope instance
--- @param opts table  `table` (required), and optionally `measures` (keys, in
---		   the order wanted; defaults to all for that table), `lifecycle`
---		   ('live' by default, or 'transit'/'ended'/'any', or a list of
---		   groups taken together, e.g. { 'live', 'transit' }), `limit` (rows
---		   per measure, 1 by default), and `includeExcluded` to drop the
---		   measure's own standing exclusion (shuttles, off coaster height).
--- @return table[]	 one entry per measure that has at least one row:
---			`{ key, label, unit, column, entries = { { value, raw, units, name, page,
---			park, country, location, manufacturer, status, image, track } } }`.
---			`track` names the track a coaster's figure belongs to ("Fear
---			track"), when it is one track's alone; nil otherwise.
---			`image` is the article's Image= as
---			entered; Module:LeadImage turns it into a file. A measure with no rows is omitted entirely --
---			a scope holding no coaster with a recorded height has no tallest
---			coaster, and saying so is the renderer's job only if it wants to.
--- Where each coaster measure lives on a Coaster_Tracks row. A duelling
--- coaster ranks by its largest figure, which belongs to one of its tracks:
--- forScope names that track on the entry, so a ranking can say the 465 m is
--- the Fear track's and not the whole coaster's. Rider inversions fall back to
--- the track count as INVERSIONS_RIDER does.
local TRACK_COLUMNS = {
	height = 'Height_Metric', speed = 'Speed_Metric', length = 'Track_Length_Metric',
	drop = 'Tallest_Drop_Metric', inversions = 'Track_Inversions',
	inversionsRider = { 'Rider_Inversions', 'Track_Inversions' }, angle = 'Angle', gforce = 'GForce',
}

--- Set `track` on each entry whose figure is one track's alone: one read for
--- every page in every measure.
local function nameTracks(out)
	local pages = {}
	for _, result in ipairs(out) do
		if TRACK_COLUMNS[result.key] then
			for _, entry in ipairs(result.entries) do table.insert(pages, entry.page) end
		end
	end
	if #pages == 0 then return end
	local byPage = CoasterTracks.forPages(pages)
	if next(byPage) == nil then return end
	for _, result in ipairs(out) do
		local column = TRACK_COLUMNS[result.key]
		if column then
			for _, entry in ipairs(result.entries) do
				local holder = CoasterTracks.holder(byPage[entry.page], column, entry.value)
				entry.track = holder and CoasterTracks.label(holder) or nil
			end
		end
	end
end

function Records.forScope(scope, opts)
	checkType('Module:Records.forScope', 1, scope, 'table')
	checkType('Module:Records.forScope', 2, opts, 'table')
	checkType('Module:Records.forScope', 2, opts.table, 'string')

	local tableName = opts.table
	local defined = MEASURES[tableName]
	if not defined or not scope:appliesTo(tableName) then return {} end

	local wanted = {}
	if opts.measures then
		local byKey = {}
		for _, m in ipairs(defined) do byKey[m.key] = m end
		for _, key in ipairs(opts.measures) do
			if byKey[key] then table.insert(wanted, byKey[key]) end
		end
	else
		wanted = defined
	end

	local limit = opts.limit or 1
	local base = baseWhere(scope, tableName, opts.lifecycle)
	if not base then return {} end

	local entry = Scope.entry(tableName)
	local available = entry and entry.columns or {}

	local out = {}
	for _, m in ipairs(wanted) do
		local selected = {
			'_pageName = Page', 'Name = Name', 'Park = Park', 'Status = Status',
			'Units = Units', 'Image = Image',
			m.column .. ' = Raw',
			m.metric .. ' = Value',
		}
		-- A ranking table wants the place and the maker beside the figure, and
		-- only some tables carry them. Scope already knows which -- naming a
		-- column a table lacks kills the whole query and returns nothing, with
		-- no error to notice.
		for _, optional in ipairs(OPTIONAL_COLUMNS) do
			if available[optional] then table.insert(selected, optional .. ' = ' .. optional) end
		end
		if m.edtf then table.insert(selected, m.edtf .. ' = Edtf') end
		-- The columns the exclusion reads, so a caller that lifted it can tell
		-- which rows only got here because of that. A toggle needs it.
		if opts.includeExcluded and m.excludes then
			for _, column in ipairs(m.excludes.columns) do
				table.insert(selected, column .. ' = ' .. column)
			end
		end
		local fields = table.concat(selected, ', ')

		local where = base .. ' AND ' .. m.metric .. ' IS NOT NULL AND ' .. m.metric .. ' > 0'
		-- A measure's standing exclusion (shuttles, off coaster height) is the
		-- default rather than a law: the page that puts them back is a
		-- qualifier of the same record, not a different one. Without this the
		-- exclusion is invisible -- Superman: Escape From Krypton is 126.5 m
		-- and third on the hand-written list, and simply was not here.
		if m.exclude and not opts.includeExcluded then
			where = where .. ' AND ' .. m.exclude
		end

		local rows = cargo.query(tableName, fields, {
			where = where,
			-- The page name breaks ties, so joint holders come back in a stable order.
			-- Oldest is smallest, so a measure may ask for the other direction.
			-- The page name still breaks ties ascending, so joint holders come
			-- back in a stable order whichever way the measure runs.
			orderBy = m.metric .. (m.direction == 'asc' and ' ASC' or ' DESC') .. ', _pageName ASC',
			limit = tostring(limit),
		})

		local entries = {}
		for _, row in ipairs(rows) do
			table.insert(entries, {
				value = tonumber(row.Value),
				raw = tonumber(row.Raw),
				-- `opened` puts a date in Raw, which tonumber() nils. The text
				-- survives here so a renderer can show the day rather than only
				-- the year that did the ordering.
				rawText = row.Raw,
				-- An uncertain date as written, "1971 or earlier", for a renderer
				-- to print in place of the year that ordered it. nil when exact.
				display = (row.Raw == nil or row.Raw == '') and row.Edtf and row.Edtf ~= ''
					and FuzzyDate.format(row.Edtf, { year = true }) or nil,
				units = row.Units,
				name = row.Name,
				page = row.Page,
				park = row.Park,
				location = row.Location,
				country = row.Country,
				manufacturer = row.Manufacturer,
				status = row.Status,
				image = row.Image,
				excluded = (opts.includeExcluded and m.excludes
					and m.excludes.matches(row)) or false,
			})
		end

		if #entries > 0 then
			table.insert(out, {
				key = m.key, label = m.label, unit = m.unit, column = m.column, entries = entries,
			})
		end
	end

	if tableName == 'Roller_Coasters' then nameTracks(out) end
	return out
end

--------------------------------------------------------------------------------
-- Standing
--------------------------------------------------------------------------------

--- The SQL arm for "ranks ahead of this figure".
---
--- Module:RankingsTable ranks EQUAL AS PRINTED, to one decimal place, so a
--- rank here has to share its ties or the badge and the page it links to give
--- two different numbers. A figure is ahead once it prints past this one: half
--- a step bigger, or for a measure ordered ascending (oldest), half a step
--- smaller. A year prints whole, so 1912 ties every 1912.
local function aheadOf(m, value)
	local printed = math.floor(value * 10 + 0.5) / 10
	if m.direction == 'asc' then
		return string.format('%s > 0 AND %s <= %s', m.metric, m.metric, tostring(printed - 0.05))
	end
	return string.format('%s >= %s', m.metric, tostring(printed + 0.05))
end

--- A Country or State as Scope matches it: the value, or a link's target.
local function placeValue(value)
	if value == nil or value == '' then return nil end
	return cargoUtils.extractLinkTarget(value) or mw.text.trim(value)
end

--- Where one page ranks in each place that holds it: the world, its continent,
--- its country and its state.
---
--- Two queries whatever the measures: the page's own row, then the scope's
--- counts grouped by Country and State, which add up to every place at once.
--- Grouping is what keeps it to two. A continent is fifty countries, and its
--- Country arms inside every SUM would be most of the SQL.
---
--- Ranks are counted among operating rows only, as a ranking page numbers them.
--- A page outside a measure's set has no standing for it: not operating,
--- outside the scope, no figure, or dropped by the measure's own exclusion (a
--- shuttle's height). A ranking page's |rank-<page>= override lives in that
--- page's wikitext and is not seen here.
---
--- @param scope table  a Module:Scope instance: the ranked set, before any place
--- @param opts table  `table`, `page` (its _pageName) and `measures` (MEASURES
---		   keys). An ascending measure (opened) ranks oldest first.
--- @return table|nil  `{ country, state, continent, measures = { [key] =
---		   { world, continent, country, state } } }`, each place `{ rank, pool }`
---		   and absent where the page has no such place; nil when the page is
---		   not in the set at all
function Records.standing(scope, opts)
	checkType('Module:Records.standing', 1, scope, 'table')
	checkType('Module:Records.standing', 2, opts, 'table')
	checkType('Module:Records.standing', 2, opts.table, 'string')
	checkType('Module:Records.standing', 2, opts.page, 'string')

	local tableName = opts.table
	local defined = MEASURES[tableName]
	if not defined or not scope:appliesTo(tableName) then return nil end
	local base = baseWhere(scope, tableName, 'live')
	if not base then return nil end

	local wanted = {}
	for _, key in ipairs(opts.measures or {}) do
		for _, m in ipairs(defined) do
			if m.key == key then table.insert(wanted, m) end
		end
	end
	if #wanted == 0 then return nil end

	local selected = { 'Country = Country', 'State = State' }
	local excludeColumns = {}
	for i, m in ipairs(wanted) do
		table.insert(selected, m.metric .. ' = v' .. i)
		for _, column in ipairs(m.excludes and m.excludes.columns or {}) do
			excludeColumns[column] = true
		end
	end
	for column in pairs(excludeColumns) do table.insert(selected, column .. ' = ' .. column) end

	local own = cargo.query(tableName, table.concat(selected, ', '), {
		where = base .. ' AND _pageName = "' .. cargoUtils.escapeSql(opts.page) .. '"',
		limit = '1',
	})[1]
	if not own then return nil end

	local country = placeValue(own.Country)
	local state = country and placeValue(own.State) or nil
	local continent = country and Continents.primaryOf(country) or nil

	local fields, ranked = { 'Country = Country', 'State = State' }, {}
	for i, m in ipairs(wanted) do
		local value = tonumber(own['v' .. i])
		if value and value > 0 and not (m.excludes and m.excludes.matches(own)) then
			local n = #ranked + 1
			local arm = m.exclude and (' AND ' .. m.exclude) or ''
			table.insert(fields, string.format('SUM(%s > 0%s) = pool%d', m.metric, arm, n))
			table.insert(fields, string.format('SUM(%s%s) = above%d', aheadOf(m, value), arm, n))
			table.insert(ranked, m)
		end
	end
	if #ranked == 0 then return nil end

	local groups = cargo.query(tableName, table.concat(fields, ', '), {
		where = base,
		groupBy = 'Country, State',
		-- Grouped, so Cargo's default _pageName order is not allowed.
		orderBy = 'Country, State',
		limit = '2500',
	})

	local tally = {}
	for n in ipairs(ranked) do
		tally[n] = { world = { 0, 0 }, continent = { 0, 0 }, country = { 0, 0 }, state = { 0, 0 } }
	end
	for _, row in ipairs(groups) do
		local rowCountry = placeValue(row.Country)
		local places = { 'world' }
		if continent and rowCountry and Continents.primaryOf(rowCountry) == continent then
			table.insert(places, 'continent')
		end
		if country and rowCountry == country then
			table.insert(places, 'country')
			if state and placeValue(row.State) == state then table.insert(places, 'state') end
		end
		for n in ipairs(ranked) do
			local pool, above = tonumber(row['pool' .. n]) or 0, tonumber(row['above' .. n]) or 0
			for _, place in ipairs(places) do
				local t = tally[n][place]
				t[1], t[2] = t[1] + pool, t[2] + above
			end
		end
	end

	local measures = {}
	for n, m in ipairs(ranked) do
		local out = {}
		for place, t in pairs(tally[n]) do
			-- A place holding nothing is one the page is not in (no country).
			if t[1] > 0 then out[place] = { rank = t[2] + 1, pool = t[1] } end
		end
		measures[m.key] = out
	end
	return { country = country, state = state, continent = continent, measures = measures }
end

--------------------------------------------------------------------------------
-- Succession
--------------------------------------------------------------------------------

--- The most rows one succession will read. 2,091 coasters carry a height and
--- an opening date; the ceiling is there so a future table cannot quietly turn
--- one page view into an unbounded query.
local SUCCESSION_MAX = 5000

--- Cargo date precision: 0 date+time, 1 day, 2 month, 3 year. Same vocabulary
--- Module:Milestones uses, and for the same reason -- a year-only 2027 is
--- stored as 2027-01-01 and must not be printed as a January.
local function reignDate(date, precision)
	if not date or date == '' then return nil end
	return { date = date, precision = tonumber(precision) or 1 }
end

--- Who has held a record, and for how long.
---
--- NOT a running maximum over opening dates. That gets six of the seven modern
--- holders right and then says Kingda Ka held the tallest-coaster record until
--- Falcon's Flight opened in 2025 -- when it was demolished in November 2024
--- and Top Thrill 2 took the record back for thirteen months. A record is held
--- by the tallest thing STANDING, so the answer needs closings as well as
--- openings, and it is a sweep over both.
---
--- Checked against the hand-written succession on Tallest roller coasters,
--- which this reproduces including that reclaim.
---
--- THE MEASURE'S OWN EXCLUSION APPLIES, exactly as it does to the standings.
--- A page that ranks by one definition of "tallest" and then tells the history
--- of another contradicts itself, and needs a paragraph of explanation to stop
--- being a contradiction. One page, one definition, and no paragraph.
---
--- `includeExcluded` lifts it, which is what Tallest shuttle roller coasters
--- needs: there the scope IS the excluded category, so the arm would empty the
--- list.
---
--- A row that has ended but carries no closing date cannot be placed on a
--- timeline: it would stand for ever and hold the record for ever. Thirteen
--- coasters are in that state and none is over 40 m, so none can reach the
--- modern succession; they are set aside and counted rather than guessed at.
---
--- @param scope table  a Module:Scope instance
--- @param opts table   `table` and `measure` (required); `includeExcluded` to
---		   lift the measure's own exclusion, as forScope takes it.
--- @return table[] reigns  oldest first, each `{ page, name, value, raw, units,
---			from, to, current }`. `to` is nil on the last one.
--- @return table meta  `{ unplaceable, rowsRead }`
--- The measure a succession can be told of, or nil.
---
--- A succession is of a record that goes UP. "Oldest in operation" has none:
--- nothing ever takes it from the incumbent but the incumbent closing, and the
--- answer is then a different list entirely.
local function successionMeasure(scope, tableName, key)
	if not scope:appliesTo(tableName) then return nil end
	for _, m in ipairs(MEASURES[tableName] or {}) do
		if m.key == key then
			return m.direction ~= 'asc' and m or nil
		end
	end
	return nil
end

--- The current stint of everything that could ever have held the record.
local function currentStintRows(scope, tableName, measure, includeExcluded)
	local selected = {
		'_pageName = Page', 'Name = Name', 'Status = Status', 'Units = Units',
		'Park = Park', 'Image = Image',
		measure.column .. ' = Raw', measure.metric .. ' = Value',
		'Opened = Opened', 'Opened__precision = OpenedPrec',
		'Closed = Closed', 'Closed__precision = ClosedPrec',
	}
	local available = (Scope.entry(tableName) or {}).columns or {}
	for _, optional in ipairs{ 'Country', 'Manufacturer' } do
		if available[optional] then table.insert(selected, optional .. ' = ' .. optional) end
	end
	local where = scope:filter(tableName)
		.. ' AND ' .. measure.metric .. ' IS NOT NULL AND ' .. measure.metric .. ' > 0'
		.. ' AND Opened IS NOT NULL AND Opened != ""'
	local neverBuilt = neverBuiltClause(tableName)
	if neverBuilt then where = where .. ' AND ' .. neverBuilt end
	if measure.exclude and not includeExcluded then
		where = where .. ' AND ' .. measure.exclude
	end

	if measure.excludes then
		for _, column in ipairs(measure.excludes.columns) do
			table.insert(selected, column .. ' = ' .. column)
		end
	end

	local rows = cargo.query(tableName, table.concat(selected, ', '), {
		where = where,
		orderBy = 'Opened ASC, _pageName ASC',
		limit = tostring(SUCCESSION_MAX),
	}) or {}
	for _, row in ipairs(rows) do row.Stint = row.Page end
	return rows
end

--- Pages asked for in one precision read. The worldwide height succession
--- touches 323 pages with a past stint (2026-09-22), so this is four reads at
--- most, on a parser-cached page.
local PRECISION_CHUNK = 100

--- The date precisions of the stints a join returned, keyed `Page#Ordering`.
---
--- A second read because the join cannot give them. Cargo refuses
--- `P.Opened__precision` through an alias, and the automatic
--- `Opened__precision` the web API adds beside every Date field is not in
--- what mw.ext.cargo.query returns (checked in the Scribunto console,
--- 2026-09-22). Unjoined, on the stint table alone, the field is addressable.
--- Without it a year-only opening prints as a January.
local function stintPrecisions(rows)
	local pages, seen = {}, {}
	for _, row in ipairs(rows) do
		if row.Page and not seen[row.Page] then
			seen[row.Page] = true
			table.insert(pages, row.Page)
		end
	end

	local out = {}
	for first = 1, #pages, PRECISION_CHUNK do
		local quoted = {}
		for i = first, math.min(first + PRECISION_CHUNK - 1, #pages) do
			table.insert(quoted, '"' .. cargoUtils.escapeSql(pages[i]) .. '"')
		end
		local found = cargo.query(Scope.STINT_TABLE,
			'_pageName = Page, Ordering = Ordering, '
			.. 'Opened__precision = OpenedPrec, Closed__precision = ClosedPrec', {
				where = '_pageNamespace = 0 AND _pageName IN (' .. table.concat(quoted, ', ') .. ')',
				limit = tostring(SUCCESSION_MAX),
			}) or {}
		for _, row in ipairs(found) do
			out[row.Page .. '#' .. tostring(row.Ordering)] = row
		end
	end
	return out
end

--- Every PAST stint of the same, from Roller_Coaster_Past_Locations.
---
--- An attraction's own Opened and Closed are its CURRENT stint's: Katapul's
--- Opened is 1999, and it ran at Kings Dominion from 1977. A succession read
--- from them alone never saw a coaster's earlier parks, filed its whole life
--- under the country it is in now -- Bullet's fourteen years at Flamingo Land
--- could not appear in a UK succession -- and dropped anything in storage
--- entirely, since its current stint has no opening date.
---
--- Where and when come from the stint, what it is from the attraction: see
--- Scope:stintFilter. Only the columns both tables carry are qualified. The
--- measure, Status and Category1-4 are attraction columns, so the measure's
--- exclusion and the never-built guard work here unchanged -- and the measure
--- may be an expression (rider inversions), which a prefix would break.
---
--- A past stint is over by definition, so it is ended whatever the
--- attraction's status says now; one with no closing date is set aside by the
--- sweep, like any other ended row without one.
local function pastStintRows(scope, tableName, measure, includeExcluded)
	local where = scope:stintFilter('P', tableName, 'R')
	if not where then return {} end

	local selected = {
		'P._pageName = Page', 'R.Name = Name', 'P.Name = StintName', 'P.Ordering = Ordering',
		'R.Units = Units', measure.column .. ' = Raw', measure.metric .. ' = Value',
		-- No precision fields: Cargo will not address one through a table
		-- alias ("No field named Opened__precision"). See stintPrecisions.
		'P.Opened = Opened', 'P.Closed = Closed',
		-- Where it stood is the stint's; what it is, the attraction's.
		'P.Park = Park', 'P.Country = Country', 'R.Image = Image',
	}
	if ((Scope.entry(tableName) or {}).columns or {}).Manufacturer then
		table.insert(selected, 'R.Manufacturer = Manufacturer')
	end
	where = where
		.. ' AND ' .. measure.metric .. ' IS NOT NULL AND ' .. measure.metric .. ' > 0'
		.. ' AND P.Opened IS NOT NULL AND P.Opened != ""'
	local neverBuilt = neverBuiltClause(tableName)
	if neverBuilt then where = where .. ' AND ' .. neverBuilt end
	if measure.exclude and not includeExcluded then
		where = where .. ' AND ' .. measure.exclude
	end
	if measure.excludes then
		for _, column in ipairs(measure.excludes.columns) do
			table.insert(selected, 'R.' .. column .. ' = ' .. column)
		end
	end

	local rows = cargo.query(Scope.STINT_TABLE .. '=P, ' .. tableName .. '=R',
		table.concat(selected, ', '), {
			join = 'P._pageName=R._pageName',
			where = where,
			orderBy = 'P.Opened ASC, P._pageName ASC',
			limit = tostring(SUCCESSION_MAX),
		}) or {}
	local precisions = stintPrecisions(rows)
	for _, row in ipairs(rows) do
		row.Past = true
		row.Stint = row.Page .. '#' .. tostring(row.Ordering)
		local known = precisions[row.Stint] or {}
		row.OpenedPrec, row.ClosedPrec = known.OpenedPrec, known.ClosedPrec
		-- The name it carried there: Katapul was King Kobra at Kings Dominion.
		if row.StintName and row.StintName ~= '' then row.Name = row.StintName end
	end
	return rows
end

--- Every stint that could ever have held the record, current and past.
local function successionRows(scope, tableName, measure, includeExcluded)
	local rows = currentStintRows(scope, tableName, measure, includeExcluded)
	for _, row in ipairs(pastStintRows(scope, tableName, measure, includeExcluded)) do
		table.insert(rows, row)
	end
	return rows
end

--- The sweep itself, over rows already fetched. Separate from the query so
--- that both answers to a toggle come out of ONE round trip.
local function sweepReigns(rows, drop)
	-- ── Events ────────────────────────────────────────────────────────────
	-- Grouped by date and applied together, so an opening and a closing on one
	-- day cannot hand the record to whoever happens to be processed first.
	local events, unplaceable = {}, 0
	for _, row in ipairs(rows) do
		local closed = row.Closed and row.Closed ~= '' and row.Closed or nil
		local ended = row.Past or Status.group(row.Status) == 'ended'
		if drop and drop(row) then
			-- Not this succession's business at all: not counted as a gap
			-- either, because it is not missing a date, it is a shuttle.
		elseif ended and not closed then
			-- Ended with no closing date cannot be placed on a timeline: it
			-- would stand for ever and hold the record for ever.
			unplaceable = unplaceable + 1
		elseif closed and closed <= row.Opened then
			-- Closed before it opened, or the same day -- usually a year-only
			-- closing (stored as 1 January) against a dated opening. Its close
			-- would sort first and its opening then stand for ever.
			unplaceable = unplaceable + 1
		else
			table.insert(events, { at = row.Opened, prec = row.OpenedPrec, open = row })
			if closed then
				table.insert(events, { at = closed, prec = row.ClosedPrec, close = row })
			end
		end
	end

	table.sort(events, function(a, b)
		if a.at ~= b.at then return a.at < b.at end
		-- Closings before openings on the same date, so a replacement reads as
		-- one handover rather than a reign of zero days.
		local ak = a.close and 0 or 1
		local bk = b.close and 0 or 1
		if ak ~= bk then return ak < bk end
		local an = (a.open or a.close).Stint
		local bn = (b.open or b.close).Stint
		return an < bn
	end)

	-- ── Sweep ─────────────────────────────────────────────────────────────
	-- The champion only changes when something taller opens, or when the
	-- champion itself goes. So the whole standing set is rescanned only on a
	-- champion's departure, which happens a handful of times -- not once per
	-- event, which would be quadratic on two thousand rows.
	local standing, champion, reigns = {}, nil, {}

	local function value(row) return tonumber(row.Value) or 0 end

	-- EQUALLING A RECORD IS NOT TAKING IT. An opening only takes the record by
	-- beating it; ties used to break on the stint name, so each new 97° coaster
	-- "took" steepest from the last, alphabetically. When the champion leaves,
	-- whatever has stood longest at the top figure inherits it.
	local function taller(a, b)
		local av, bv = value(a), value(b)
		if av ~= bv then return av > bv end
		local ao, bo = a.Opened or '', b.Opened or ''
		if ao ~= bo then return ao < bo end
		return a.Stint < b.Stint
	end

	local i = 1
	while i <= #events do
		local at = events[i].at
		local opened, lostChampion, atPrec = {}, false, nil
		while i <= #events and events[i].at == at do
			local event = events[i]
			-- Every event at this date shares the date; they can disagree on
			-- how precisely it is known, so the firmest wins. 1 is a day, 3 a
			-- year, and a year-only date must never print as a January.
			local prec = tonumber(event.prec) or 1
			if atPrec == nil or prec < atPrec then atPrec = prec end
			-- Keyed by stint, not page: a coaster's closing at one park must
			-- not take down its opening at the next.
			if event.close then
				standing[event.close.Stint] = nil
				if champion and champion.Stint == event.close.Stint then lostChampion = true end
			else
				standing[event.open.Stint] = event.open
				table.insert(opened, event.open)
			end
			i = i + 1
		end

		local before = champion
		if lostChampion then
			champion = nil
			for _, row in pairs(standing) do
				if not champion or taller(row, champion) then champion = row end
			end
		end
		for _, row in ipairs(opened) do
			if not champion or value(row) > value(champion) then champion = row end
		end

		-- A coaster handing the record straight to its own next stint is one
		-- reign, not two: nothing else held it in between.
		local sameCoaster = before and champion and before.Page == champion.Page
		if champion ~= before and not sameCoaster then
			local previous = reigns[#reigns]
			if previous then previous.to = reignDate(at, atPrec) end
			if champion then
				table.insert(reigns, {
					page = champion.Page,
					name = champion.Name,
					past = champion.Past,
					-- Where it stood when it held the record: a past stint's own
					-- park and country, not where the coaster is now.
					park = champion.Park,
					country = champion.Country,
					manufacturer = champion.Manufacturer,
					image = champion.Image,
					value = tonumber(champion.Value),
					raw = tonumber(champion.Raw),
					units = champion.Units,
					from = reignDate(at, atPrec),
				})
			end
		end
	end

	-- Current only if nothing ended it: a scope whose last holder has gone
	-- -- a region whose one tall coaster moved abroad -- has no incumbent.
	local last = reigns[#reigns]
	if last and not last.to then last.current = true end

	return reigns, { unplaceable = unplaceable, rowsRead = #rows }
end

--- How many characters of an ISO date a Cargo precision covers: 1 a day,
--- 2 a month, 3 a year.
local DATE_PREFIX = { [1] = 10, [2] = 7, [3] = 4 }

local function datePart(date, precision)
	return date:sub(1, DATE_PREFIX[tonumber(precision) or 1] or 10)
end

--- Whether a History name row was in force on `at`, compared at the row's own
--- precision: a name ending in "2021" runs to the end of 2021.
local function inForce(row, at)
	local start = row.Start ~= '' and row.Start or nil
	local finish = row.Finish ~= '' and row.Finish or nil
	if start and datePart(at, row.StartPrec) < datePart(start, row.StartPrec) then return false end
	if finish and datePart(at, row.FinishPrec) > datePart(finish, row.FinishPrec) then return false end
	return true
end

--- Each reign under the name its holder carried when it took the record.
---
--- A current stint's Name is the name NOW: Top Thrill 2 took the record in
--- 2003 as Top Thrill Dragster. Renames at the current location are History
--- rows at LocationOrdering 0; a past stint already carries its own name
--- (pastStintRows). Where two names are in force at the precision known, the
--- one that started later wins. One read for every list passed.
---
--- @param tableName string
--- @param lists table[]  reign lists, renamed in place
local function nameAtTheTime(tableName, lists)
	local entry = Scope.entry(tableName)
	if not entry or entry.family ~= 'attraction' then return end

	local pages, seen = {}, {}
	for _, reigns in ipairs(lists) do
		for _, reign in ipairs(reigns) do
			if not reign.past and reign.page and not seen[reign.page] then
				seen[reign.page] = true
				table.insert(pages, '"' .. cargoUtils.escapeSql(reign.page) .. '"')
			end
		end
	end
	if #pages == 0 then return end

	local byPage = {}
	for first = 1, #pages, PRECISION_CHUNK do
		local chunk = {}
		for i = first, math.min(first + PRECISION_CHUNK - 1, #pages) do
			table.insert(chunk, pages[i])
		end
		for _, row in ipairs(cargo.query('History',
			'_pageName = Page, Name = Name, Start = Start, Start__precision = StartPrec, '
				.. 'End = Finish, End__precision = FinishPrec', {
				where = 'Type = "name" AND LocationOrdering = 0 AND _pageNamespace = 0'
					.. ' AND _pageName IN (' .. table.concat(chunk, ', ') .. ')',
				limit = tostring(SUCCESSION_MAX),
			}) or {}) do
			if row.Page and row.Name and row.Name ~= '' then
				byPage[row.Page] = byPage[row.Page] or {}
				table.insert(byPage[row.Page], row)
			end
		end
	end

	for _, reigns in ipairs(lists) do
		for _, reign in ipairs(reigns) do
			local names = not reign.past and byPage[reign.page]
			local at = reign.from and reign.from.date
			if names and at then
				local best
				for _, row in ipairs(names) do
					if inForce(row, at) and (not best or (row.Start or '') > (best.Start or '')) then
						best = row
					end
				end
				if best then reign.name = best.Name end
			end
		end
	end
end

--- @param scope table  a Module:Scope instance
--- @param opts table   `table` and `measure` (required); `includeExcluded` to
---		   lift the measure's own exclusion, as forScope takes it.
--- @return table[] reigns  oldest first, each `{ page, name, value, raw, units,
---			park, country, manufacturer, image, from, to, current }`. `to` is
---			nil on the last one; park and country are the stint's.
--- @return table meta  `{ unplaceable, rowsRead }`
--- Both answers to "who has held this record", from ONE query.
---
--- A page that offers its exclusion as a toggle has to show both successions,
--- because a toggle cannot go back to the database: it must be instant, and
--- the page it lives on is parser-cached. So the rows are fetched once with
--- the exclusion lifted, and the sweep runs twice over them.
---
--- @param opts table  `table` and `measure` (required); `keep`, a set of page
---		   names the without-answer counts despite the exclusion.
--- @return table  `{ [true] = reigns with the excluded rows, [false] = without }`
---		   -- `[false]` is absent when the measure has no exclusion, which is
---		   how a renderer knows not to offer a toggle.
--- @return table meta
function Records.successions(scope, opts)
	checkType('Module:Records.successions', 1, scope, 'table')
	checkType('Module:Records.successions', 2, opts, 'table')

	local measure = successionMeasure(scope, opts.table, opts.measure)
	if not measure then return { [true] = {} }, {} end

	local rows = successionRows(scope, opts.table, measure, true)
	local with, meta = sweepReigns(rows)
	if not measure.excludes then
		nameAtTheTime(opts.table, { with })
		return { [true] = with }, meta
	end

	-- `keep`: pages a ranking counts despite the exclusion (its `rank-`
	-- overrides), so the history tells the same definition as the table.
	local keep, matches = opts.keep or {}, measure.excludes.matches
	local without = sweepReigns(rows, function(row)
		return matches(row) and not keep[row.Page]
	end)
	nameAtTheTime(opts.table, { with, without })
	return { [true] = with, [false] = without }, meta
end

function Records.succession(scope, opts)
	checkType('Module:Records.succession', 1, scope, 'table')
	checkType('Module:Records.succession', 2, opts, 'table')

	local measure = successionMeasure(scope, opts.table, opts.measure)
	if not measure then return {}, {} end

	local rows = successionRows(scope, opts.table, measure, opts.includeExcluded)
	local reigns, meta = sweepReigns(rows)
	nameAtTheTime(opts.table, { reigns })
	return reigns, meta
end

--- Drop the cached distinct-status lists.
---
--- Scribunto tears module state down at every {{#invoke:}} boundary, so a page
--- render never needs this -- it exists so one test cannot inherit the lookup
--- another test already paid for, and silently assert on a query that was never
--- made.
function Records._resetStatusCache()
	statusCache = {}
end

Records.MEASURES = MEASURES

return Records
