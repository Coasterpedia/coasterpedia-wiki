-- Module:AttractionBrowser/Rides
--
-- Config for the rides attraction browser.
-- Loaded automatically by Module:AttractionBrowser when config_name=rides
-- is passed to any #invoke call or to the JS gadget via p.getConfig.
--
-- Config reference: see Module:AttractionBrowser for full documentation.

return {

	mainTable     = 'Rides',
	sortKeyField  = 'Name',
	title         = 'Rides',
	noResultsText = 'No rides match these filters.',
	pastLocations = true,
	historyTable      = 'History',
	historyByLocation = true,

	image = {
		column   = 'Image',
		fallback = 'File:WikimediaUI-Image-ltr.svg',
	},

	subtitle = {
		strategy      = 'attraction_location',
	},

	storedUnit = {
		column        = 'Units',
		imperialValue = 'imperial',
	},

	-- `collapsed = true` starts a group shut on desktop (a phone shuts them all),
	-- unless the URL arrives with it set. For the rarely used ones.
	filters = {
		{
			-- Name stays first: the gadget keys the filter on columns[1].
			-- _pageTitle catches the disambiguator that tells two same-named rides
			-- apart; Owner makes a travelling ride findable by the showman
			-- running it now, as the past-locations search already does for the
			-- showmen who ran it before.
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

		-- Manufacturer -> Product -> Variant as one control. No componentTable:
		-- Rides.Product is the attraction's own Wikitext string, so the product
		-- match stays approximate and product+variant cannot be paired. See
		-- Module:AttractionBrowser/WaterSlides for the exact, paired version.
		{ type = 'product', productTable = 'Ride_Products',
		  variantTable = 'Ride_Product_Variants', manufacturerPill = true,
		  collapsed = true },

		{
			type    = 'list',
			columns = { 'Category1' },
			label   = 'Type',
			pill    = true,
			pillShowNull=false,
			argKey  = 'type',
			nullMeansValue = 'unspecified',
		},
	
		{
			type    = 'list',
			columns = { 'Indoor' },
			label   = 'Indoor',
			pill    = false,
			searchable = false,
			nullMeansValue = '0',
			boolean = true,
			collapsed = true,
		},
	
		{
			type    = 'list',
			columns = { 'Enclosed_Ride' },
			label   = 'Enclosed',
			pill    = false,
			searchable = false,
			nullMeansValue = '0',
			boolean = true,
			collapsed = true,
		},
	
		{
			type    = 'list',
			columns = { 'Dark_Ride' },
			label   = 'Dark Ride',
			pill    = false,
			searchable = false,
			nullMeansValue = '0',
			boolean = true,
			collapsed = true,
		},
	
		{
			type    = 'list',
			columns = { 'Water' },
			label   = 'Water',
			pill    = false,
			searchable = false,
			nullMeansValue = '0',
			boolean = true,
			collapsed = true,
		},
		{
			type         = 'range',
			column       = 'Height',
			label        = 'Height',
			unitSuffix   = { metric = 'm', imperial = 'ft' },
			metricColumn = 'Height_Metric',
			statLabel    = 'tall',
			stat         = 'contextual',
			sort         = { asc = 'Height (shortest first)', desc = 'Height (tallest first)' },
		},

		{
			type         = 'range',
			column       = 'Speed',
			label        = 'Speed',
			unitSuffix   = { metric = 'km/h', imperial = 'mph' },
			metricColumn = 'Speed_Metric',
			stat         = 'contextual',
			sort         = { asc = 'Speed (slowest first)', desc = 'Speed (fastest first)' },
		},

		{
			type         = 'range',
			column       = 'Track_Length',
			label        = 'Length',
			unitSuffix   = { metric = 'm', imperial = 'ft' },
			metricColumn = 'Track_Length_Metric',
			statLabel    = 'long',
			stat         = 'contextual',
			scale        = 'log',
			sort         = { asc = 'Length (shortest first)', desc = 'Length (longest first)' },
		},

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
