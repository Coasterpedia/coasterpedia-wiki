-- Module:AttractionBrowser/WaterSlides
--
-- Config for the roller coasters attraction browser.
-- Loaded automatically by Module:AttractionBrowser when config_name=waterslides
-- is passed to any #invoke call or to the JS gadget via p.getConfig.
--
-- Config reference: see Module:AttractionBrowser for full documentation.

return {

	mainTable     = 'Water_Slides',
	sortKeyField  = 'Name',
	title         = 'Water slides',
	noResultsText = 'No water slides match these filters.',
	pastLocations = true,
	historyTable      = 'History',
	historyByLocation = true,

	image = {
		column   = 'Image',
		fallback = 'File:WikimediaUI-Image-ltr.svg',
	},

	subtitle = {
	    strategy  = 'attraction_location',
	    ownerField = false,
	},

	storedUnit = {
		column        = 'Units',
		imperialValue = 'imperial',
	},

	-- `collapsed = true` starts a group shut on desktop (a phone shuts them all),
	-- unless the URL arrives with it set. For the rarely used ones.
	filters = {
		{
			type = 'search',
			columns = { 'Name', '_pageTitle', 'Park' },
			placeholder = 'Search by name, past name or park\226\128\166', -- UTF-8 for …
			-- Reaches the History rows declared above: found by a name it no
			-- longer carries, at its current park or at a past one.
			historyType = 'name',
		},
	
		{ type = 'status' },

		{ type = 'country' },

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
			listField     = true,
			listDelimiter = '#',
			pill          = true,
			collapsed     = true,
		},
	
		{
			type           = 'product',
			componentTable = 'Water_Slide_Components',
			productTable   = 'Water_Slide_Products',
			variantTable   = 'Water_Slide_Product_Variants',
			manufacturerPill = true,
			collapsed        = true,
		},

		{
			type    = 'list',
			columns = { 'Category1', 'Category2', 'Category3', 'Category4', 'Category5', 'Category6' },
			label   = 'Type',
			pill    = true,
			pillShowNull=false,
			argKey  = 'type',
			nullMeansValue = 'none',
		},
	
	
		{
			type    = 'list',
			columns = { 'Containment' },
			label   = 'Containment',
			searchable = false,
			pill    = false,
			collapsed = true,
		},
	
		{
			type    = 'list',
			columns = { 'Environment' },
			label   = 'Environment',
			searchable = false,
			pill    = false,
			collapsed = true,
		},
	
		{
			type    = 'list',
			columns = { 'Exit_Type' },
			label   = 'Exit',
			searchable = false,
			pill    = false,
			collapsed = true,
		},


		{
			type       = 'range',
			column     = 'Height',
			metricColumn = 'Height_Metric',
			label      = 'Height',
			unitSuffix = { imperial = 'ft', metric = 'm' },
			statLabel    = 'tall',
			stat       = 'default',
			sort       = { asc = 'Height (shortest first)', desc = 'Height (tallest first)' },
		},

		{
			type       = 'range',
			column     = 'Length',
			metricColumn = 'Length_Metric',
			-- 1,007 of 1,083 are under 200 m; the longest is 1,111.
			scale      = 'log',
			label      = 'Length',
			unitSuffix = { imperial = 'ft', metric = 'm' },
			statLabel    = 'long',
			stat       = 'default',
			sort       = { asc = 'Length (shortest first)', desc = 'Length (longest first)' },
		},
		-- Module:Records ranks it, so a country page's "full ranking" link needs
		-- a sort to land on.
		{
			type         = 'range',
			column       = 'Drop_Height',
			metricColumn = 'Drop_Height_Metric',
			label        = 'Drop',
			unitSuffix   = { imperial = 'ft', metric = 'm' },
			statLabel    = 'drop',
			stat         = 'contextual',
			sort         = { asc = 'Drop (smallest first)', desc = 'Drop (biggest first)' },
			collapsed    = true,
		},
		{
			type   = 'range',
			column = 'Number_Of_Slides',
			label  = 'Number Of Slides',
			-- The results heading; the filter label is too long for a column.
			columnLabel = 'Slides',
			-- No unitSuffix: raw integer, no unit label
			statLabel    = 'slides',
			stat   = 'contextual',
			sort   = { asc = 'Number of slides (fewest first)', desc = 'Number of slides (most first)' },
			collapsed = true,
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
