-- Module:AttractionBrowser/Enricher/ParkCounts
--
-- Enricher for the parks browser.
-- Queries Roller_Coasters, Rides, and Water_Slides to count how many
-- attractions each park has, then decorates the result rows with those counts.
--
-- The counts are returned as stats entries so they render in the result row
-- stat strip alongside any other stats defined in the config.
--
-- Usage: listed in the enrichers array of Module:AttractionBrowser/Parks.
-- Called by Module:AttractionBrowser p._query after the main result set
-- is assembled.  The function signature must be:
--
--   enrich(results, pageTitles) → results
--
-- where:
--   results    = the assembled result rows table (modified in place)
--   pageTitles = array of _pageTitle strings for the current page of results
--
-- Park matching strategy:
-- The Park column in attraction tables stores wikilinks, e.g. [[Alton Towers]]
-- or [[Alton Towers|Alton]] -- and, since a park may have been renamed, may
-- also link to one of its REDIRECTS rather than its current canonical title
-- (e.g. [[Alton Towers Resort]] if that's an old name with a redirect to the
-- current page). countAttractions expands each park's redirect set via
-- Module:CargoUtils.findAllTitlesForPage before matching, so attractions
-- linked via an old name are still counted against the right park.
--
-- A single Cargo query per attraction table fetches matching rows; each
-- row's Park field is mapped back to its CANONICAL park title (not
-- whichever alias was actually linked) via an alias→canonical lookup, so
-- counts always land on the same key used elsewhere for that park
-- (row.pageTitle).

local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')

-- Query one attraction table and return a map of canonical park pageTitle
-- → count. Builds the alias→canonical lookup and the WHERE clause from
-- the full alias set (canonical titles plus their redirects) for the
-- given park page titles, so attractions linked to an old/redirected
-- park name are still attributed to the right park.
local function countAttractions(tableName, pageTitles)
	if #pageTitles == 0 then return {} end

	-- Build alias -> canonical lookup and the flat list of all aliases
	-- (across all parks in this batch) to match against.
	local aliasToCanonical = {}
	local allAliases = {}
	for _, pt in ipairs(pageTitles) do
		for _, alias in ipairs(cargoUtils.findAllTitlesForPage(pt)) do
			aliasToCanonical[alias] = pt
			table.insert(allAliases, alias)
		end
	end

	local whereClause = cargoUtils.buildWikilinkMatchClause('Park', allAliases)
	if not whereClause then return {} end

	local rows = cargo.query(
		tableName,
		'Park,COUNT(DISTINCT _pageID)=Count',
		{
			where   = whereClause .. ' AND _pageNamespace = 0 AND status="Operating"',
			groupBy = 'Park',
			limit   = 5000,
		}
	)

	local counts = {}
	for _, row in ipairs(rows) do
		local target = cargoUtils.extractLinkTarget(row.Park)
		local canonical = target and aliasToCanonical[target]
		if canonical then
			counts[canonical] = (counts[canonical] or 0) + (tonumber(row.Count) or 0)
		end
	end

	return counts
end

-- Main enricher function called by Module:AttractionBrowser
local function enrich(results, pageTitles)
	if #pageTitles == 0 then return results end

	-- Fetch counts from all three attraction tables in parallel
	-- (Lua is single-threaded so this is sequential, but each is one query)
	local coasterCounts   = countAttractions('Roller_Coasters', pageTitles)
	local rideCounts      = countAttractions('Rides',           pageTitles)
	local slideCounts     = countAttractions('Water_Slides',    pageTitles)

	-- Decorate each result row with attraction count stats
	for _, row in ipairs(results) do
		local pt      = row.pageTitle
		local coasters = coasterCounts[pt] or 0
		local rides    = rideCounts[pt]    or 0
		local slides   = slideCounts[pt]   or 0

		-- Only add counts that are > 0 to avoid cluttering rows for small parks
		if coasters > 0 then
			table.insert(row.stats, {
				key         = 'coasters',
				label       = 'Coasters',
				value       = coasters,
				unit        = coasters == 1 and 'coaster' or 'coasters',
				convertable = false,
				stat        = 'default',
			})
		end
		if rides > 0 then
			table.insert(row.stats, {
				key         = 'rides',
				label       = 'Rides',
				value       = rides,
				unit        = rides == 1 and 'ride' or 'rides',
				convertable = false,
				stat        = 'default',
			})
		end
		if slides > 0 then
			table.insert(row.stats, {
				key         = 'slides',
				label       = 'Slides',
				value       = slides,
				unit        = slides == 1 and 'slide' or 'slides',
				convertable = false,
				stat        = 'default',
			})
		end
	end

	return results
end

return { enrich = enrich, _countAttractions = countAttractions }
