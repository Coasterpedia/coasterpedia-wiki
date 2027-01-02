--[[
	Module:Scope

	A scope is a predicate over the attraction tables, plus the knowledge of
	which tables it can be asked about at all. Every page that counts, ranks or
	lists attractions differs from every other only in its scope: a country page
	and Coasterpedia:Statistics run the same questions, one with a WHERE clause
	and one without.

	Render-free and query-free at construction. The only Cargo read is redirect
	resolution for page-valued dimensions, done lazily on first use, so an empty
	or country scope never touches the database.

	See design-system/DR-004-scoped-aggregates.md §3 and §11.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargoUtils = require('Module:CargoUtils')
local Travelling = require('Module:Travelling')
local schema = require('Module:ProductSchema')
local schemaState = require('Module:SchemaState')

local Scope = {}
Scope.__index = Scope

--------------------------------------------------------------------------------
-- Table registry
--------------------------------------------------------------------------------

--- How each dimension is spelled on each table, and how it must be matched.
---
--- `match` picks the clause builder, and they are not interchangeable:
---	 * 'value'	  — CargoUtils.buildValueMatchClause; accepts a bare value or a
---					wikilink, because Country is a Wikitext string and is stored
---					both ways across the wiki. A list of values ORs them.
---	 * 'wikilink' — CargoUtils.buildWikilinkMatchClause; whole-target match over
---					every title the page answers to, so a moved page still
---					matches rows citing its old name.
---	 * 'product'  — the same, through ProductSchema, which knows that only
---					Water_Slides stores Product as a list.
---	 * 'title'	  — plain equality against a page name (_pageName), which is
---					already canonical and carries no markup.
---	 * 'year'	  — the date certainly falls in that year (Scope.dateYears).
---
--- A dimension absent from a table's map means the scope does not apply to that
--- table. That has to be declared rather than discovered: an unknown field kills
--- a whole Cargo query silently, so a manufacturer scope must never reach
--- Amusement_Parks, which has no Manufacturer column.
---
--- `family` says what a table's rows are. tables() returns attractions and parks
--- unless asked for more: a product or a past-location stint is not something a
--- country page counts, and would be wrong to include by default.
local TABLES = {
	{
		name = 'Roller_Coasters',
		label = 'Roller coaster',
		plural = 'Roller coasters',
		kind = 'coaster',
		family = 'attraction',
		dimensions = {
			country		 = { column = 'Country',	  match = 'value'	 },
			state		 = { column = 'State',		  match = 'value'	 },
			park		 = { column = 'Park',		  match = 'wikilink' },
			manufacturer = { column = 'Manufacturer', match = 'wikilink' },
			product		 = { column = 'Product',	  match = 'product'	 },
			year		 = { column = 'Opened',		  match = 'year'	 },
			status		 = { column = 'Status',		  match = 'value'	 },
			category	 = { columns = { 'Category1', 'Category2', 'Category3', 'Category4' }, match = 'category' },
			--- Steel / Wooden / Mixed / Other, from its own column since the
			--- 2026-10 rebuild took material out of Category1.
			material	 = { column = 'Track_Material', match = 'value'	 },
			travelling	 = { match = 'travelling' },
			--- Roller / powered / alpine, and the only thing that separates the
			--- Longest list -- six of its naive top ten are alpine coasters and
			--- Rodelbahnen. Every article carries one of the three and none is
			--- blank.
			---
			--- NOT called 'class', though Class is the column. Water_Slides has
			--- a Class column too, holding Body / Mat / Multi / Sled / Tube: one
			--- dimension name over two unrelated vocabularies would return no
			--- rows and give no hint why. Rides has no Class at all, so
			--- appliesTo() correctly refuses a propulsion scope there.
			propulsion	 = { column = 'Class',		  match = 'value'	 },
			--- Numeric comparisons rather than values: the questions are
			--- "does it invert at all" and "does it have more than one track",
			--- and a value match cannot ask either without reciting every
			--- number a column holds. Coasters only -- neither column exists
			--- on Rides or Water_Slides, and naming one that does not exist
			--- kills the whole query silently.
			inversions	 = { column = 'Track_Inversions', match = 'compare' },
			tracks		 = { column = 'Tracks',			  match = 'compare' },
		},
	},
	{
		name = 'Rides',
		label = 'Ride',
		plural = 'Rides',
		kind = 'ride',
		family = 'attraction',
		dimensions = {
			country		 = { column = 'Country',	  match = 'value'	 },
			state		 = { column = 'State',		  match = 'value'	 },
			park		 = { column = 'Park',		  match = 'wikilink' },
			manufacturer = { column = 'Manufacturer', match = 'wikilink' },
			product		 = { column = 'Product',	  match = 'product'	 },
			year		 = { column = 'Opened',		  match = 'year'	 },
			status		 = { column = 'Status',		  match = 'value'	 },
			category	 = { columns = { 'Category1' }, match = 'category' },
			travelling	 = { match = 'travelling' },
		},
	},
	{
		name = 'Water_Slides',
		label = 'Water slide',
		plural = 'Water slides',
		kind = 'slide',
		family = 'attraction',
		dimensions = {
			country		 = { column = 'Country',	  match = 'value'	 },
			state		 = { column = 'State',		  match = 'value'	 },
			park		 = { column = 'Park',		  match = 'wikilink' },
			manufacturer = { column = 'Manufacturer', match = 'wikilink' },
			product		 = { column = 'Product',	  match = 'product'	 },
			year		 = { column = 'Opened',		  match = 'year'	 },
			status		 = { column = 'Status',		  match = 'value'	 },
			category	 = { columns = { 'Category1' }, match = 'category' },
		},
	},
	{
		-- No Manufacturer column, so a manufacturer scope excludes parks. A park
		-- scope resolves to the park's own row, matched on the canonical page
		-- name rather than a wikilink.
		name = 'Amusement_Parks',
		label = 'Park',
		plural = 'Parks',
		kind = 'park',
		family = 'park',
		dimensions = {
			country = { column = 'Country',	  match = 'value' },
			state	= { column = 'State',	  match = 'value' },
			park	= { column = '_pageName', match = 'title' },
			year	= { column = 'Opened',	  match = 'year'  },
			status	= { column = 'Status',	  match = 'value' },
		},
	},
	{
		-- One row per past location, for every attraction type despite the
		-- name. No Status and no Manufacturer: a stint has neither of its own.
		-- `kind` is unknown until the current attraction is looked up.
		name = 'Roller_Coaster_Past_Locations',
		label = 'Past location',
		plural = 'Past locations',
		kind = 'stint',
		family = 'stint',
		dimensions = {
			country = { column = 'Country', match = 'value'	   },
			state	= { column = 'State',	match = 'value'	   },
			park	= { column = 'Park',	match = 'wikilink' },
			year	= { column = 'Opened',	match = 'year'	   },
		},
	},
	{
		-- The firms, not what they built: "manufacturers based in Germany".
		name = 'Manufacturers',
		label = 'Manufacturer',
		plural = 'Manufacturers',
		kind = 'manufacturer',
		family = 'company',
		dimensions = {
			country = { column = 'Country', match = 'value' },
			status	= { column = 'Status',	match = 'value' },
		},
	},
	{
		name = 'Roller_Coaster_Products',
		label = 'Coaster product',
		plural = 'Coaster products',
		kind = 'coaster',
		family = 'product',
		dimensions = {
			manufacturer = { column = 'Manufacturer', match = 'wikilink' },
			status		 = { column = 'Status',		  match = 'value'	 },
		},
	},
	{
		name = 'Ride_Products',
		label = 'Ride product',
		plural = 'Ride products',
		kind = 'ride',
		family = 'product',
		dimensions = {
			manufacturer = { column = 'Manufacturer', match = 'wikilink' },
			status		 = { column = 'Status',		  match = 'value'	 },
		},
	},
	{
		name = 'Water_Slide_Products',
		label = 'Water slide product',
		plural = 'Water slide products',
		kind = 'slide',
		family = 'product',
		dimensions = {
			manufacturer = { column = 'Manufacturer', match = 'wikilink' },
			status		 = { column = 'Status',		  match = 'value'	 },
		},
	},
}

--- Dimensions whose value is a page name, and therefore needs every title the
--- page answers to before it can be matched.
local PAGE_VALUED = { park = true, manufacturer = true, product = true }

--- Dimensions that take a list of values as well as a single one.
--- `country` is list-valued so that a continent can be asked for. No attraction
--- table has a Continent column, and a continent is not one thing to match but
--- a set of Country values -- Module:RankingsRegistry holds which, since that
--- is a publishing decision rather than a schema one. where() already ORs a
--- list on a value-matched dimension, so nothing else had to change.
local LIST_VALUED = { park = true, manufacturer = true, product = true, status = true, country = true }

--- Order the label reads in when a scope carries more than one dimension.
local LABEL_ORDER = { 'travelling', 'propulsion', 'material', 'category', 'inversions', 'tracks',
	'product', 'manufacturer', 'park', 'state', 'country', 'year', 'status' }

--- Dimensions whose value is a comparison, `{ op = '>', value = 0 }`, rather
--- than a string. Kept as the table it arrived as: tostring() on it would put
--- "table: 0x…" into a WHERE clause.
local COMPARE_VALUED = { inversions = true, tracks = true }

--- The operators a comparison may use. A closed set, because the value reaches
--- SQL unquoted: anything outside it is dropped rather than passed through.
local COMPARE_OPS = { ['>'] = true, ['<'] = true, ['='] = true, ['>='] = true, ['<='] = true }

--- How a comparison reads in a scope's own label.
local COMPARE_WORDS = {
	['inversions>0'] = 'inverting',
	['inversions=0'] = 'non-inverting',
	['tracks>1'] = 'multi-track',
}

--- Above this many values, an unlabelled list collapses rather than reading
--- every member out. A continent is forty-seven countries; nobody wants that
--- as a section heading, and the caller that knows it is Europe should pass
--- `label` instead.
local LABEL_LIST_MAX = 4

local DEFAULT_FAMILIES = { attraction = true, park = true }

--- Columns only some tables carry, for callers building a SELECT list. Checked
--- live 2026-09-13, Height_Metric 2026-09-24, Status 2026-09-24, Closed
--- 2026-10-01. Not every
--- column: only the ones a consumer has had to ask about, since naming one a
--- table lacks kills the whole query.
local COLUMNS = {
	Roller_Coasters = { Park = true, Owner = true, Location = true, Manufacturer = true, Category1 = true, Country = true, Height_Metric = true, Status = true, Closed = true },
	Rides			= { Park = true, Owner = true, Location = true, Manufacturer = true, Category1 = true, Country = true, Height_Metric = true, Status = true, Closed = true },
	Water_Slides	= { Park = true, Location = true, Manufacturer = true, Category1 = true, Country = true, Height_Metric = true, Status = true, Closed = true },
	Amusement_Parks = { Operator = true, Location = true, Country = true },
}

--- Where an attraction's past locations live -- one table for every type.
local STINT_TABLE = 'Roller_Coaster_Past_Locations'

local BY_NAME = {}
for _, entry in ipairs(TABLES) do
	entry.columns = COLUMNS[entry.name] or {}
	BY_NAME[entry.name] = entry
end

--------------------------------------------------------------------------------
-- Dates
--------------------------------------------------------------------------------

--- Uncertain dates (migration/rebuild-2026-10.md A9). Beside a Date column, a
--- table may store the date as written in EDTF ("[..1989]", "199X", "1950~")
--- with the earliest and latest day it can be. The Date column itself holds
--- only exact dates, so "1989 or earlier" is in the bounds and nowhere else.
---
--- ONLY A CERTAIN DATE COUNTS (decided 2026-10-18). A question about a period
--- takes a row when its whole range sits inside the period, and never takes an
--- approximate one: "c. 1975" or "1993?" is in no year and no decade, since
--- the doubt is about the year itself. "1990s" is in the 1990s and "Summer
--- 2022" in 2022; "1989 or earlier" is in neither, but is certainly open by
--- 1989, which is what ranks it among the oldest.

--- Whether `column` on `tableName` has the EDTF and bounds beside it, live.
--- Naming them on a table without them kills the whole query.
--- @param tableName string
--- @param column string  'Opened', 'Closed'
--- @return boolean
function Scope.dateBounds(tableName, column)
	local field = column .. '_EDTF'
	return schemaState.isAdded(tableName, field) and schemaState.readsNew(tableName, field)
end

--- The years a date can fall in, as SQL: `lo` the earliest, `hi` the latest,
--- and `guard`, which a row must pass for either to mean anything. A table
--- without bounds gives its Date column's year for both.
--- @param tableName string
--- @param column string
--- @param prefix string|nil  'P.' in a join, where the columns are ambiguous
--- @return table  { lo, hi, guard, bounded }
function Scope.dateYears(tableName, column, prefix)
	local col = (prefix or '') .. column
	if not Scope.dateBounds(tableName, column) then
		return { lo = 'YEAR(' .. col .. ')', hi = 'YEAR(' .. col .. ')',
			guard = col .. ' IS NOT NULL', bounded = false }
	end
	return {
		lo = 'YEAR(' .. col .. '_Earliest)',
		hi = 'YEAR(' .. col .. '_Latest)',
		guard = '(' .. col .. '_EDTF NOT LIKE "%~%" AND ' .. col .. '_EDTF NOT LIKE "%?%")',
		bounded = true,
	}
end

--- The date certainly falls in these years. Either end may be nil.
--- @param tableName string
--- @param column string
--- @param fromYear number|nil
--- @param toYear number|nil
--- @param prefix string|nil
--- @return string
function Scope.dateInYears(tableName, column, fromYear, toYear, prefix)
	local y = Scope.dateYears(tableName, column, prefix)
	local parts = { y.guard }
	if fromYear then table.insert(parts, string.format('%s >= %d', y.lo, fromYear)) end
	if toYear then table.insert(parts, string.format('%s <= %d', y.hi, toYear)) end
	return table.concat(parts, ' AND ')
end

--- The period a date certainly falls in, `width` years wide and counted from
--- year 0: an expression giving the period's index (FLOOR(year / width)), and
--- the clause a row must meet to have one.
--- @param tableName string
--- @param column string
--- @param width number  1 for a year, 10 for a decade
--- @param prefix string|nil
--- @return string index, string where
function Scope.datePeriod(tableName, column, width, prefix)
	local y = Scope.dateYears(tableName, column, prefix)
	local function index(year)
		return width == 1 and year or string.format('FLOOR(%s/%s)', year, tostring(width))
	end
	local where = y.guard
	if y.bounded then where = where .. ' AND ' .. index(y.lo) .. ' = ' .. index(y.hi) end
	return index(y.lo), where
end

--- What to order rows by a date, oldest first ('asc') or newest first
--- ('desc'): the exact date, else the bound that never overstates. Oldest
--- first takes the latest a date can be, so "1971 or earlier" ranks as 1971;
--- newest first takes the earliest, so "2024 or earlier" has none. NULL for an
--- approximate date and a row with none, which a caller sorts last.
--- @param tableName string
--- @param column string
--- @param direction string  'asc' or 'desc'
--- @param prefix string|nil
--- @return string
function Scope.dateOrder(tableName, column, direction, prefix)
	local col = (prefix or '') .. column
	if not Scope.dateBounds(tableName, column) then return col end
	return string.format('IF(%s_EDTF LIKE "%%~%%" OR %s_EDTF LIKE "%%?%%", NULL, COALESCE(%s, %s_%s))',
		col, col, col, col, direction == 'desc' and 'Earliest' or 'Latest')
end

--------------------------------------------------------------------------------
-- Construction
--------------------------------------------------------------------------------

--- @param args table|nil  Any of country, state, park, manufacturer, product,
---		   category, material, year, status, travelling. park, manufacturer, product and
---		   status also take a list, matching any member. Omit all of them for
---		   the whole wiki — the scope Coasterpedia:Statistics runs under.
--- @return table scope
function Scope.new(args)
	checkType('Module:Scope.new', 1, args, 'table', true)
	args = args or {}

	local self = setmetatable({ dimensions = {}, titleCache = {} }, Scope)

	-- A caller that already has a name for the scope passes it, and label()
	-- says that instead of reciting the dimensions. A continent is the case
	-- this exists for: 'Europe' rather than forty-seven country names.
	if args.label ~= nil and args.label ~= '' then
		self.explicitLabel = tostring(args.label)
	end

	for _, key in ipairs(LABEL_ORDER) do
		local value = args[key]
		if COMPARE_VALUED[key] then
			if type(value) == 'table' and COMPARE_OPS[value.op] and tonumber(value.value) then
				self.dimensions[key] = { op = value.op, value = tonumber(value.value) }
			end
		elseif type(value) == 'table' and LIST_VALUED[key] then
			local list = {}
			for _, v in ipairs(value) do
				if v ~= nil and v ~= '' then table.insert(list, tostring(v)) end
			end
			if #list > 0 then self.dimensions[key] = list end
		elseif value ~= nil and value ~= '' then
			if key == 'year' then
				local n = tonumber(value)
				if n then self.dimensions[key] = n end
			elseif key == 'travelling' then
				-- A switch, not a value: anything but an explicit no turns it on.
				local v = tostring(value):lower()
				if v ~= 'no' and v ~= 'false' and v ~= '0' then
					self.dimensions[key] = true
				end
			else
				self.dimensions[key] = tostring(value)
			end
		end
	end

	return self
end

--------------------------------------------------------------------------------
-- Interrogation
--------------------------------------------------------------------------------

--- True when no dimension is set: the whole wiki, no WHERE clause anywhere.
--- @return boolean
function Scope:isEmpty()
	return next(self.dimensions) == nil
end

--- Whether every dimension this scope carries can be asked of `tableName`.
--- @param tableName string
--- @return boolean
function Scope:appliesTo(tableName)
	checkType('Module:Scope.appliesTo', 1, tableName, 'string')
	local entry = BY_NAME[tableName]
	if not entry then return false end
	for key in pairs(self.dimensions) do
		if not entry.dimensions[key] then return false end
	end
	return true
end

--- Every registered table this scope applies to, in vocabulary order
--- (coaster, ride, slide, park).
--- @param opts table|nil  `attractionsOnly = true` drops Amusement_Parks;
---		   `families = { 'product' }` asks for other kinds of row instead of
---		   attractions and parks; `names = { ... }` keeps only those tables.
--- @return table[]	 `{ name, label, plural, kind, family }` entries.
function Scope:tables(opts)
	checkType('Module:Scope.tables', 1, opts, 'table', true)
	opts = opts or {}

	local families = DEFAULT_FAMILIES
	if opts.families then
		families = {}
		for _, f in ipairs(opts.families) do families[f] = true end
	end
	if opts.attractionsOnly then families = { attraction = true } end

	local names
	if opts.names then
		names = {}
		for _, n in ipairs(opts.names) do names[n] = true end
	end

	local out = {}
	for _, entry in ipairs(TABLES) do
		if families[entry.family] and (not names or names[entry.name])
			and self:appliesTo(entry.name) then
			table.insert(out, {
				name = entry.name, label = entry.label, plural = entry.plural,
				kind = entry.kind, family = entry.family,
			})
		end
	end
	return out
end

--- Registry entry for a table, or nil.
--- @param tableName string
--- @return table|nil
function Scope.entry(tableName)
	return BY_NAME[tableName]
end

--- Every title `pageName` answers to, including the titles of redirects that
--- point at it. Cached per scope, so a tally asking about the same manufacturer
--- across three tables pays for one lookup.
--- @param pageName string
--- @return string[]
function Scope:titlesFor(pageName)
	if not self.titleCache[pageName] then
		self:primeTitles({ pageName })
	end
	return self.titleCache[pageName]
end

--- Resolve every uncached page in one query rather than one each.
--- @param pages string[]
--- @return table self
function Scope:primeTitles(pages)
	local wanted = {}
	for _, page in ipairs(pages) do
		if not self.titleCache[page] then table.insert(wanted, page) end
	end
	if #wanted == 1 then
		local titles = cargoUtils.findAllTitlesForPage(wanted[1])
		if not titles or #titles == 0 then titles = { wanted[1] } end
		self.titleCache[wanted[1]] = titles
	elseif #wanted > 1 then
		for page, titles in pairs(cargoUtils.findAllTitlesForPages(wanted)) do
			self.titleCache[page] = titles
		end
	end
	return self
end

--- Hand over titles a caller has already resolved, so the scope never asks again.
--- @param pageName string
--- @param titles string[]
--- @return table self
function Scope:withTitles(pageName, titles)
	checkType('Module:Scope.withTitles', 1, pageName, 'string')
	checkType('Module:Scope.withTitles', 2, titles, 'table')
	self.titleCache[pageName] = titles
	return self
end

local function asList(value)
	return type(value) == 'table' and value or { value }
end

--- Every title reaching any of a page-valued dimension's pages.
local function titlesForValue(self, value)
	local pages = asList(value)
	self:primeTitles(pages)
	local all = {}
	for _, page in ipairs(pages) do
		for _, t in ipairs(self.titleCache[page]) do table.insert(all, t) end
	end
	return all
end

--- One dimension's clause. `prefix` qualifies every column it names -- '' on a
--- single table, 'P.' in a join where both tables carry Country and Opened and
--- an unqualified name is ambiguous, which kills the whole query.
local function clauseFor(self, key, value, spec, tableName, prefix)
	if spec.match == 'value' then
		local arms = {}
		for _, v in ipairs(asList(value)) do
			table.insert(arms, cargoUtils.buildValueMatchClause(prefix .. spec.column, v))
		end
		return #arms == 1 and arms[1] or ('(' .. table.concat(arms, ' OR ') .. ')')
	elseif spec.match == 'wikilink' then
		return cargoUtils.buildWikilinkMatchClause(prefix .. spec.column, titlesForValue(self, value))
	elseif spec.match == 'product' then
		-- Unqualified: ProductSchema writes the column itself. Product is an
		-- attraction column only, so it is never ambiguous in a stint join.
		return schema.productMatchClause(tableName, titlesForValue(self, value))
	elseif spec.match == 'title' then
		local arms = {}
		for _, v in ipairs(asList(value)) do
			table.insert(arms, string.format('%s%s = "%s"', prefix, spec.column, cargoUtils.escapeSql(v)))
		end
		return #arms == 1 and arms[1] or ('(' .. table.concat(arms, ' OR ') .. ')')
	elseif spec.match == 'year' then
		return Scope.dateInYears(tableName, spec.column, value, value, prefix)
	elseif spec.match == 'travelling' then
		return Travelling.clause(tableName)
	elseif spec.match == 'compare' then
		local column = prefix .. spec.column
		return string.format('(%s IS NOT NULL AND %s %s %d)', column, column, value.op, value.value)
	elseif spec.match == 'category' then
		local safe = cargoUtils.escapeLikePattern(value)
		local arms = {}
		for _, column in ipairs(spec.columns) do
			table.insert(arms, string.format('%s%s LIKE "%%%s%%"', prefix, column, safe))
		end
		return '(' .. table.concat(arms, ' OR ') .. ')'
	end
	return nil
end

--- Every dimension's clause, ANDed, in LABEL_ORDER -- which doubles as a
--- stable clause order, so the emitted SQL is deterministic and testable.
--- `place(key)` answers `spec, tableName, prefix` for a dimension.
local function clauses(self, place)
	local parts = {}
	for _, key in ipairs(LABEL_ORDER) do
		local value = self.dimensions[key]
		if value ~= nil then
			local spec, tableName, prefix = place(key)
			local clause = clauseFor(self, key, value, spec, tableName, prefix)
			if clause then table.insert(parts, clause) end
		end
	end
	if #parts == 0 then return nil end
	return table.concat(parts, ' AND ')
end

--- The WHERE clause for one table.
--- @param tableName string
--- @return string|nil	nil when the scope places no constraint on this table —
---			an empty scope — so callers can omit `where` entirely rather than
---			sending a tautology. Also nil when the scope does not apply, which
---			callers must test with appliesTo() first; a nil here is never a
---			licence to query the whole table by accident, so appliesTo() is the
---			guard and this is the payload.
function Scope:where(tableName)
	checkType('Module:Scope.where', 1, tableName, 'string')
	if not self:appliesTo(tableName) then return nil end

	local entry = BY_NAME[tableName]
	return clauses(self, function(key)
		return entry.dimensions[key], tableName, ''
	end)
end

--- Dimensions that describe the attraction as it is NOW, and so cannot be
--- asked of a past stint: it has no status of its own, and whether it
--- travels is Module:Travelling's reading of the current Park and Location.
local NOT_OF_A_STINT = { status = true, travelling = true }

--- Whether this scope can be asked of past stints joined to `attractionTable`.
--- @param attractionTable string
--- @return boolean
function Scope:appliesToStints(attractionTable)
	checkType('Module:Scope.appliesToStints', 1, attractionTable, 'string')
	local stint, parent = BY_NAME[STINT_TABLE], BY_NAME[attractionTable]
	if not parent or parent.family ~= 'attraction' then return false end
	for key in pairs(self.dimensions) do
		if NOT_OF_A_STINT[key] or not (stint.dimensions[key] or parent.dimensions[key]) then
			return false
		end
	end
	return true
end

--- The WHERE clause for past stints joined to their attraction, guard included.
---
--- Where and when come from the STINT -- country, state, park, year: a coaster
--- that ran at Flamingo Land from 1991 to 2005 was a British coaster then,
--- whatever country it is in now. What it is comes from the ATTRACTION --
--- class, material, inversions, manufacturer: a stint has no columns for
--- those, and they did not change when it moved.
---
--- Past_Locations holds stints for every attraction type, and the join is a
--- LEFT OUTER one, so a stint of a water slide joined to Roller_Coasters comes
--- back with every attraction column NULL. The attraction's own guard is what
--- drops those: `<parent>._pageNamespace = 0` is false on a NULL row.
---
--- @param stintAlias string  e.g. 'P', as the query's `tables` names it
--- @param attractionTable string
--- @param parentAlias string e.g. 'R'
--- @return string|nil  nil when the scope cannot be asked of stints
function Scope:stintFilter(stintAlias, attractionTable, parentAlias)
	checkType('Module:Scope.stintFilter', 1, stintAlias, 'string')
	checkType('Module:Scope.stintFilter', 2, attractionTable, 'string')
	checkType('Module:Scope.stintFilter', 3, parentAlias, 'string')
	if not self:appliesToStints(attractionTable) then return nil end

	local stint, parent = BY_NAME[STINT_TABLE], BY_NAME[attractionTable]
	local where = clauses(self, function(key)
		if stint.dimensions[key] then
			return stint.dimensions[key], STINT_TABLE, stintAlias .. '.'
		end
		return parent.dimensions[key], attractionTable, parentAlias .. '.'
	end)
	local guard = stintAlias .. '._pageNamespace = 0 AND ' .. parentAlias .. '._pageNamespace = 0'
	return where and (where .. ' AND ' .. guard) or guard
end

--- where() plus the main-namespace guard every data module needs, so the result
--- is never nil and never forgets the guard.
--- @param tableName string
--- @param qualifier string|nil  table name to qualify the guard with, for a
---		   joined query where _pageNamespace is ambiguous.
--- @return string
function Scope:filter(tableName, qualifier)
	local guard = (qualifier and (qualifier .. '.') or '') .. '_pageNamespace = 0'
	local where = self:where(tableName)
	return where and (where .. ' AND ' .. guard) or guard
end

--- A human label for the scope, for section headings and empty-state copy.
--- @return string	'the wiki' for an empty scope.
function Scope:label()
	if self.explicitLabel then return self.explicitLabel end
	if self:isEmpty() then return 'the wiki' end
	local parts = {}
	for _, key in ipairs(LABEL_ORDER) do
		local value = self.dimensions[key]
		if value == true then
			table.insert(parts, 'travelling')
		elseif COMPARE_VALUED[key] and value then
			table.insert(parts, COMPARE_WORDS[key .. value.op .. value.value]
				or (key .. ' ' .. value.op .. ' ' .. value.value))
		elseif type(value) == 'table' then
			if #value > LABEL_LIST_MAX then
				table.insert(parts, string.format('%s and %d others', value[1], #value - 1))
			else
				table.insert(parts, table.concat(value, ' or '))
			end
		elseif value ~= nil then
			table.insert(parts, tostring(value))
		end
	end
	return table.concat(parts, ', ')
end

--------------------------------------------------------------------------------

Scope.TABLES = TABLES
Scope.PAGE_VALUED = PAGE_VALUED
Scope.STINT_TABLE = STINT_TABLE

return Scope
