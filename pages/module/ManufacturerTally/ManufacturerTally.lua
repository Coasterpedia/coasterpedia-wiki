--[[
	Module:ManufacturerTally

	One merged ranking of the manufacturers active in a scope, spanning roller
	coasters, rides and water slides rather than one table at a time.

	Render-free, per the Module:ParkRoster contract: it returns plain rows and
	takes no view on how they are drawn. Coasterpedia:Statistics draws them as a
	horizontal bar chart; a country page draws a stacked bar with four tabular
	columns. Both read the same rows.

	Merging is what makes this worth extracting. In Germany, Mack Rides is 33
	roller coasters and 97 rides -- 130 and first. Asked one table at a time, it
	is 32 and fourth, which is the number the wiki currently shows.

	See design-system/DR-004-scoped-aggregates.md §5.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')
local LinkTally = require('Module:LinkTally')

local Tally = {}

--- Per-table query ceiling. Merging correctly needs every manufacturer, not a
--- pre-merge top N -- a firm placing fourth on each of three tables can outrank
--- one placing first on a single table. Cargo's own default is 100, which is too
--- low for an unscoped read: the whole wiki carries manufacturers in the
--- thousands. 500 per table, ordered by count, is the compromise -- a firm
--- outside the top 500 of every table cannot reach a merged top 20.
--- Rows to resolve display names for. Naming costs exactly one query no matter
--- how many rows it covers, but the IN-list has to be sane, and an unbounded
--- ranking is not a thing anyone reads anyway. A caller asking for a top ten
--- gets names; one asking for every manufacturer on the wiki gets page titles.
local NAME_LIMIT = 60

--------------------------------------------------------------------------------
-- Display names
--------------------------------------------------------------------------------

--- Fill in `display` from each manufacturer's own article.
---
--- A firm's page title and the name it calls itself are not always the same:
--- [[Maurer Rides]] is "Maurer Rides GmbH" on the page. Resolving the link
--- target to the page and then reading the name off it is what lets one row
--- carry both -- the target to link to, the name to print.
---
--- One query for the whole set, run after the limit so its cost is bounded by
--- what is actually being shown rather than by the size of the scope.
---
--- @param rows table[]  mutated in place; every row gets a `display`.
local function resolveDisplayNames(rows)
	for _, row in ipairs(rows) do row.display = row.target end
	if #rows == 0 then return end

	local pages = {}
	for _, row in ipairs(rows) do table.insert(pages, row.target) end

	local found = cargo.query('Manufacturers', '_pageName=Page, Name=Name, Country=Country', {
		where = '_pageName IN (' .. cargoUtils.quoteList(pages) .. ')',
		limit = tostring(#pages),
	})

	local named, homes = {}, {}
	for _, row in ipairs(found) do
		if row.Name and row.Name ~= '' then named[row.Page] = row.Name end
		if row.Country and row.Country ~= '' then homes[row.Page] = row.Country end
	end

	-- A manufacturer with no Manufacturers row -- a redlink, or an article
	-- without the infobox -- keeps its page title rather than vanishing.
	for _, row in ipairs(rows) do
		row.display = named[row.target] or row.target
		row.home = homes[row.target]
	end
end

--------------------------------------------------------------------------------
-- Tally
--------------------------------------------------------------------------------

--- @param scope table	a Module:Scope instance
--- @param opts table|nil  `{ limit = 12 }` rows returned after merging; omit for
---		   all of them.
--- @return table[]	 `{ target, total, counts = { coaster, ride, slide } }`,
---			ordered by total descending then target ascending. Empty when the
---			scope reaches no attraction table.
function Tally.forScope(scope, opts)
	checkType('Module:ManufacturerTally.forScope', 1, scope, 'table')
	checkType('Module:ManufacturerTally.forScope', 2, opts, 'table', true)
	opts = opts or {}

	-- Amusement_Parks has no Manufacturer column, so LinkTally's attractions-only
	-- default is exactly right here and no table list is passed.
	local out = LinkTally.forScope(scope, 'Manufacturer', { limit = opts.limit })

	if opts.names ~= false and #out <= NAME_LIMIT then
		resolveDisplayNames(out)
	else
		for _, row in ipairs(out) do row.display = row.target end
	end

	return out
end

--- The manufacturers based in a scope, with what each has built worldwide.
---
--- About where the FIRMS are, not where their rides are: a German park buys
--- plenty of Italian and Swiss rides, and ranking by what is installed would put
--- them on a German page. The totals are worldwide because that is the number
--- that is interesting about a manufacturer.
---
--- A firm with an article here but nothing attributed to it yet is kept at
--- zero; dropping it would misreport the country.
---
--- @param scope table	a Module:Scope instance; only its country and status
---		   reach the Manufacturers table.
--- @return table[]	 `{ target, display, status, total, counts }`, total
---			descending then name. Empty when the scope cannot ask Manufacturers.
function Tally.basedIn(scope)
	checkType('Module:ManufacturerTally.basedIn', 1, scope, 'table')
	if scope:isEmpty() or not scope:appliesTo('Manufacturers') then return {} end

	local rows = cargo.query('Manufacturers', '_pageName=Page, Name=Name, Status=Status', {
		where = scope:filter('Manufacturers'),
		limit = '200',
	})
	if #rows == 0 then return {} end

	local based = {}
	for _, row in ipairs(rows) do
		based[row.Page] = { display = (row.Name and row.Name ~= '') and row.Name or row.Page, status = row.Status }
	end

	-- Names are skipped: the query above already supplied them for the firms
	-- that survive the filter.
	local Scope = require('Module:Scope')
	local kept = {}
	for _, row in ipairs(Tally.forScope(Scope.new(), { names = false })) do
		local firm = based[row.target]
		if firm then
			row.display, row.status = firm.display, firm.status
			table.insert(kept, row)
			based[row.target] = nil
		end
	end
	for page, firm in pairs(based) do
		table.insert(kept, {
			target = page, display = firm.display, status = firm.status,
			total = 0, counts = { coaster = 0, ride = 0, slide = 0 },
		})
	end

	table.sort(kept, function(a, b)
		if a.total ~= b.total then return a.total > b.total end
		return a.display < b.display
	end)
	return kept
end

return Tally
