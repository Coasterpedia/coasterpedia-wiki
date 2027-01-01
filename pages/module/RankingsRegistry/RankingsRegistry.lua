--[[
	Module:RankingsRegistry

	Which records Coasterpedia publishes, what each is called, where its page
	is, and how its value is arrived at. Data only -- no queries, no rendering.

	This exists because the same list is needed in four places that currently
	each keep their own copy:

	  * the rankings portal, one card per record;
	  * a ranking page, for its qualifier bar and its region switcher;
	  * Template:Rankings, the navbox at the foot of every ranking page;
	  * Record_Holders, whose Record column is a vocabulary nobody has written
	    down (it currently holds 'Height', 'tallest-loop', 'highest-inverstion'
	    and 111 rows with no value at all).

	Add a record here and every one of those gains it. The failure this
	prevents is the present one: the navbox promises eleven regional pages that
	do not exist, because nothing relates the promise to the page.

	HOW A RECORD GETS ITS NUMBER is `source`:

	  * 'measure'  -- Module:Records computes it from a column. `measure` names
	                  the MEASURES key and `table` the Cargo table.
	  * 'preset'   -- the same as another record with a qualifier fixed.
	                  `of` names it, `qualify` is what to fix. No new query
	                  path, no new page to maintain: one line of wikitext.
	  * 'tally'    -- an aggregate over a group rather than a max of a column
	                  ("most roller coasters in one park"). Module:Counts
	                  territory, not Records'.
	  * 'declared' -- the ranking page states its own holder, because no column
	                  can produce it. See Record_Holders and the 'declared'
	                  section below.

	A record is exactly one of these. A record that is both computed and
	declared has two answers and no way to tell which is right.

	See design-system/DR-004-scoped-aggregates.md and the rankings canvas.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local Continents = require('Module:Continents')

local Registry = {}

--------------------------------------------------------------------------------
-- Regions
--------------------------------------------------------------------------------

--- Which continents a record may be split by: all of them, from
--- Module:Continents, which is the wiki's single answer to what is in Europe.
--- The lists are not repeated here -- they were duplicated once already, in
--- Module:RecordsTable's if/elseif chain, and that is how seven countries came
--- to sit in both Europe and Asia without anyone noticing.
---
--- Every regional surface takes `primaryOnly`: a country is on one
--- continent's page, its primary. Rankings kept the overlap until 2026-10-05,
--- which put St Petersburg's Zaturn on the Asia page.
local REGIONS = Continents.all()

--------------------------------------------------------------------------------
-- Countries
--------------------------------------------------------------------------------

--- The countries with ranking pages of their own, in the order a switcher
--- offers them. A tier below the continents rather than a seventh region: a
--- country page is a cut of its continent's list, and the continent's page
--- stays.
---
--- `key`	 the argument a page takes: |country=united-states.
--- `label`	 the switcher's word for it.
--- `name`	 how it reads after "in", the article included: the title is
---			 "Tallest roller coasters in the United States" and so is the lede.
--- `value`	 the Country string the infoboxes enter (Module:Infobox/values).
---
--- Chosen by demand, not by size: the United States and the United Kingdom
--- are the two biggest search audiences, and US-intent queries outnumber
--- "north america" 11.7 to 1 (Search Console, Sept 2026). Germany has the
--- data for a third (151 operating coasters with a height, 20 Nov 2026).
---
--- A record lists the countries it has pages in, as `countries`. Measured 20
--- Nov 2026 against operating roller coasters: height, speed, length,
--- inversions and opening year hold a top ten in both; drop and angle only in
--- the United States (the UK records 10 drops and 12 angles).
local COUNTRIES = {
	{ key = 'united-states', label = 'United States', name = 'the United States', value = 'USA' },
	{ key = 'united-kingdom', label = 'United Kingdom', name = 'the United Kingdom', value = 'UK' },
}
local BOTH = { 'united-states', 'united-kingdom' }
local US_ONLY = { 'united-states' }

--------------------------------------------------------------------------------
-- Qualifiers
--------------------------------------------------------------------------------

--- The switches a ranking page may offer above its table.
---
--- A qualifier earns its place on a page only if changing it changes that
--- page's top ten -- which is measurable, so it is not a matter of taste. The
--- per-record `qualifiers` lists are held to that.
---
--- `target` says which layer takes the choice and `dimension` under what name:
---
---   * 'scope'   -- a Module:Scope dimension, so it becomes part of the WHERE.
---   * 'records' -- an option on Records.forScope: lifecycle, or whether to
---                  keep the measure's own standing exclusion.
---   * 'measure' -- it changes which MEASURES key is ranked. Only
---                  inversionsCounted does this, because rider-counted
---                  inversions order on an expression rather than a column.
---
--- Registry.applyQualifier() is what reads them; nothing outside this file
--- should know which column material lives in or that 'wooden' is stored
--- capitalised.
---
--- `propulsion` reads Roller_Coasters.Class (roller / powered / alpine) and is
--- what separates the Longest list, where six of the naive top ten are alpine
--- coasters and Rodelbahnen. It is deliberately NOT called `class`: Water_Slides
--- also has a Class column, holding Body / Mat / Multi / Sled / Tube, and a
--- shared dimension name over two unrelated vocabularies would match nothing
--- and say nothing about why.
local QUALIFIERS = {
	propulsion = {
		label = 'Track',
		target = 'scope',
		dimension = 'propulsion',	-- Scope: Roller_Coasters only, column Class
		options = {
			{ key = 'any',	   label = 'Any',	  value = nil },
			{ key = 'roller',  label = 'Roller',  value = 'roller' },
			{ key = 'powered', label = 'Powered', value = 'powered',
			  noun = { one = 'powered coaster', many = 'powered coasters' } },
			{ key = 'alpine',  label = 'Alpine',  value = 'alpine',
			  noun = { one = 'alpine coaster', many = 'alpine coasters' } },
		},
		default = 'roller',
	},
	material = {
		label = 'Material',
		target = 'scope',
		dimension = 'material',		-- Track_Material: Steel / Wooden / Mixed / Other
		options = {
			{ key = 'any',	  label = 'Any',	value = nil },
			{ key = 'steel',  label = 'Steel',	value = 'Steel', adjective = 'steel' },
			{ key = 'wooden', label = 'Wooden', value = 'Wooden', adjective = 'wooden' },
		},
		default = 'any',
	},
	lifecycle = {
		label = 'Showing',
		target = 'records',
		dimension = 'lifecycle',
		options = {
			{ key = 'live', label = 'Standing',   value = 'live' },
			--- Operating, plus everything still there but not running: standing
			--- but not operating, under refurbishment, in storage. Ranking
			--- still takes only what operates; the rest show unranked, their
			--- status in words.
			{ key = 'standing', label = 'Still there', value = { 'live', 'transit' } },
			{ key = 'any',  label = 'Ever built', value = 'any' },
		},
		default = 'any',
	},

	--- Lifts the measure's own exclusion, and it is the ONE qualifier that is
	--- a control on the page rather than a link to another one.
	---
	--- Everything else here names a SET you can point at -- wooden coasters,
	--- duelling coasters -- and a set is worth its own article. "With shuttles
	--- put back" names no set: it is the same ranking under a different
	--- definition of *tallest*, an argument about the measure. Neither answer
	--- is a different page, and neither is worth one.
	---
	--- So it is a toggle, in place, and therefore a segmented control -- which
	--- is the distinction the rest of this bar draws by NOT being one.
	--- Module:RankingsTable renders both answers and lets the reader switch
	--- between them without going back to the database.
	shuttles = {
		label = 'Shuttle coasters',
		target = 'records',
		dimension = 'includeExcluded',
		inPlace = true,
		options = {
			{ key = 'excluded', label = 'Exclude', value = false },
			{ key = 'included', label = 'Include', value = true },
		},
		default = 'excluded',
	},

	--- Track_Inversions > 0. A comparison rather than a value, which is the
	--- match kind Module:Scope gained for these two.
	inversions = {
		label = 'Inversions',
		target = 'scope',
		dimension = 'inversions',
		options = {
			{ key = 'any',  label = 'Any',        value = nil },
			{ key = 'some', label = 'Inverting', value = { op = '>', value = 0 },
			  suffix = 'with inversions' },
			{ key = 'none', label = 'Non-inverting', value = { op = '=', value = 0 },
			  suffix = 'without inversions' },
		},
		default = 'any',
	},

	--- (verify) Tracks > 1 is multi-track, which is duelling, racing and
	--- Moebius together. Whether the 'duelling' record means two tracks or
	--- specifically duelling is a content decision, not this one.
	tracks = {
		label = 'Tracks',
		target = 'scope',
		dimension = 'tracks',
		options = {
			{ key = 'any',   label = 'Any',   value = nil },
			{ key = 'multi', label = 'Multi-track', value = { op = '>', value = 1 },
			  adjective = 'multi-track' },
		},
		default = 'any',
	},
	--- Track or rider. Rider assumes track unless the article overrides it, so
	--- the ordering value is an expression rather than a column -- which is why
	--- this qualifier belongs to the measure rather than to Scope. Eejanaika is
	--- the famous case (3 track, 14 rider) but 91 articles differ, almost all
	--- Boomerangs at 3 and 6.
	---
	--- In place, like shuttles: how an inversion is counted is an argument
	--- about the measure, not a set of rides. Track first, because it is the
	--- record's own measure and so the page's default panel.
	inversionsCounted = {
		label = 'Counted by',
		target = 'measure',
		dimension = 'measure',
		inPlace = true,
		options = {
			{ key = 'track', label = 'Track', value = 'inversions' },
			{ key = 'rider', label = 'Rider', value = 'inversionsRider' },
		},
		default = 'track',
	},
}

--- What a table's plain noun means, applied to every record on it before a
--- preset's own `qualify`.
---
--- "Roller coasters" is Class = roller. Without this the Longest list was six
--- alpine coasters and Rodelbahnen in its top ten: a different kind of ride,
--- ranked as if it were the same one. Alpine and powered coasters are ranked
--- on pages of their own -- presets that set `propulsion` over this.
local BASELINE = {
	Roller_Coasters = { propulsion = 'roller' },
}

--------------------------------------------------------------------------------
-- Records
--------------------------------------------------------------------------------

--- Every record the wiki publishes, in the order the portal shows them.
---
--- `key`		 the vocabulary. Record_Holders.Record should hold these and
---				 nothing else.
--- `group`		 'coaster' | 'slide' | 'ride' | 'park'. The portal's sections,
---				 and the type fill each section's mark carries.
--- `label`		 the card heading and the switcher's word for it. Sentence case.
--- `short`		 the switcher's word when `label` repeats its row: "Oldest" in
---				 the Ranking bar, "Wooden" under Showing. Defaults to `label`.
--- `page`		 the worldwide article. A regional article is this plus
---				 ' (<region label>)', which holds for all twenty that exist.
---				 Where that pattern ever breaks, add a `pageFor` function.
--- `regional`	 true when the record is split by continent. It does NOT mean
---				 the pages exist -- the renderer tests that and offers to
---				 create the ones that do not, which is how the navbox's eleven
---				 silent red links become visible.
--- `countries` COUNTRIES keys the record has pages in, titled "<page> in
---				 <name>". A preset takes its parent's.
--- `qualifiers` keys into QUALIFIERS, in bar order.
--- `noun`		 on a preset whose set is not "<table noun>": `{ one, many }`, what
---				 the page's sentence calls the thing ranked. "The longest roller
---				 coaster in the world is" over an alpine coaster is false.
--- `qualify`	 qualifier choices fixed on this record, over its table's BASELINE.
---				 A preset's defining cut; on a plain record, a choice the page
---				 never offers (Oldest in operation is `lifecycle = 'live'`).
--- `limit`		 rows the ranking page shows, where the default is too many for
---				 the data behind it.
--- `absent`	 region -> reason, for a continent where the set itself is empty:
---				 no wooden roller coasters stand in Africa. The region bar stops
---				 offering it and a regional portal leaves the record out, instead
---				 of a red link to a page that should never exist. The reason is
---				 required and dated, so a later editor can see it was checked.
---				 A set that exists but lacks figures is NOT absent: its page
---				 gets made, and lists what needs a figure.
--- `incomplete` scope -> reason, where coverage is known to be short at the top
---				 of the list, not only in its tail: a reader from a search should
---				 not take the order as settled. A region key, or '*' for every
---				 scope worldwide included. Dated like `absent`. A table-wide gap
---				 for one continent is TABLE_INCOMPLETE's, below; `false` for a
---				 region opts this record out of it once its top has been checked.
--- `handWritten` true while the record's pages are still written by hand. The
---				 portal then links the page and states no holder, so it cannot
---				 contradict a page that says something else. Delete the line
---				 when the family goes live as generated pages.
--- Water slides show ten. Two in three slides record no height at all, so
--- rows past ten are less a ranking than a list of whoever filled the field in.
local SLIDE_LIMIT = 10

local RECORDS = {
	--------------------------------------------------------------------- coasters
	{
		key = 'coaster-height', group = 'coaster', label = 'Tallest',
		source = 'measure', table = 'Roller_Coasters', measure = 'height',
		page = 'Tallest roller coasters',
		regional = true, countries = BOTH,
		qualifiers = { 'propulsion', 'material', 'lifecycle' },
		-- Top of the Africa list checked complete, 6 Oct 2026.
		incomplete = { africa = false },
	},
	{
		key = 'coaster-speed', group = 'coaster', label = 'Fastest',
		source = 'measure', table = 'Roller_Coasters', measure = 'speed',
		page = 'Fastest roller coasters',
		regional = true, countries = BOTH,
		qualifiers = { 'propulsion', 'material', 'lifecycle' },
	},
	{
		key = 'coaster-length', group = 'coaster', label = 'Longest',
		source = 'measure', table = 'Roller_Coasters', measure = 'length',
		page = 'Longest roller coasters',
		regional = true, countries = BOTH,
		qualifiers = { 'propulsion', 'material', 'lifecycle' },
	},
	{
		key = 'coaster-drop', group = 'coaster', label = 'Biggest drop',
		source = 'measure', table = 'Roller_Coasters', measure = 'drop',
		page = 'Tallest roller coaster drops',
		regional = true, countries = US_ONLY,
		qualifiers = { 'propulsion', 'material', 'lifecycle' },
	},
	{
		key = 'coaster-inversions', group = 'coaster', label = 'Most inversions',
		source = 'measure', table = 'Roller_Coasters', measure = 'inversions',
		page = 'Most inversions on a roller coaster',
		regional = true, countries = BOTH,
		qualifiers = { 'inversionsCounted', 'material', 'lifecycle' },
	},
	{
		--- Angle carries no unit, so column and metric are the same field.
		--- Checked live 2026-09-22: it tops out at 121.5 and holds no junk, so
		--- it needs no guard.
		key = 'coaster-angle', group = 'coaster', label = 'Steepest drop',
		source = 'measure', table = 'Roller_Coasters', measure = 'angle',
		page = 'Steepest roller coaster drops',
		regional = true, countries = US_ONLY,
		qualifiers = { 'propulsion', 'material', 'lifecycle' },
	},
	{
		--- Same shape as angle. Highest ever is Flip Flap Railway at 12 g,
		--- which is genuine rather than a typo, and only reachable at the
		--- 'Ever built' lifecycle.
		key = 'coaster-gforce', group = 'coaster', label = 'Highest g-force',
		source = 'measure', table = 'Roller_Coasters', measure = 'gforce',
		page = 'Highest g-force on a roller coaster',
		regional = false,	-- an absolute-answer record; see the regions board
		qualifiers = { 'lifecycle' },
	},
	{
		--- Orders ascending and its value is a year rather than a measurement,
		--- so Records carries a `direction` for it and returns the entered date
		--- as rawText beside the year that did the ordering.
		key = 'coaster-oldest', group = 'coaster', label = 'Oldest in operation',
		short = 'Oldest',
		source = 'measure', table = 'Roller_Coasters', measure = 'opened',
		page = 'Oldest roller coasters in operation',
		regional = true, countries = BOTH,	-- split by continent since 6 Oct 2026; every continent holds 16+ dated
		qualifiers = { 'propulsion', 'material' },
		--- "In operation" is the title's own promise. At every lifecycle the
		--- oldest fifty coasters ever built are all defunct, so the page ranked
		--- nothing and led with an 1842 railway closed for a century and a half.
		--- Standing but not operating ones are shown, unranked: Leap-the-Dips
		--- (1902) belongs on this page, just not in first place.
		qualify = { lifecycle = 'standing' },
	},

	------------------------------------------------------------------- presets
	{
		key = 'coaster-height-inverting', group = 'coaster',
		label = 'Tallest with inversions',
		short = 'With inversions',
		source = 'preset', of = 'coaster-height',
		qualify = { inversions = 'some' },
		page = 'Tallest roller coasters with inversions',
		noun = { one = 'roller coaster with inversions', many = 'roller coasters with inversions' },
	},
	{
		--- The hand-written page's "Wood" section. A section is invisible to a
		--- reader who arrives at the steel table from a search result, and
		--- invisible to search itself; a page of its own is the thing the
		--- switcher can point at.
		key = 'coaster-height-wooden', group = 'coaster', label = 'Tallest wooden',
		short = 'Wooden',
		source = 'preset', of = 'coaster-height',
		qualify = { material = 'wooden' },
		page = 'Tallest wooden roller coasters',
		noun = { one = 'wooden roller coaster', many = 'wooden roller coasters' },
		absent = { africa = 'No wooden roller coasters standing in Africa as of 6 Oct 2026' },
	},
	{
		key = 'coaster-length-wooden', group = 'coaster', label = 'Longest wooden',
		short = 'Wooden',
		source = 'preset', of = 'coaster-length',
		qualify = { material = 'wooden' },
		page = 'Longest wooden roller coasters',
		noun = { one = 'wooden roller coaster', many = 'wooden roller coasters' },
		absent = { africa = 'No wooden roller coasters standing in Africa as of 6 Oct 2026' },
	},
	{
		--- The hand-written Fastest, drops, steepest and inversions pages each
		--- carry a Wood section too. Titles follow the parent's (verify).
		key = 'coaster-speed-wooden', group = 'coaster', label = 'Fastest wooden',
		short = 'Wooden',
		source = 'preset', of = 'coaster-speed',
		qualify = { material = 'wooden' },
		page = 'Fastest wooden roller coasters',
		noun = { one = 'wooden roller coaster', many = 'wooden roller coasters' },
		absent = { africa = 'No wooden roller coasters standing in Africa as of 6 Oct 2026' },
	},
	{
		key = 'coaster-drop-wooden', group = 'coaster', label = 'Biggest wooden drop',
		short = 'Wooden',
		source = 'preset', of = 'coaster-drop',
		qualify = { material = 'wooden' },
		page = 'Tallest wooden roller coaster drops',
		noun = { one = 'wooden roller coaster', many = 'wooden roller coasters' },
		absent = { africa = 'No wooden roller coasters standing in Africa as of 6 Oct 2026' },
	},
	{
		key = 'coaster-inversions-wooden', group = 'coaster', label = 'Most inversions, wooden',
		short = 'Wooden',
		source = 'preset', of = 'coaster-inversions',
		qualify = { material = 'wooden' },
		page = 'Most inversions on a wooden roller coaster',
		noun = { one = 'wooden roller coaster', many = 'wooden roller coasters' },
		absent = {
			africa = 'No wooden roller coasters standing in Africa as of 6 Oct 2026',
			oceania = 'No wooden roller coasters with inversions known in Oceania as of 6 Oct 2026',
			['south-america'] = 'No wooden roller coasters with inversions known in South America as of 6 Oct 2026',
			['united-kingdom'] = 'No wooden roller coasters with inversions standing in the United Kingdom as of 20 Nov 2026',
		},
	},
	{
		key = 'coaster-angle-wooden', group = 'coaster', label = 'Steepest wooden drop',
		short = 'Wooden',
		source = 'preset', of = 'coaster-angle',
		qualify = { material = 'wooden' },
		page = 'Steepest wooden roller coaster drops',
		noun = { one = 'wooden roller coaster', many = 'wooden roller coasters' },
		absent = { africa = 'No wooden roller coasters standing in Africa as of 6 Oct 2026' },
	},
	{
		--- A sibling of roller coasters rather than a cut of them: BASELINE
		--- keeps both of these off the plain Longest list.
		key = 'coaster-length-alpine', group = 'coaster', label = 'Longest alpine',
		short = 'Alpine',
		source = 'preset', of = 'coaster-length',
		qualify = { propulsion = 'alpine' },
		page = 'Longest alpine coasters',
		noun = { one = 'alpine coaster', many = 'alpine coasters' },
		incomplete = { ['*'] = 'Most alpine coasters have no article here yet, as of 6 Oct 2026' },
	},
	{
		key = 'coaster-length-powered', group = 'coaster', label = 'Longest powered',
		short = 'Powered',
		source = 'preset', of = 'coaster-length',
		qualify = { propulsion = 'powered' },
		page = 'Longest powered coasters',
		noun = { one = 'powered coaster', many = 'powered coasters' },
		incomplete = { ['*'] = 'Most powered coasters have no article or no recorded length here yet, as of 6 Oct 2026' },
	},
	{
		--- (verify) Tracks > 1 is multi-track, which is duelling, racing and
		--- Moebius together. Whether the record means "two tracks" or
		--- specifically "duelling" is a content decision.
		key = 'coaster-height-duelling', group = 'coaster', label = 'Tallest duelling',
		short = 'Duelling',
		source = 'preset', of = 'coaster-height',
		qualify = { tracks = 'multi' },
		page = 'Tallest duelling roller coasters',
		noun = { one = 'duelling roller coaster', many = 'duelling roller coasters' },
		--- The UK's two standing multi-track coasters (Steeplechase, Minifigure
		--- Speedway) record no height, so the page would have no rows.
		absent = {
			africa = 'No duelling roller coasters known in Africa as of 6 Oct 2026',
			['united-kingdom'] = 'No duelling roller coaster in the United Kingdom has a recorded height, as of 20 Nov 2026',
		},
		incomplete = { ['*'] = 'Many duelling roller coasters have no article or no recorded height here yet, as of 6 Oct 2026' },
	},

	------------------------------------------------------------------ declared
	{
		--- Measures one element, not the ride, and the record has no agreed
		--- definition: the page ranks by apex above ground while being titled
		--- by element height, and says so in its own Notes -- Viper is 144 ft
		--- above ground and about 70 ft as an element. Settle the definition
		--- before any column, or a column freezes the ambiguity.
		key = 'coaster-loop-height', group = 'coaster', label = 'Tallest vertical loop',
		source = 'declared',
		page = 'Tallest roller coaster vertical loops',
		regional = false, qualifiers = {},
	},
	{
		key = 'coaster-inversion-height', group = 'coaster', label = 'Highest inversion',
		source = 'declared',
		page = 'Highest roller coaster inversions',
		regional = false, qualifiers = {},
	},
	{
		--- Derived rather than recorded: the page states its own formula and
		--- carries launch speed and time per row, but neither is a column.
		--- Speed will not stand in -- that is top speed, which an LSM launch
		--- often does not reach at the launch. Add Launch_Speed and
		--- Launch_Time and this becomes a measure whose value is an
		--- expression; never store the acceleration itself.
		key = 'coaster-acceleration', group = 'coaster', label = 'Fastest acceleration',
		source = 'declared',
		page = 'Fastest launch accelerations',
		regional = false, qualifiers = {},
	},

	----------------------------------------------------------------- water slides
	{
		key = 'slide-height', group = 'slide', label = 'Tallest',
		source = 'measure', table = 'Water_Slides', measure = 'height',
		page = 'Tallest water slides',
		regional = true,
		qualifiers = { 'lifecycle' },
		limit = SLIDE_LIMIT,
		handWritten = true,
	},
	{
		--- Stays hand-written until Drop_Height is backfilled: 21 slides record
		--- one, and none of the live page's holders does (checked 2026-10-06).
		key = 'slide-drop', group = 'slide', label = 'Biggest drop',
		source = 'measure', table = 'Water_Slides', measure = 'drop',
		page = 'Tallest water slide drops',
		regional = true,
		qualifiers = { 'lifecycle' },
		limit = SLIDE_LIMIT,
		handWritten = true,
	},
	{
		--- Records computes this already; there is no article yet.
		key = 'slide-length', group = 'slide', label = 'Longest',
		source = 'measure', table = 'Water_Slides', measure = 'length',
		page = 'Longest water slides',
		regional = true,
		qualifiers = { 'lifecycle' },
		limit = SLIDE_LIMIT,
		handWritten = true,
	},

	------------------------------------------------------------------------ rides
	{
		--- By the carousel's own diameter. Declared rather than a measure: no
		--- Rides column holds it, and the page ranks manufacturers' standard
		--- models beside built carousels, which no attraction query returns.
		key = 'ride-carousel-diameter', group = 'ride', label = 'Largest carousels',
		source = 'declared',
		page = 'Largest carousels',
		regional = false, qualifiers = {},
	},

	------------------------------------------------------------------------ parks
	{
		--- An aggregate over a group, not a maximum of a column, so Records
		--- cannot answer it and Counts must.
		key = 'park-coaster-count', group = 'park', label = 'Most roller coasters',
		source = 'tally', table = 'Roller_Coasters', tallyBy = 'park',
		page = 'Most roller coasters in one park',
		regional = false, qualifiers = {},
	},
	{
		key = 'park-inversion-count', group = 'park', label = 'Most inversions',
		source = 'tally', table = 'Roller_Coasters', tallyBy = 'park', tallySum = 'Track_Inversions',
		page = 'Most inversions in one park',
		regional = false, qualifiers = {},
	},
}

--------------------------------------------------------------------------------
-- Lookups
--------------------------------------------------------------------------------

local BY_KEY, BY_GROUP = {}, {}
for _, record in ipairs(RECORDS) do
	BY_KEY[record.key] = record
	BY_GROUP[record.group] = BY_GROUP[record.group] or {}
	table.insert(BY_GROUP[record.group], record)
end

local REGION_BY_KEY = {}
for _, region in ipairs(REGIONS) do REGION_BY_KEY[region.key] = region end

--- One record, or nil.
--- @param key string
--- @return table|nil
function Registry.record(key)
	checkType('Module:RankingsRegistry.record', 1, key, 'string')
	return BY_KEY[key]
end

--- Every record in a group, in portal order.
--- @param group string  'coaster', 'slide', 'ride' or 'park'
--- @return table[]
function Registry.group(group)
	checkType('Module:RankingsRegistry.group', 1, group, 'string')
	return BY_GROUP[group] or {}
end

--- One region, or nil.
--- @param key string
--- @return table|nil
function Registry.region(key)
	checkType('Module:RankingsRegistry.region', 1, key, 'string')
	return REGION_BY_KEY[key]
end

--- A ranking title as this page should link it. On a Draft: page, the Draft:
--- sibling, so the drafts link to each other until they move to main.
--- @param page string|nil
--- @return string|nil
function Registry.titleFor(page)
	if not page then return nil end
	local current = mw.title.getCurrentTitle()
	if current and current.nsText == 'Draft' then return 'Draft:' .. page end
	return page
end

--- The article title for a record, worldwide or in one region.
---
--- Returns nil for a record with no page of its own -- a preset that has not
--- been given one is still a valid record, reachable as a qualifier on its
--- parent. The caller decides whether that is a link or a control.
---
--- @param key string
--- @param regionKey string|nil
--- @return string|nil
function Registry.pageFor(key, regionKey)
	checkType('Module:RankingsRegistry.pageFor', 1, key, 'string')
	checkType('Module:RankingsRegistry.pageFor', 2, regionKey, 'string', true)

	local record = BY_KEY[key]
	if not record or not record.page then return nil end
	if not regionKey then return Registry.titleFor(record.page) end
	-- A preset is split by region exactly when the record it cuts is.
	local regional = record.regional
	if regional == nil and record.source == 'preset' then
		regional = (BY_KEY[record.of] or {}).regional
	end
	if not regional then return nil end

	local region = REGION_BY_KEY[regionKey]
	if not region then return nil end
	return Registry.titleFor(record.page .. ' (' .. region.label .. ')')
end

local COUNTRY_BY_KEY, COUNTRY_BY_VALUE = {}, {}
for _, country in ipairs(COUNTRIES) do
	COUNTRY_BY_KEY[country.key] = country
	COUNTRY_BY_VALUE[country.value] = country
end

--- One country, by its key or by the Country value the infoboxes enter, or
--- nil for a country with no ranking pages.
--- @param keyOrValue string
--- @return table|nil
function Registry.country(keyOrValue)
	checkType('Module:RankingsRegistry.country', 1, keyOrValue, 'string')
	return COUNTRY_BY_KEY[keyOrValue] or COUNTRY_BY_VALUE[keyOrValue]
end

--- The countries a record has pages in, in COUNTRIES order. A preset is split
--- by country exactly when the record it cuts is.
--- @param key string
--- @return table[]
function Registry.countriesFor(key)
	checkType('Module:RankingsRegistry.countriesFor', 1, key, 'string')
	local record = BY_KEY[key]
	if record and not record.countries and record.source == 'preset' then
		record = BY_KEY[record.of]
	end
	local listed = {}
	for _, countryKey in ipairs(record and record.countries or {}) do
		listed[countryKey] = true
	end
	local out = {}
	for _, country in ipairs(COUNTRIES) do
		if listed[country.key] then table.insert(out, country) end
	end
	return out
end

--- The article title for a record in one country: "Tallest roller coasters in
--- the United States". Nil when the record has no page there.
--- @param key string
--- @param countryKey string
--- @return string|nil
function Registry.countryPageFor(key, countryKey)
	checkType('Module:RankingsRegistry.countryPageFor', 1, key, 'string')
	checkType('Module:RankingsRegistry.countryPageFor', 2, countryKey, 'string')
	local record = BY_KEY[key]
	if not record or not record.page then return nil end
	for _, country in ipairs(Registry.countriesFor(key)) do
		if country.key == countryKey then
			return Registry.titleFor(record.page .. ' in ' .. country.name)
		end
	end
	return nil
end

--- Why a record has no page in a region or a country, or nil when it should
--- have one. `absent` takes country keys beside region keys. A preset with no
--- `absent` of its own takes its parent's.
--- @param key string
--- @param regionKey string|nil  a region or a country key
--- @return string|nil
function Registry.absentIn(key, regionKey)
	checkType('Module:RankingsRegistry.absentIn', 1, key, 'string')
	if not regionKey then return nil end
	local record = BY_KEY[key]
	local reason = record and record.absent and record.absent[regionKey]
	if (not reason or reason == '') and record and record.source == 'preset' then
		local parent = BY_KEY[record.of]
		reason = parent and parent.absent and parent.absent[regionKey]
	end
	return reason ~= '' and reason or nil
end

--- Coverage known to be short for a whole table in one continent: every
--- roller coaster ranking there, not one record.
local TABLE_INCOMPLETE = {
	Roller_Coasters = {
		africa = 'Most roller coasters in Africa have no article here yet, as of 6 Oct 2026',
	},
}

--- Why a ranking is known to be incomplete in a scope, or nil. The record's
--- own declaration first (its region, then '*'), then its parent's if it is a
--- preset, then the table's for that continent.
--- @param key string
--- @param regionKey string|nil  nil for the worldwide page
--- @return string|nil
function Registry.incompleteIn(key, regionKey)
	checkType('Module:RankingsRegistry.incompleteIn', 1, key, 'string')
	local record = BY_KEY[key]
	if not record then return nil end
	-- A reason, false for "checked: not incomplete here", or nil for silent.
	local function own(r)
		local declared = r and r.incomplete
		if not declared then return nil end
		local here = regionKey and declared[regionKey]
		if here ~= nil then return here end
		return declared['*']
	end
	local parent = record.source == 'preset' and BY_KEY[record.of] or nil
	local reason = own(record)
	if reason == false then return nil end
	-- A parent's opt-out is not inherited: a preset's top ten can reach coasters
	-- further down the parent's list than anyone checked.
	if reason == nil then
		local inherited = own(parent)
		if inherited then reason = inherited end
	end
	if reason == nil and regionKey then
		reason = (TABLE_INCOMPLETE[(parent or record).table] or {})[regionKey]
	end
	return reason ~= '' and reason or nil
end

--- Where a reader creates an article for what a ranking ranks: the Article
--- Creator page for that kind. Alpine and powered coasters have their own.
local CREATE_PAGE = {
	Roller_Coasters = 'Coasterpedia:CreateArticleRollerCoaster',
	Water_Slides = 'Coasterpedia:CreateArticleWaterSlide',
}
local CREATE_BY_PROPULSION = {
	alpine = 'Coasterpedia:CreateArticleAlpineCoaster',
	powered = 'Coasterpedia:CreateArticlePoweredCoaster',
}
Registry.CREATE_ANY = 'Coasterpedia:Article Creator'

--- @param tableName string|nil
--- @param qualification table|nil  as resolve() returns it
--- @return string
function Registry.createPageFor(tableName, qualification)
	local propulsion = qualification and qualification.propulsion
	return CREATE_BY_PROPULSION[propulsion] or CREATE_PAGE[tableName] or Registry.CREATE_ANY
end

--- The Country values a region covers, for Scope.new{ country = ... }.
---
--- A continent is not a column on any attraction table, so this is how one is
--- asked for. Scope ORs a list on a value-matched dimension, which `country`
--- is -- once `country` is in its LIST_VALUED set.
---
--- @param regionKey string
--- @return table[]|nil
function Registry.countriesIn(regionKey)
	checkType('Module:RankingsRegistry.countriesIn', 1, regionKey, 'string')
	return Continents.countriesIn(regionKey, { primaryOnly = true })
end

--- The qualifier definitions a record offers, in bar order. Unknown keys are
--- dropped rather than raised: a record naming a qualifier that has been
--- retired should lose the control, not the page.
--- @param key string
--- @return table[]  each `{ key, label, dimension, options, default }`
function Registry.qualifiersFor(key)
	checkType('Module:RankingsRegistry.qualifiersFor', 1, key, 'string')
	local record = BY_KEY[key]
	if not record or not record.qualifiers then return {} end

	local out = {}
	for _, name in ipairs(record.qualifiers) do
		local definition = QUALIFIERS[name]
		if definition then
			local entry = { key = name }
			for field, value in pairs(definition) do entry[field] = value end
			table.insert(out, entry)
		end
	end
	return out
end

--- A table's BASELINE, as a qualification a caller applies with
--- applyQualifier(). A copy: callers add to it.
--- @param tableName string|nil
--- @return table
function Registry.baselineFor(tableName)
	local out = {}
	for name, choice in pairs(BASELINE[tableName] or {}) do out[name] = choice end
	return out
end

--- Follow a preset to the record it qualifies, so a caller never has to know
--- whether it was handed a record or a preset of one.
---
--- The qualification is the table's BASELINE with the preset's own `qualify`
--- over it, so a plain record comes back qualified too: Longest roller
--- coasters is roller coasters, and Longest alpine coasters overrides that.
--- @param key string
--- @return table|nil record, table qualification
function Registry.resolve(key)
	checkType('Module:RankingsRegistry.resolve', 1, key, 'string')
	local record = BY_KEY[key]
	if not record then return nil, {} end
	local parent = record
	if record.source == 'preset' then parent = BY_KEY[record.of] end
	if not parent then return nil, {} end

	local qualification = Registry.baselineFor(parent.table)
	for name, choice in pairs(record.qualify or {}) do qualification[name] = choice end
	return parent, qualification
end

--- Two qualifications are the same cut when every qualifier either names
--- settles on the same option, an unnamed one standing at its default.
local function sameCut(a, b)
	local names = {}
	for name in pairs(a) do names[name] = true end
	for name in pairs(b) do names[name] = true end
	for name in pairs(names) do
		local default = QUALIFIERS[name] and QUALIFIERS[name].default
		if (a[name] or default) ~= (b[name] or default) then return false end
	end
	return true
end

--- resolve(), with a page's own qualifier arguments laid over it:
--- `{{#invoke:RankingsTable|ranking|record=coaster-speed|material=wooden}}`.
---
--- Only the qualifiers the record lists are taken, and only as option keys, so
--- a stray argument cannot reach a WHERE clause. When the result is a preset's
--- cut, that preset's key comes back too: the page IS that preset, and its
--- switchers and sentence should say so.
---
--- @param key string
--- @param choices table  qualifier name -> option key, e.g. a frame's args
--- @return table|nil record, table qualification, string|nil key  the record
---			this page is: `key` when no argument changed anything, the matching
---			preset (or the parent), and nil for a cut nothing names -- which has
---			no pages, so a switcher has nothing to link
function Registry.resolveWith(key, choices)
	checkType('Module:RankingsRegistry.resolveWith', 1, key, 'string')
	checkType('Module:RankingsRegistry.resolveWith', 2, choices, 'table', true)
	local parent, qualification = Registry.resolve(key)
	if not parent then return nil, qualification, key end

	local changed = false
	for _, name in ipairs(parent.qualifiers or {}) do
		local choice = choices and choices[name]
		if choice and choice ~= '' and Registry.applyQualifier(name, choice) then
			qualification[name] = choice
			changed = true
		end
	end
	if not changed then return parent, qualification, key end

	local matched = parent.key
	if not sameCut(qualification, Registry.baselineFor(parent.table)) then
		matched = nil
		for _, other in ipairs(RECORDS) do
			if other.source == 'preset' and other.of == parent.key then
				local _, cut = Registry.resolve(other.key)
				if sameCut(qualification, cut) then matched = other.key; break end
			end
		end
	end
	return parent, qualification, matched
end

--- What a page calls the thing it ranks, cut by its qualification: "wooden
--- roller coaster", "alpine coaster", "roller coaster with inversions".
---
--- For a page whose arguments cut the list with no preset to name it. A preset
--- states its own `noun` and wins over this.
---
--- @param base table  the table's noun, `{ one, many }`
--- @param qualification table
--- @return table  `{ one, many }`
function Registry.nounFor(base, qualification)
	local noun = { one = base.one, many = base.many }
	local before, after = {}, {}
	-- Sorted, so two adjectives always come out in the same order.
	local names = {}
	for name in pairs(qualification or {}) do table.insert(names, name) end
	table.sort(names)
	for _, name in ipairs(names) do
		for _, option in ipairs((QUALIFIERS[name] or {}).options or {}) do
			if option.key == qualification[name] then
				if option.noun then noun = { one = option.noun.one, many = option.noun.many } end
				if option.adjective then table.insert(before, option.adjective) end
				if option.suffix then table.insert(after, option.suffix) end
			end
		end
	end
	local pre = #before > 0 and (table.concat(before, ' ') .. ' ') or ''
	local post = #after > 0 and (' ' .. table.concat(after, ' ')) or ''
	return { one = pre .. noun.one .. post, many = pre .. noun.many .. post }
end

--- The portal's own article, and its regional siblings.
---
--- Same shape as a record's regional pages -- the worldwide title plus the
--- region in brackets -- so the two families are named alike and a reader who
--- has learned one has learned the other. None of the regional ones exist yet;
--- the portal renders them as gaps rather than hiding them.
Registry.PORTAL_PAGE = 'Rankings portal'

--- @param regionKey string
--- @return string|nil  nil for an unknown region
function Registry.portalPageFor(regionKey)
	checkType('Module:RankingsRegistry.portalPageFor', 1, regionKey, 'string')
	local region = Continents.get(regionKey)
	if not region then return nil end
	return Registry.titleFor(Registry.PORTAL_PAGE .. ' (' .. region.label .. ')')
end

--- Translate one qualifier choice into the thing that applies it.
---
--- `qualify = { material = 'wooden' }` on a preset is the registry's own
--- vocabulary. This is the only place that knows material means Scope's
--- `material` dimension and that 'wooden' is stored as 'Wooden' -- a renderer
--- that knew either would have to be edited every time a column moved.
---
--- @param name string	 a QUALIFIERS key
--- @param choice string  an option key within it
--- @return string|nil target  'scope' | 'records' | 'measure'
--- @return string|nil name	   the dimension, option or measure key to set
--- @return any value		   what to set it to
function Registry.applyQualifier(name, choice)
	checkType('Module:RankingsRegistry.applyQualifier', 1, name, 'string')
	local definition = QUALIFIERS[name]
	if not definition then return nil, nil, nil end
	for _, option in ipairs(definition.options) do
		if option.key == choice then
			return definition.target, definition.dimension, option.value
		end
	end
	return nil, nil, nil
end

Registry.RECORDS = RECORDS
Registry.REGIONS = REGIONS
Registry.COUNTRIES = COUNTRIES
Registry.QUALIFIERS = QUALIFIERS

return Registry
