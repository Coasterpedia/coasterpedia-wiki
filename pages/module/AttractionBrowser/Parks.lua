-- Module:AttractionBrowser/Parks
--
-- Config for the amusement parks browser.
-- Loaded automatically by Module:AttractionBrowser when config_name=parks.
--
-- Enricher: Module:AttractionBrowser/Enricher/ParkCounts
-- Queries Roller_Coasters, Rides, and Water_Slides to count attractions
-- per park, matching on the Park column via wikilink-aware lookup.

return {

	mainTable     = 'Amusement_Parks',
	title         = 'Parks',
	noResultsText = 'No parks match these filters.',
	pastLocations = false,
	historyTable  = 'History',

	-- No sortKeyField: parks do not have a sort key field

	image = {
		column   = 'Image',
		fallback = 'File:WikimediaUI-Image-ltr.svg',
		-- A park's documented photos are the ones filed as being OF the park,
		-- not the thousands of ride photos taken at it. Attraction browsers
		-- leave this out and get the default 'attraction' gather.
		subject  = 'park',
	},

	-- Simple comma-joined subtitle: Location, State, Country
	-- Location is a wikitext field (may contain links) so the Lua stripLinks
	-- function will clean it up before display.
	subtitle = { 'Location', 'State', 'Country' },

	-- No storedUnit: parks have no unit-convertable measurements

	filters = {
		{
			type = 'search',
			columns = { 'Name', '_pageTitle', 'Location' },
			placeholder = 'Search by name or location\226\128\166', -- UTF-8 for …
			historyType = 'name'
		},

		{ type = 'status' },

		{ type = 'country' },

		-- Whether the list shows a photo of the park: the infobox's own, or one
		-- documented as being of the park. Both ways round, so it also finds the
		-- gaps.
		{ type = 'photo', collapsed = true },

		{
			type           = 'list',
			columns        = { 'Owner', 'Operator' },
			label          = 'Owner/Operator',
			pill           = false,
			historyType    = { 'owner', 'operator' },
			formerStatuses = { 'defunct' },
			hideUnknown    = true,
		},

		{
			type      = 'range',
			column    = 'Opened',
			label     = 'Opened',
			fieldType = 'date',
			stat      = false,
			sort      = { asc = 'Opened (oldest first)', desc = 'Opened (newest first)' },
		},
	
		{
			type      = 'range',
			column    = 'Closed',
			label     = 'Closed',
			fieldType = 'date',
			stat      = false,
			sort      = { asc = 'Closed (oldest first)', desc = 'Closed (newest first)' },
		},

	},

	-- Enrichers run after the main query and decorate each result row with
	-- additional computed data.  Each entry names a Lua submodule that exports
	-- a single function: enrich(results, pagetitles) → decorated results.
	enrichers = {
		'Module:AttractionBrowser/Enricher/ParkCounts',
	},

	-- Stats an enricher adds, which no range filter declares. The gadget draws
	-- one column per entry; `key` matches the stat's key. Not sortable: nothing
	-- in the main query knows the count. `hideUnit` drops "coasters" from the
	-- cell when the column heading already says it.
	enrichedStats = {
		{ key = 'coasters', label = 'Coasters', hideUnit = true },
		{ key = 'rides',    label = 'Rides',    hideUnit = true },
		{ key = 'slides',   label = 'Slides',   hideUnit = true },
	},

}
