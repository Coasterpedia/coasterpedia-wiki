--[[
	Module:LinkTally

	Group a wikilink-valued column across the attraction tables and merge the
	counts onto the page each link actually resolves to.

	Extracted from Module:ManufacturerTally 2026-09-12, when parks turned out to
	need exactly the same thing: Manufacturer and Park are both columns holding
	a wikilink, a piped wikilink, or several of either slash-joined, and both
	want one row per page rather than one row per spelling.

	Render-free, per the Module:ParkRoster contract. Enrichment -- a firm's
	preferred name, a park's status -- belongs to the caller, because the table
	it comes from differs.

	See design-system/DR-004-scoped-aggregates.md §5.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')

local LinkTally = {}

--- Per-table query ceiling. Merging correctly needs every value, not a
--- pre-merge top N -- a value placing fourth on each of three tables can
--- outrank one placing first on a single table. Cargo's own default of 100 is
--- too low for an unscoped read.
local QUERY_LIMIT = 500

--- Ceiling for a per-page read, which is one row per attraction rather than
--- per value. Only scoped reads ask for one: a manufacturer's range, not the wiki.
local PER_PAGE_LIMIT = 5000


--- @param scope table	a Module:Scope instance
--- @param column string  the wikilink column to group on, e.g. 'Manufacturer'
--- @param opts table|nil  `{ limit = 12 }` rows after merging; `{ tables = {...} }`
---		   to restrict which attraction tables are asked; `{ linkedOnly = true }`
---		   to skip values holding no wikilink, whose text is a name rather than
---		   a title; `{ perPage = true }` to read one row per attraction and count
---		   in Lua. Cargo groups case-blind, so a grouped read files
---		   "[[AquaLoop (WhiteWater West Product)]]" in the same bucket as the
---		   page's 19 correct links, under either spelling. Exact counts per title
---		   need the per-page read; keep it to scoped reads.
--- @return table[]	 `{ target, total, counts = { coaster, ride, slide } }`,
---			ordered by total descending then target ascending. Ties break on
---			name so the order is stable between parses; an unstable ranking
---			would churn the parser cache on every re-render.
function LinkTally.forScope(scope, column, opts)
	checkType('Module:LinkTally.forScope', 1, scope, 'table')
	checkType('Module:LinkTally.forScope', 2, column, 'string')
	checkType('Module:LinkTally.forScope', 3, opts, 'table', true)
	opts = opts or {}

	local wanted = opts.tables
	local raw = {}
	for _, entry in ipairs(scope:tables({ attractionsOnly = true })) do
		local ask = true
		if wanted then
			ask = false
			for _, name in ipairs(wanted) do
				if name == entry.name then ask = true end
			end
		end

		if ask then
			local where = scope:filter(entry.name)

			local rows
			if opts.perPage then
				-- Grouped on the page, so a list column comes back whole rather
				-- than once per member a HOLDS join matched.
				rows = cargo.query(entry.name, '_pageID=Page,' .. column .. '=Value', {
					where = where,
					groupBy = '_pageID',
					limit = tostring(PER_PAGE_LIMIT),
				})
			else
				rows = cargo.query(entry.name, column .. '=Value, COUNT(DISTINCT _pageID)=N', {
					where = where,
					groupBy = column,
					orderBy = 'N DESC',
					limit = tostring(QUERY_LIMIT),
				})
			end

			for _, row in ipairs(rows) do
				if row.Value and row.Value ~= ''
					and (not opts.linkedOnly or row.Value:find('[[', 1, true)) then
					table.insert(raw, { kind = entry.kind, value = row.Value,
						n = opts.perPage and 1 or tonumber(row.N) or 0 })
				end
			end
		end
	end

	-- A slash-joined value -- "[[Mack Rides]] / [[Ihle]]" -- counts for both
	-- targets, so one row can contribute its count more than once. These fields
	-- are slash-joined Strings, not Cargo lists, so this is string work rather
	-- than HOLDS.
	-- MediaWiki capitalises a title's first letter, so [[infinity Jump]] is the
	-- page Infinity Jump; the title lookup below matches exactly.
	local lang = mw.language.getContentLanguage()
	local seen, distinct = {}, {}
	for _, item in ipairs(raw) do
		item.targets = cargoUtils.extractLinkTargets(item.value)
		for i, t in ipairs(item.targets) do
			local normalised = lang:ucfirst(t:gsub('_', ' '):match('^%s*(.-)%s*$'))
			item.targets[i] = normalised
			if not seen[normalised] then
				seen[normalised] = true
				table.insert(distinct, normalised)
			end
		end
	end

	-- One query for every target, so two spellings of one page tally as one. A
	-- redlinked target keeps itself: it is still a value.
	local canonical = cargoUtils.resolvePageTitles(distinct)

	local byTarget = {}
	for _, item in ipairs(raw) do
		-- One count per page per target, even when a value links it twice or
		-- through a redirect and the page both.
		local counted = {}
		for _, t in ipairs(item.targets) do
			local key = canonical[t] or t
			if not counted[key] then
				counted[key] = true
				local bucket = byTarget[key]
				if not bucket then
					bucket = { target = key, total = 0, counts = { coaster = 0, ride = 0, slide = 0 } }
					byTarget[key] = bucket
				end
				bucket.counts[item.kind] = (bucket.counts[item.kind] or 0) + item.n
				bucket.total = bucket.total + item.n
			end
		end
	end

	local out = {}
	for _, bucket in pairs(byTarget) do table.insert(out, bucket) end

	table.sort(out, function(a, b)
		if a.total ~= b.total then return a.total > b.total end
		return a.target < b.target
	end)

	if opts.limit and #out > opts.limit then
		for i = #out, opts.limit + 1, -1 do out[i] = nil end
	end

	return out
end

return LinkTally
