-- Module:AttractionBrowser/Coasters
--
-- Config for the roller coasters attraction browser.
-- Loaded automatically by Module:AttractionBrowser when config_name=coasters
-- is passed to any #invoke call or to the JS gadget via p.getConfig.
--
-- Config reference: see Module:AttractionBrowser for full documentation.

return {

	mainTable     = 'Roller_Coasters',
	sortKeyField  = 'Name_sortKey',
	title         = 'Coasters',
	noResultsText = 'No coasters match these filters.',
	pastLocations = true,
	historyTable      = 'History',
	historyByLocation = true,

	image = {
		column   = 'Image',
		fallback = 'File:WikimediaUI-Image-ltr.svg',
	},

	subtitle = {
		strategy      = 'attraction_location',
		-- parkField, ownerField, locationField all default to
		-- 'Park'/'Owner'/'Location' if omitted. Set a field to false to skip
		-- it (e.g. ownerField = false for tables with no Owner column).
	},

	storedUnit = {
		column        = 'Units',
		imperialValue = 'imperial',
	},

	-- `collapsed = true` starts a group shut on desktop (a phone shuts them all),
	-- unless the URL arrives with it set. For the rarely used ones: open, this
	-- panel ran to twice the height of a page of results.
	filters = {
		{
			-- Name stays first: the gadget keys the filter on columns[1].
			-- _pageTitle catches the disambiguator that tells two same-named
			-- coasters apart; Owner makes a travelling coaster findable by the
			-- showman running it now, as the past-locations search already does for
			-- the showmen who ran it before.
			type = 'search',
			columns = { 'Name', '_pageTitle', 'Park', 'Owner' },
			placeholder = 'Search by name, past name, park or owner\226\128\166', -- UTF-8 for …
			-- Reaches the History rows declared above: found by a name it no
			-- longer carries, at its current park or at a past one.
			historyType = 'name',
		},
		
		{ type = 'status' },

		{ type = 'country' },

		-- Module:Travelling's rule, as one tick. `label` heads the group and
		-- `optionLabel` names the tick; both optional. Only Roller_Coasters and
		-- Rides can express the rule, so any other table drops it.
		{ type = 'travelling', collapsed = true },

		-- Has it ever stood anywhere else: a past location or none. The year
		-- pages link here for the year's new and moved attractions.
		{ type = 'moved', collapsed = true },

		-- Whether the list shows a photo for it: the infobox's own, or one
		-- documented on a File page. Both ways round, so it also finds the gaps.
		{ type = 'photo', collapsed = true },

		{
			type          = 'list',
			columns       = { 'Class' },
			label         = 'Class',
			pill          = true,
			pillShowNull  = true,
			nullMeansValue = 'roller',
			collapsed     = true,
		},

		-- Manufacturer -> Product -> Variant as one control. No componentTable:
		-- Roller_Coasters.Product is the attraction's own list, which cannot
		-- pair several products with their variants. The block still keys its
		-- options on the page rather
		-- than the display name, so two products sharing a short name stay apart.
		{ type = 'product', productTable = 'Roller_Coaster_Products',
		  variantTable = 'Roller_Coaster_Product_Variants', manufacturerPill = true,
		  collapsed = true },

		{
			type    = 'list',
			columns = { 'Category1', 'Category2', 'Category3', 'Category4', 'Category5', 'Category6' },
			label   = 'Type',
			pill    = true,
			argKey  = 'type',
		},

		-- What the track is made of, from its own column since the 2026-10
		-- rebuild took it out of Category1.
		{
			type    = 'list',
			columns = { 'Track_Material' },
			label   = 'Track material',
			pill    = true,
			argKey  = 'material',
		},
	
		{
			type    = 'list',
			columns = { 'Support_Material' },
			label   = 'Support material',
			pill    = true,
			argKey  = 'support_material',
			nullMeansValue = 'Same as the track'
		},

		{
			type = 'list',
			label='Restraints',
			columns = {'Restraints'},
			-- A Cargo list: a car can carry two.
			listField     = true,
			listDelimiter = '#',
			pill = false,
			collapsed = true,
		},

		{
			type = 'list',
			label='Layout',
			columns = {'Layout'},
			pill = false,
			nullMeansValue = 'Unspecified',
			collapsed = true,
		},

		-- Auxiliary-table list filter: the values live in Coaster_Elements
		-- (populated by Module:ElementBox), one row per article, joined back by
		-- page title. `listField` marks Element as a Cargo list column so the
		-- filter matches with HOLDS; `listDelimiter` must match the delimiter
		-- Module:ElementBox declares. Pills aren't supported for aux-table
		-- filters -- the values aren't on the main row.
		{
			type          = 'list',
			label         = 'Elements',
			columns       = { 'Element' },
			table         = 'Coaster_Elements',
			listField     = true,
			listDelimiter = '#',
			argKey        = 'element',
			pill          = false,
			collapsed     = true,
		},

		{
			type         = 'range',
			column       = 'Height',
			label        = 'Height',
			unitSuffix   = { metric = 'm', imperial = 'ft' },
			metricColumn = 'Height_Metric',
			statLabel    = 'tall',
			stat         = 'default',
			sort         = { asc = 'Height (shortest first)', desc = 'Height (tallest first)' },
		},

		{
			type         = 'range',
			column       = 'Speed',
			label        = 'Speed',
			unitSuffix   = { metric = 'km/h', imperial = 'mph' },
			metricColumn = 'Speed_Metric',
			stat         = 'default',
			sort         = { asc = 'Speed (slowest first)', desc = 'Speed (fastest first)' },
		},

		{
			type         = 'range',
			column       = 'Track_Length',
			label        = 'Length',
			unitSuffix   = { metric = 'm', imperial = 'ft' },
			metricColumn = 'Track_Length_Metric',
			statLabel    = 'long',
			stat         = 'default',
			-- Half are under 500 m and the longest is 4,300.
			scale        = 'log',
			sort         = { asc = 'Length (shortest first)', desc = 'Length (longest first)' },
		},

		-- Module:Records ranks it, so a country page's "full ranking" link needs
		-- a sort to land on. Not Angle, which is the drop's steepness.
		{
			type         = 'range',
			column       = 'Tallest_Drop',
			label        = 'Drop',
			unitSuffix   = { metric = 'm', imperial = 'ft' },
			metricColumn = 'Tallest_Drop_Metric',
			statLabel    = 'drop',
			stat         = 'contextual',
			sort         = { asc = 'Drop (smallest first)', desc = 'Drop (biggest first)' },
			collapsed    = true,
		},

		{
			type   = 'range',
			column = 'Track_Inversions',
			label  = 'Inversions',
			-- No unitSuffix: raw integer, no unit label
			stat   = 'contextual',
			sort   = { asc = 'Inversions (fewest first)', desc = 'Inversions (most first)' },
		},

		{
			type       = 'range',
			column     = 'Angle',
			label      = 'Steepest Drop',
			-- The results heading; the filter label is too long for a column.
			columnLabel = 'Angle',
			unitSuffix = '\194\176',  -- UTF-8 for °
			stat       = 'contextual',
			sort       = { asc = 'Steepest drop (shallowest first)', desc = 'Steepest drop (steepest first)' },
			collapsed  = true,
		},

		{
			type      = 'range',
			column    = 'Opened',
			label     = 'Opened',
			fieldType = 'date',
			-- No unitSuffix: year displayed as plain number
			-- stat = false: shown in top-right year position, not the stat strip
			stat      = false,
			sort      = { asc = 'Opened (oldest first)', desc = 'Opened (newest first)' },
		},

		-- Opening, for what is announced: an attraction carries Opening or
		-- Opened, never both. The year pages link here for a year to come.
		{
			type      = 'range',
			column    = 'Opening',
			label     = 'Opening',
			fieldType = 'date',
			stat      = false,
			sort      = { asc = 'Opening (soonest first)', desc = 'Opening (latest first)' },
			collapsed = true,
		},

		{
			type      = 'range',
			column    = 'Closed',
			label     = 'Closed',
			fieldType = 'date',
			-- No unitSuffix: year displayed as plain number
			-- stat = false: shown in top-right year position, not the stat strip
			stat      = false,
			sort      = { asc = 'Closed (oldest first)', desc = 'Closed (newest first)' },
			collapsed = true,
		},

	},

	enrichers = {},

}
