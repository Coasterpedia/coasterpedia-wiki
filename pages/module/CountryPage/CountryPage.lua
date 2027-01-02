require("strict");
local getArgs = require('Module:Arguments').getArgs
local cargoUtils = require( 'Module:CargoUtils' )
local maps = require( 'Module:Maps' )
local countryConvert = require( 'Module:Country handler' ).country
local Scope = require( 'Module:Scope' )
local FuzzyDate = require( 'Module:FuzzyDate' )
local Counts = require( 'Module:Counts' )
local Records = require( 'Module:Records' )
local Tally = require( 'Module:ManufacturerTally' )
local Status = require( 'Module:Status' )
local ParkTally = require( 'Module:ParkTally' )
local Milestones = require( 'Module:Milestones' )
local LeadImage = require( 'Module:LeadImage' )
local PhotoGrid = require( 'Module:PhotoGrid' )
local Segmented = require( 'Module:Segmented' )
local Roster = require( 'Module:Roster' )
local Travelling = require( 'Module:Travelling' )
local ValueTally = require( 'Module:ValueTally' )
local Continents = require( 'Module:Continents' )
local lang = mw.language.getContentLanguage()

local p = {}

local function get_link(page, query, name)
	return '<span class="plainlinks">[' .. tostring(mw.uri.new{ host = "coasterpedia.net", path = "/wiki/" .. page, query = query }) .. ' ' .. name .. ']</span>'
end

--- Sets the short description for this object
local function set_short_description( frame, args )
	local shortdesc = 'Country'

	if args.State ~= nil then
		shortdesc = 'State in the United States'
	elseif args.Country == 'Ship' then
		shortdesc = 'Cruise ships with attractions'
	end

	frame:callParserFunction( 'SHORTDESC', shortdesc )
end

--------------------------------------------------------------------------------
-- Scoped sections (DR-004)
--------------------------------------------------------------------------------
-- Added 2026-09-12. These are the country page redesign's body, built on the
-- shared scoped-aggregate modules rather than on this file's own queries, so a
-- state page, a manufacturer page and Coasterpedia:Statistics can ask the same
-- questions.
--
-- Each section is separately invocable for testing:
--   {{#invoke:CountryPage|counts_section|Country=Germany}}

--- Attraction type colours, per DR-001 (2026-09-11). Park green accents the
--- parks tile -- the word "Parks" is right under it and nothing depends on
--- telling it from another tile -- but it is never used where colour has to
--- discriminate (DR-001, 2026-09-12).
local TYPE_COLOURS = {
	coaster = 'var(--t-type-coaster)',
	ride    = 'var(--t-type-ride)',
	slide   = 'var(--t-type-slide)',
	park    = 'var(--t-type-park)',
}

--- Unit words per measure kind, keyed by the article's own Units value.
local UNIT_WORDS = {
	length = { metric = 'm', imperial = 'ft' },
	speed  = { metric = 'km/h', imperial = 'mph' },
}

--- The browser each type's count links into.
--- Underscored, not spaced: get_link builds an external link, and a space in
--- the URL ends it -- "[https://…/wiki/Water slides?… Water slides]" parses as
--- a link to /wiki/Water with "slides?…" as part of its text.
local BROWSER_PAGE = {
	coaster = 'Coasters', ride = 'Rides', slide = 'Water_slides', park = 'Parks',
}

--- Country=Ship is the page for cruise ships, which the wiki stores as parks.
--- Only the words change: the table, the scope and the browser link stay the
--- parks' own, because that is where ships live.
local function is_ships( args )
	return args.Country == 'Ship' and not args.State
end

--- Counts, Roster and Milestones name the park kind from Scope's registry.
local function relabel( args, rows )
	if not is_ships( args ) then return rows end
	for _, row in ipairs( rows ) do
		if row.kind == 'park' then row.label, row.plural = 'Ship', 'Ships' end
	end
	return rows
end

local function scope_from_args( args )
	return Scope.new{ country = args.Country, state = args.State }
end

--- The browser query for this page's place, plus `extra`. loc=current, because
--- the browser's country filter otherwise also matches past locations, and
--- nothing on this page counts those.
local function place_query( args, extra )
	local query = { country = args.Country, loc = 'current' }
	if args.State then query.state = args.State end
	for k, v in pairs( extra or {} ) do query[ k ] = v end
	return query
end

--- A browser URL, bare, for a caller building its own link text.
local function browser_url( kind, query )
	return tostring( mw.uri.new{ host = 'coasterpedia.net', path = '/wiki/' .. BROWSER_PAGE[ kind ], query = query } )
end

--- A section heading, with an optional line under it such as a link.
---
--- Never wrap the heading in HTML. Parsoid ends a heading's <section> at the
--- wrapper's close, so the section's content falls outside it and Citizen's
--- collapse arrow hides only what sat in the wrapper.
local function section_head( title, aside )
	local head = '==' .. title .. '=='
	if not aside or aside == '' then
		return head
	end
	return head .. '\n'
		.. tostring( mw.html.create( 'div' ):addClass( 'cp-country__head-aside' ):wikitext( aside ) )
end

--- The rows past the first few of a list, folded behind a "Show all" button.
--- @param total number  every row in the list, the open ones included
--- @param noun string  what they are, in the plural
--- @return mw.html
local function collapsed_tail( total, noun )
	return mw.html.create( 'div' )
		:addClass( 'cp-country__tail mw-collapsible mw-collapsed' )
		:attr( 'data-expandtext', 'Show all ' .. lang:formatNum( total ) .. ' ' .. noun )
		:attr( 'data-collapsetext', 'Show fewer' )
end

--- Round to at most one decimal and group thousands, so a stored
--- 128.01599590349 reads as 128 rather than as a machine artefact.
local function formatNum( n )
	local rounded = math.floor( n * 10 + 0.5 ) / 10
	if rounded == math.floor( rounded ) then
		return lang:formatNum( math.floor( rounded ) )
	end
	return lang:formatNum( rounded )
end

--- A measurement marked up for Gadget:UnitSelect.
---
--- The gadget converts in place, so it needs the value and the unit in their
--- own elements and the system named on the wrapper: .convertable-length with
--- data-unit, wrapping .cp-value and .cp-unit. That class covers speed too --
--- its conversion table carries km/h and mph -- despite the name.
---
--- The value shown is the one the article entered, not the metric one. The
--- metric column is what the RANKING means; the raw value is what the article
--- said, and switching between them is the gadget's job, not ours.
local function measurement_html( entry, unitKind )
	local system = ( entry.units == 'imperial' ) and 'imperial' or 'metric'
	local shown = ( system == 'imperial' ) and entry.raw or entry.value
	if shown == nil then return nil end

	local words = UNIT_WORDS[ unitKind ]
	local wrapper = mw.html.create( 'span' )
	if words then
		wrapper:addClass( 'convertable-length' ):attr( 'data-unit', system )
	end
	wrapper:tag( 'span' ):addClass( 'cp-value' ):wikitext( formatNum( shown ) ):done()
	if words then
		wrapper:wikitext( ' ' )
		wrapper:tag( 'span' ):addClass( 'cp-unit' ):wikitext( words[ system ] ):done()
	end
	return tostring( wrapper )
end

--------------------------------------------------------------------------------

--- The tile's status split, bundled here rather than read from byGroup: that is
--- the colour group, whose 'transit' holds standing but not operating and
--- whose 'ended' holds unknown. Whatever no bundle names is "status unknown",
--- so the parts still sum to the tile's number.
local OPERATING = { 'operating', 'active', 'in business', 'in production' }

local TILE_BUNDLES = {
	{ words = 'operating', statuses = OPERATING },
	{ words = 'not operating', statuses = { 'standing but not operating', 'in storage', 'under refurbishment' } },
	{ words = 'upcoming', statuses = { 'under construction', 'planned' } },
	{ words = 'defunct', statuses = { 'defunct', 'discontinued' } },
	{ words = 'cancelled', statuses = { 'cancelled' } },
}

local function tile_detail( row )
	local detail, named = {}, 0
	for _, bundle in ipairs( TILE_BUNDLES ) do
		local n = Counts.sum( row, bundle.statuses )
		if n > 0 then table.insert( detail, lang:formatNum( n ) .. ' ' .. bundle.words ) end
		named = named + n
	end
	if row.total > named then
		table.insert( detail, lang:formatNum( row.total - named ) .. ' status unknown' )
	end
	return detail
end

--- The counts strip: one tile per type, each linking into that type's browser.
--- Replaces a 712-row table as the page's answer to "how much is here".
local function counts_html( args, rows )
	local strip = mw.html.create( 'div' ):addClass( 'cp-country__counts' )
	local any = false

	for _, row in ipairs( rows ) do
		if row.total > 0 then
			any = true
			-- get_link hands this to mw.uri.new, which takes a query TABLE and
			-- errors on a pre-built string. It does its own encoding.
			local query = { country = args.Country }
			if args.State then query.state = args.State end

			local tile = strip:tag( 'div' ):addClass( 'cp-country__tile' )
			-- A fill, not the card's border: the rounded border is the card's,
			-- and the type mark is a solid rule the card clips to its corners.
			tile:tag( 'div' ):addClass( 'cp-country__tile-rule' )
				:cssText( 'background:' .. TYPE_COLOURS[ row.kind ] ):done()

			tile:tag( 'div' ):addClass( 'cp-country__tile-n' )
				:wikitext( lang:formatNum( row.total ) ):done()
			tile:tag( 'div' ):addClass( 'cp-country__tile-label' )
				:wikitext( get_link( BROWSER_PAGE[ row.kind ], query, row.plural ) ):done()

			-- The split is spelled out rather than left to the colour: the
			-- lifecycle hues are an outline elsewhere and would collide here.
			local detail = tile_detail( row )
			if #detail > 0 then
				tile:tag( 'div' ):addClass( 'cp-country__tile-detail' )
					:wikitext( table.concat( detail, ' · ' ) ):done()
			end
		end
	end

	if not any then return '' end
	return tostring( strip )
end

function p.counts_section( frame )
	local args = getArgs( frame )
	return counts_html( args, relabel( args, Counts.forScope( scope_from_args( args ) ) ) )
end

--------------------------------------------------------------------------------

--- The record cards are Module:RankingsPortal's, markup and stylesheet both:
--- one object on two pages, so one stylesheet, loaded here beside this page's
--- own. A change to the portal's cards reaches these too.
local function record_styles( frame )
	return frame:extensionTag{ name = 'templatestyles',
		args = { src = 'Module:RankingsPortal/styles.css' } }
end

--- How many records one attraction must hold before it gets the hero instead
--- of a card each, as Module:RankingsPortal's HERO_MIN: a country's one big
--- coaster routinely holds every record, and the same photo on five cards
--- hides that rather than saying it.
local HERO_MIN = 3

local function record_value( record, entry )
	return measurement_html( entry, record.unit ) or lang:formatNum( entry.value or 0 )
end

--- The record's name as the way in to its ranking: the browser sorted on its
--- measure. Plain text where the panel has no browser filter.
local function record_link( item, label )
	label = label or item.record.label
	if not item.href then return label end
	return '<span class="plainlinks">[' .. item.href .. ' ' .. label .. ']</span>'
end

local function page_link( entry )
	local name = entry.name or entry.page
	return entry.page and ( '[[' .. entry.page .. '|' .. name .. ']]' ) or name
end

--- "A, B and C". Past MAX_JOINT the ranking has the rest, so "others" links it.
local function holder_links( item )
	local names = {}
	for _, entry in ipairs( item.record.holders ) do table.insert( names, page_link( entry ) ) end
	if item.record.jointMore then table.insert( names, record_link( item, 'others' ) ) end
	-- A duelling coaster's figure is one track's (Module:CoasterTracks), as the portal says.
	if #names == 1 then
		local track = item.record.holders[ 1 ] and item.record.holders[ 1 ].track
		return track and ( names[ 1 ] .. ' (' .. track .. ')' ) or names[ 1 ]
	end
	return table.concat( names, ', ', 1, #names - 1 ) .. ' and ' .. names[ #names ]
end

--- The holders' parks, each once. No country, as the portal adds: this page is
--- about one.
local function holder_place( holders )
	local parks, seen = {}, {}
	for _, entry in ipairs( holders ) do
		if entry.park and entry.park ~= '' and not seen[ entry.park ] then
			seen[ entry.park ] = true
			table.insert( parks, entry.park )
		end
	end
	return table.concat( parks, '; ' )
end

--- A photo box, or the placeholder holding its space so a row of cards stays
--- one height. alt is empty: the holder's name on the card is the accessible name.
local function record_photo( entry, file )
	if not ( file and entry and entry.page ) then
		return mw.html.create( 'div' ):addClass( 'cp-rank__photo cp-rank__photo--empty t-photo-placeholder' )
	end
	return mw.html.create( 'div' ):addClass( 'cp-rank__photo' )
		:wikitext( '[[' .. file .. '|link=' .. entry.page .. '|alt=|class=cp-rank__img|300x300px]]' )
end

--- One record: photo, type rule, then record, figure, holder, place -- the way
--- in, the fact, the name and the context, as the portal stacks them. A joint
--- record is one card naming every holder, over the first one with a photo.
local function record_card( item, kind, files )
	local holders = item.record.holders
	local shown = holders[ 1 ]
	for _, entry in ipairs( holders ) do
		if entry.page and files[ entry.page ] then shown = entry; break end
	end

	local root = mw.html.create( 'div' ):addClass( 'cp-rank__card cp-rank__card--' .. kind )
	root:node( record_photo( shown, shown.page and files[ shown.page ] ) )
	root:tag( 'div' ):addClass( 'cp-rank__rule' ):done()
	local body = root:tag( 'div' ):addClass( 'cp-rank__body' )
	body:tag( 'div' ):addClass( 'cp-rank__record' ):wikitext( record_link( item ) ):done()
	body:tag( 'div' ):addClass( 'cp-rank__value' ):wikitext( record_value( item.record, holders[ 1 ] ) ):done()
	body:tag( 'div' ):addClass( 'cp-rank__holder' ):wikitext( holder_links( item ) ):done()
	local place = holder_place( holders )
	if place ~= '' then body:tag( 'div' ):addClass( 'cp-rank__meta' ):wikitext( place ):done() end
	return root
end

--- One attraction, its photo once, and every record it holds as a row of
--- record and figure: the portal's hero.
local function record_hero( entry, items, total, kind, noun, files )
	local root = mw.html.create( 'div' ):addClass( 'cp-rank__hero cp-rank__card--' .. kind )
	root:tag( 'div' ):addClass( 'cp-rank__rule' ):done()

	local inner = root:tag( 'div' ):addClass( 'cp-rank__hero-inner' )
	inner:node( record_photo( entry, entry.page and files[ entry.page ] ) )
	local body = inner:tag( 'div' ):addClass( 'cp-rank__hero-body' )
	body:tag( 'div' ):addClass( 'cp-rank__hero-name' ):wikitext( page_link( entry ) ):done()
	local place = holder_place( { entry } )
	if place ~= '' then body:tag( 'div' ):addClass( 'cp-rank__meta' ):wikitext( place ):done() end
	body:tag( 'p' ):addClass( 'cp-rank__hero-lede' ):wikitext( #items == total
		and ( 'Holds every ' .. noun .. ' record here.' )
		or ( 'Holds ' .. #items .. ' of the ' .. noun .. ' records at once.' ) ):done()

	local list = body:tag( 'div' ):addClass( 'cp-rank__hero-list' )
	for _, item in ipairs( items ) do
		local line = list:tag( 'div' ):addClass( 'cp-rank__hero-row' )
		line:tag( 'div' ):addClass( 'cp-rank__hero-record' ):wikitext( record_link( item ) ):done()
		-- Each record's own row: `entry` carries only the first record's value.
		line:tag( 'div' ):addClass( 'cp-rank__value' ):wikitext( record_value( item.record, item.record.holders[ 1 ] ) ):done()
	end
	return root
end
--- The records worth a card for one scope and table, or nil when there are none.
---
--- A record needs something to beat. With one candidate the card only says the
--- scope has one coaster with that measurement -- Yemen's "Most inversions: 1".
--- Two rows per measure is the same query with a larger limit.
---
--- Level at the top is a joint record, and its card names every holder --
--- Silver Star and Der Schwur des Kärnan are both 73 m. Past MAX_JOINT the card
--- says "and others", linking the ranking that names them. A tie still needs
--- something beneath it: two coasters with one inversion each hold no record
--- between them. Level means level as shown, to one decimal of the metric value.
local MAX_JOINT = 3

local function ranked_records( scope, tableName )
	local limit = MAX_JOINT + 1
	local records = Records.forScope( scope, {
		table = tableName,
		measures = { 'height', 'speed', 'length', 'drop', 'inversions' },
		limit = limit,
	} )
	local function level( entry ) return math.floor( ( entry.value or 0 ) * 10 + 0.5 ) end

	local ranked = {}
	for _, record in ipairs( records ) do
		local top = level( record.entries[ 1 ] )
		local holders, levelled, beaten = {}, 0, false
		for _, entry in ipairs( record.entries ) do
			if level( entry ) == top then
				levelled = levelled + 1
				if #holders < MAX_JOINT then table.insert( holders, entry ) end
			else
				beaten = true
			end
		end
		-- A full page of ties may have more beneath it; a short one has none.
		if beaten or #record.entries >= limit then
			record.holders = holders
			record.joint = #holders > 1
			record.jointMore = levelled > MAX_JOINT
			table.insert( ranked, record )
		end
	end
	return #ranked > 0 and ranked or nil
end

--- Lead photos for every leader across a section's panels, in one
--- Module:LeadImage call rather than one per tab. One coaster holding three
--- records is looked up once.
local function record_files( sets )
	local lookups, seen = {}, {}
	for _, ranked in ipairs( sets ) do
		for _, record in ipairs( ranked ) do
			for _, entry in ipairs( record.holders ) do
				if entry.page and not seen[ entry.page ] then
					seen[ entry.page ] = true
					table.insert( lookups, { page = entry.page, image = entry.image, kind = 'attraction' } )
				end
			end
		end
	end
	if #lookups == 0 then return {} end
	return LeadImage.forRows( lookups, { rescue = true } )
end

--- The cards for ranked records from one table, with the hero first when one
--- attraction holds HERO_MIN or more of them.
---
--- `query` is the browser filter matching their scope; each record links to it
--- sorted on its own measure. The browser cannot leave shuttles out, so a coaster
--- height ranking can open on a taller shuttle than the card names.
---
--- The hero goes to the attraction holding the most, first in measure order on
--- a tie. A joint record stays a card: the hero's rows name no holder, so the
--- other holder would vanish.
local function records_panel( ranked, tableName, noun, query, files )
	local kind = Scope.entry( tableName ).kind

	local items = {}
	for _, record in ipairs( ranked ) do
		local href
		if query then
			-- The browser keys a range sort on the column as entered, and ranks
			-- on its metric twin, as Records does.
			local sorted = { sort = record.column:lower() .. '-desc' }
			for k, v in pairs( query ) do sorted[ k ] = v end
			href = browser_url( kind, sorted )
		end
		table.insert( items, { record = record, href = href } )
	end

	local held, order, sweep = {}, {}, nil
	for _, item in ipairs( items ) do
		local page = not item.record.joint and item.record.holders[ 1 ].page
		if page then
			if not held[ page ] then held[ page ] = {}; table.insert( order, page ) end
			table.insert( held[ page ], item )
		end
	end
	for _, page in ipairs( order ) do
		if #held[ page ] >= HERO_MIN and ( not sweep or #held[ page ] > #held[ sweep ] ) then
			sweep = page
		end
	end

	local root = mw.html.create( 'div' ):addClass( 'cp-country__records' )
	local inHero = {}
	if sweep then
		local swept = held[ sweep ]
		for _, item in ipairs( swept ) do inHero[ item ] = true end
		root:node( record_hero( swept[ 1 ].record.holders[ 1 ], swept, #items, kind, noun, files ) )
	end
	local grid
	for _, item in ipairs( items ) do
		if not inHero[ item ] then
			grid = grid or root:tag( 'div' ):addClass( 'cp-rank__grid' )
			grid:node( record_card( item, kind, files ) )
		end
	end
	return root
end
--- Says what Module:Records leaves out of coaster height, on a panel that
--- actually ranks height.
local function shuttle_note( records )
	for _, record in ipairs( records ) do
		if record.key == 'height' then
			return '\n' .. tostring( mw.html.create( 'div' ):addClass( 'cp-country__aside' )
				:wikitext( '[[Shuttle]] [[roller coasters]] are excluded from height rankings.' ) )
		end
	end
	return ''
end

--- Records, one tab per attraction type, and one for wooden coasters.
---
--- Eight subsections and twelve wikitables become four cards behind a tab. The
--- old page guarded a whole type on "does this country have any at all", so one
--- coaster in Yemen unlocked ten empty subsections; here a measure with no rows
--- is simply not returned, and a type with no records grows no tab.
---
--- Wooden is a tab beside Coasters, not a Steel/Wooden split of it: the split
--- loses the headline "tallest coaster in X", and ~35 coasters are neither
--- (Mixed, Other, blank).
---
--- Module:Segmented, not TabberNeue restyled: DR-005. The control sits above
--- its panels, under the section heading.
local function records_html( frame, args, scope )
	-- Records ranks what is operating, so the ranking links filter to it too.
	local query = place_query( args, { status = 'operating' } )

	-- Every panel is ranked before any is drawn, so the photos are one lookup.
	local panels = {}
	for _, entry in ipairs( scope:tables{ attractionsOnly = true } ) do
		table.insert( panels, {
			label = entry.plural, kind = entry.kind, table = entry.name, query = query,
			noun = lang:lcfirst( entry.label ), ranked = ranked_records( scope, entry.name ),
		} )
		if entry.kind == 'coaster' then
			local wooden = Scope.new{ country = args.Country, state = args.State, material = 'Wooden' }
			table.insert( panels, {
				label = 'Wooden', kind = entry.kind, table = entry.name, noun = 'wooden coaster',
				query = place_query( args, { status = 'operating', material = 'Wooden' } ),
				ranked = ranked_records( wooden, entry.name ),
			} )
		end
	end

	local sets = {}
	for _, panel in ipairs( panels ) do
		if panel.ranked then table.insert( sets, panel.ranked ) end
	end
	if #sets == 0 then return '' end
	local files = record_files( sets )

	local tabs = {}
	for _, panel in ipairs( panels ) do
		if panel.ranked then
			local note = panel.kind == 'coaster' and shuttle_note( panel.ranked ) or ''
			table.insert( tabs, {
				label = panel.label,
				content = tostring( records_panel( panel.ranked, panel.table, panel.noun, panel.query, files ) ) .. note,
			} )
		end
	end
	return record_styles( frame ) .. Segmented.render( tabs, { label = 'Record type' } )
end

function p.records_section( frame )
	local args = getArgs( frame )
	return records_html( frame, args, scope_from_args( args ) )
end

--------------------------------------------------------------------------------

--- The manufacturers based in this country, and what they have built.
---
--- Where the firms are, with worldwide totals: Module:ManufacturerTally.basedIn
--- says why. Four queries -- one for the firms, three for the global tally.
function p.manufacturers_section( frame )
	local args = getArgs( frame )
	if args.Country == nil or args.Country == '' then return '' end
	-- Manufacturers carries a country and no state. A state page cannot say which
	-- firms are based in it, and listing the whole country's would claim it had.
	if args.State then return '' end

	local kept = Tally.basedIn( Scope.new{ country = args.Country } )
	if #kept == 0 then return '' end

	local OPEN = 10
	local max = math.max( kept[ 1 ].total, 1 )
	local wrap = mw.html.create( 'div' ):addClass( 'cp-country__makers' )
	-- Before the table: it changes what every number in it means.
	wrap:tag( 'div' ):addClass( 'cp-country__aside cp-country__aside--lead' )
		:wikitext( 'Attractions manufactured by companies based here, distributed worldwide.' ):done()

	local head = wrap:tag( 'div' ):addClass( 'cp-country__maker cp-country__maker--head' )
	head:tag( 'span' ):wikitext( 'Manufacturer' ):done()
	head:tag( 'span' ):done()
	for _, col in ipairs{
		{ kind = 'coaster', label = 'Coasters' },
		{ kind = 'ride',    label = 'Rides' },
		{ kind = 'slide',   label = 'Water slides' },
	} do
		local cell = head:tag( 'span' )
		cell:tag( 'span' ):addClass( 'cp-country__swatch' )
			:cssText( 'background:' .. TYPE_COLOURS[ col.kind ] ):done()
		cell:wikitext( col.label )
	end
	head:tag( 'span' ):wikitext( 'Total' ):done()

	local tail
	if #kept > OPEN then
		tail = collapsed_tail( #kept, 'manufacturers' )
	end

	for index, row in ipairs( kept ) do
		local host = ( tail and index > OPEN ) and tail or wrap
		local line = host:tag( 'div' ):addClass( 'cp-country__maker' )

		local nameCell = line:tag( 'span' )
		nameCell:wikitext( '[[' .. row.target .. '|' .. row.display .. ']]' )
		-- Lifecycle, and only when it is not the unremarkable one: a defunct
		-- manufacturer's output is history, and the row should say so.
		if row.status and row.status ~= '' and Status.group( row.status ) ~= 'live' then
			nameCell:wikitext( ' ' .. ( Status.get_pill( row.status ) or '' ) )
		end

		local track = line:tag( 'span' ):addClass( 'cp-country__bar' )
		local fill = track:tag( 'span' ):addClass( 'cp-country__bar-fill' )
			:cssText( 'width:' .. string.format( '%.2f', row.total / max * 100 ) .. '%' )
		local present = {}
		for _, kind in ipairs{ 'coaster', 'ride', 'slide' } do
			if row.counts[ kind ] > 0 then table.insert( present, kind ) end
		end
		for i, kind in ipairs( present ) do
			local seg = fill:tag( 'span' ):addClass( 'cp-country__seg' )
				:cssText( 'width:' .. string.format( '%.2f', row.counts[ kind ] / row.total * 100 )
					.. '%;background:' .. TYPE_COLOURS[ kind ] )
			-- Park and ride sit 1.13:1 apart, so touching fills need a hairline
			-- in the page ground (DR-001, 2026-09-12).
			if i < #present then seg:addClass( 'cp-country__seg--divided' ) end
		end

		-- Each number carries its own word, shown only where the header row is
		-- hidden: on a phone the numbers leave their columns and need naming.
		for _, col in ipairs{
			{ kind = 'coaster', one = 'coaster',     many = 'coasters' },
			{ kind = 'ride',    one = 'ride',        many = 'rides' },
			{ kind = 'slide',   one = 'water slide', many = 'water slides' },
		} do
			local n = row.counts[ col.kind ]
			local cell = line:tag( 'span' ):addClass( 'cp-country__num' )
			if n > 0 then
				cell:wikitext( lang:formatNum( n ) )
				cell:tag( 'span' ):addClass( 'cp-country__num-word' )
					:wikitext( ' ' .. ( n == 1 and col.one or col.many ) ):done()
			else
				cell:addClass( 'cp-country__num--none' ):wikitext( '—' )
			end
		end
		local total = line:tag( 'span' ):addClass( 'cp-country__num cp-country__num--total' )
			:wikitext( lang:formatNum( row.total ) )
		total:tag( 'span' ):addClass( 'cp-country__num-word' ):wikitext( ' total' ):done()
	end

	if tail then wrap:node( tail ) end
	return tostring( wrap )
end

--------------------------------------------------------------------------------

--- The stacked date the phone layout shows: the finest unit the date claims on
--- top, the coarser context beneath. Same rule as Module:NewAndUpcoming's
--- dateParts, so a date reads the same here as on the main page:
---     day 17 / Oct (+ year when not this year) · month Dec / year · year 2027
local function date_parts( date, precision )
	local year = lang:formatDate( 'Y', date )
	local currentYear = lang:formatDate( 'Y' )
	precision = tostring( precision or '' )
	if precision == '3' then return year, nil end
	local month = lang:formatDate( 'M', date )
	if precision == '2' then
		return month, year ~= currentYear and year or nil
	end
	if year ~= currentYear then month = month .. ' ' .. year end
	return lang:formatDate( 'j', date ), month
end

--- What is opening next: overdue, then dated soonest first, then "2026 or
--- later", then undated.
---
--- The first ten are open and the rest are behind "Show all", because most are
--- dated only to a year and the ten are then just the start of the alphabet.
--- All but the dated ones take what is under construction only: "opening soon" is
--- not about a plan, or something standing but not operating or in storage.
function p.upcoming_section( frame )
	local OPEN = 10
	-- Rows asked of each table: far more than any country has announced.
	local EVERY_OPENING = 300
	local BUILDING = { 'under construction' }
	local args = getArgs( frame )
	local scope = scope_from_args( args )

	local rows = {}
	for _, opts in ipairs{
		-- Never collapsed into the park: each of these articles needs its
		-- date or its status corrected, so each is there to be found.
		{ when = 'overdue', order = 'asc', statuses = BUILDING },
		-- Collapsed the way the main page's card is: a park opening with its
		-- rides is one event.
		{ when = 'future', order = 'asc', collapseIntoPark = true },
		{ when = 'openEnded', order = 'asc', collapseIntoPark = true, statuses = BUILDING },
		{ when = 'undated', statuses = BUILDING },
	} do
		opts.event, opts.fetch = 'opening', EVERY_OPENING
		for _, row in ipairs( Milestones.forScope( scope, opts ) ) do
			row.when = opts.when
			table.insert( rows, row )
		end
	end
	relabel( args, rows )
	if #rows == 0 then return '' end

	local wrap = mw.html.create( 'div' ):addClass( 'cp-country__upcoming' )

	local tail = #rows > OPEN and collapsed_tail( #rows, 'openings' ) or nil

	for index, row in ipairs( rows ) do
		local host = ( tail and index > OPEN ) and tail or wrap
		local line = host:tag( 'div' ):addClass( 'cp-country__coming' )
		line:tag( 'span' ):addClass( 'cp-country__dot' )
			:cssText( 'background:' .. TYPE_COLOURS[ row.kind ] ):done()

		local when = line:tag( 'span' ):addClass( 'cp-country__coming-date' )
		-- Lead with the constant: the date is what the list is ordered by, and
		-- a row without one says so in the same place.
		--
		-- Rendered at the precision Cargo stored, not at day precision. An
		-- article saying only "2027" is kept as 2027-01-01, and printing that
		-- as "1 Jan 2027" invents an announcement nobody made.
		--
		-- Both forms are emitted and the stylesheet picks one: the full date on
		-- a wide screen, the stacked day-over-month on a phone, where the full
		-- one took the width the name needed.
		local full, above, word, primary, secondary
		if row.when == 'undated' then
			when:addClass( 'cp-country__coming-date--none' )
			full, above = 'No date', 'No date'
		else
			-- "Late 2028": as it was written, not the year it falls in.
			local written, vague = FuzzyDate.format( row.edtf )
			if vague then
				when:addClass( 'cp-country__coming-date--vague' )
				full = written
				word, primary, secondary = FuzzyDate.stack( row.edtf )
			else
				full = cargoUtils.format_date( row.date, row.precision )
					or lang:formatDate( 'j M Y', row.date )
				primary, secondary = date_parts( row.date, row.precision )
			end
			if row.when == 'overdue' then
				when:addClass( 'cp-country__coming-date--overdue' )
				full, above = 'Was due ' .. full, 'Was due'
			end
		end
		when:tag( 'span' ):addClass( 'cp-country__coming-date-full' ):wikitext( full ):done()
		local stack = when:tag( 'span' ):addClass( 'cp-country__coming-date-stack' )
		if above then
			stack:tag( 'span' ):addClass( 'cp-country__coming-date-secondary' ):wikitext( above ):done()
		end
		if word then
			stack:tag( 'span' ):addClass( 'cp-country__coming-date-secondary' ):wikitext( word ):done()
		end
		if primary then
			stack:tag( 'span' ):addClass( 'cp-country__coming-date-primary' ):wikitext( primary ):done()
		end
		if secondary then
			stack:tag( 'span' ):addClass( 'cp-country__coming-date-secondary' ):wikitext( secondary ):done()
		end

		local what = line:tag( 'span' ):addClass( 'cp-country__coming-what' )
		what:wikitext( '[[' .. row.page .. '|' .. ( row.name or row.page ) .. ']]' )
		-- On a phone the type column goes and its word leads this line instead,
		-- "Roller coaster · Park", as the main page's list reads.
		local hasPark = row.park and row.park ~= ''
		local sub = what:tag( 'span' ):addClass( 'cp-country__coming-park' )
		if not hasPark then sub:addClass( 'cp-country__coming-park--kind-only' ) end
		sub:tag( 'span' ):addClass( 'cp-country__coming-kind' )
			:wikitext( row.label .. ( hasPark and ' · ' or '' ) ):done()
		if hasPark then sub:wikitext( row.park ) end

		line:tag( 'span' ):addClass( 'cp-country__coming-type' ):wikitext( row.label ):done()
	end
	if tail then wrap:node( tail ) end

	return tostring( wrap )
end

--------------------------------------------------------------------------------

--- The biggest parks, ranked by how much they hold.
---
--- No curation: the ranking is total attractions, which is the number the
--- reader came for and needs no maintaining across 124 countries. The count
--- beside each name is also what makes a waterpark legible as one without a
--- park-type field -- "17 water slides" says it.
---
--- Operating attractions only. Counting every status ranked parks by rides they
--- no longer have, and still missed the ones that had moved away, whose link
--- to the park is a past stint: neither "now" nor "ever".
local function parks_html( frame, args, scope, countRows )
	local now = Scope.new{ country = args.Country, state = args.State, status = OPERATING }
	local rows = ParkTally.forScope( now, { limit = 8 } )
	if #rows == 0 then return '' end

	-- A park's Image= that is not a file falls through to the lead cascade: a
	-- card with a photo box to fill is worth the second round of queries.
	local lookups = {}
	for _, row in ipairs( rows ) do
		table.insert( lookups, { page = row.target, image = row.image, kind = 'park' } )
	end
	local files = LeadImage.forRows( lookups, { rescue = true } )

	local grid = PhotoGrid.new{ class = 'cp-country__parks' }
	for _, row in ipairs( rows ) do
		local parts = {}
		for _, col in ipairs{
			{ kind = 'coaster', one = 'roller coaster', many = 'roller coasters' },
			{ kind = 'ride',    one = 'ride',           many = 'rides' },
			{ kind = 'slide',   one = 'water slide',    many = 'water slides' },
		} do
			local n = row.counts[ col.kind ]
			if n > 0 then
				table.insert( parts, lang:formatNum( n ) .. ' ' .. ( n == 1 and col.one or col.many ) )
			end
		end

		local ended = row.status and row.status ~= '' and Status.group( row.status ) ~= 'live'
		grid:add{
			page = row.target,
			title = row.display,
			image = files[ row.target ],
			lead = lang:formatNum( row.total ),
			meta = table.concat( parts, ' · ' ),
			-- The pill says the word; the dimming is reinforcement, never the
			-- only channel.
			status = ended and row.status or nil,
			muted = ended or nil,
		}
	end

	-- The link to the rest goes under the heading, so it is returned apart.
	local more
	local total = Counts.totalFor( scope, 'park', countRows )
	if total > #rows then
		local query = { country = args.Country }
		if args.State then query.state = args.State end
		more = get_link( 'Parks', query, 'All ' .. lang:formatNum( total ) .. ( is_ships( args ) and ' ships' or ' parks' ) ) .. ' →'
	end

	return grid:render( frame ), more
end

function p.parks_section( frame )
	local args = getArgs( frame )
	local grid, more = parks_html( frame, args, scope_from_args( args ) )
	if more then
		grid = grid .. tostring( mw.html.create( 'div' ):addClass( 'cp-country__aside' ):wikitext( more ) )
	end
	return grid
end

--------------------------------------------------------------------------------

--- The attractions that belong to no park.
---
--- Travelling is a scope dimension, so this is the same Counts and Records the
--- rest of the page runs, asked of a narrower scope. Two types wide, not three:
--- no water slide travels, and Water_Slides has no Owner column to find one
--- with, so the type is absent rather than empty.
---
--- One tab per type, as Records: Module:Segmented (DR-005). Each tab ends in a
--- link to that type's browser filtered to the travelling ones -- per type,
--- because there is one browser per type and none holds them all.
function p.travelling_section( frame )
	local args = getArgs( frame )
	local scope = Scope.new{
		country = args.Country, state = args.State, travelling = true,
	}

	local counts = Counts.forScope( scope, { attractionsOnly = true } )
	local parts = {}
	for _, row in ipairs( counts ) do
		if row.total > 0 then
			table.insert( parts, lang:formatNum( row.total ) .. ' '
				.. ( row.total == 1 and row.label:lower() or row.plural:lower() ) )
		end
	end
	if #parts == 0 then return '' end

	local wrap = mw.html.create( 'div' ):addClass( 'cp-country__travelling' )
	wrap:tag( 'p' ):wikitext(
		table.concat( parts, ' and ' ) .. ' travel around the country.'
	):done()

	local ranked, sets = {}, {}
	for _, entry in ipairs( counts ) do
		if entry.total > 0 then
			ranked[ entry.table ] = ranked_records( scope, entry.table )
			if ranked[ entry.table ] then table.insert( sets, ranked[ entry.table ] ) end
		end
	end
	local files = record_files( sets )

	local tabs = {}
	for _, entry in ipairs( counts ) do
		if entry.total > 0 then
			local records = ranked[ entry.table ]
			local content = ''
			if records then
				local grid = records_panel( records, entry.table, 'travelling ' .. entry.label:lower(),
					place_query( args, { status = 'operating', travelling = '1' } ), files )
				content = tostring( grid ) .. ( entry.kind == 'coaster' and shuttle_note( records ) or '' ) .. '\n'
			end
			local text = entry.total == 1 and ( 'The one travelling ' .. entry.label:lower() )
				or ( 'All ' .. lang:formatNum( entry.total ) .. ' travelling ' .. entry.plural:lower() )
			content = content .. tostring( mw.html.create( 'div' ):addClass( 'cp-country__aside' ):wikitext(
				get_link( BROWSER_PAGE[ entry.kind ], place_query( args, { travelling = '1' } ), text ) .. ' →'
			) )
			table.insert( tabs, { label = entry.plural, content = content } )
		end
	end

	return ( #sets > 0 and record_styles( frame ) or '' ) .. tostring( wrap ) .. '\n'
		.. Segmented.render( tabs, { label = 'Attraction type' } )
end

--- The map, lifted out of the infobox into a band of its own.
---
--- Same renderData call the infobox made: every point carries its own status
--- and the reader switches between Operating and Everything, with the four
--- tables as four type facets.
function p.map_section( frame )
	local args = getArgs( frame )
	local match = { { columns = { 'Country' }, values = { args.Country } } }
	if args.State ~= nil then
		table.insert( match, { columns = { 'State' }, values = { args.State } } )
	end

	return tostring( mw.html.create( 'div' ):addClass( 'cp-country__map' ):wikitext(
		maps.renderData( frame, {
			match = match,
			layers = { { tables = {
				{ name = 'Roller_Coasters' }, { name = 'Rides' },
				{ name = 'Water_Slides' }, { name = 'Amusement_Parks' },
			} } },
		} )
	) )
end

--------------------------------------------------------------------------------
-- Sparse country
--------------------------------------------------------------------------------

--- Below this many attractions the page lists what is there instead of counting
--- and ranking it. 22 countries hold exactly one coaster, and for them the full
--- layout is a tile reading 1, a map with one pin, and a parks grid of one red
--- link. The sparse layout says the true thing once, shows each entry, and
--- turns what is missing into specific jobs.
local SPARSE_BELOW = 10

local NUMBER_WORDS = { 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine' }

local function number_word( n )
	return NUMBER_WORDS[ n ] or lang:formatNum( n )
end

--- "a", "a and b", "a, b and c"; `word` replaces "and".
local function join_list( list, word )
	if #list <= 1 then return list[ 1 ] or '' end
	return table.concat( list, ', ', 1, #list - 1 ) .. ' ' .. ( word or 'and' ) .. ' ' .. list[ #list ]
end

local function attraction_total( counts )
	local n = 0
	for _, row in ipairs( counts ) do
		if row.kind ~= 'park' then n = n + row.total end
	end
	return n
end

--- "in Yemen", "in the Bahamas", "in Georgia", "on cruise ships".
local function place_phrase( args )
	if args.State then return 'in ' .. args.State end
	if args.Country == 'Ship' then return 'on cruise ships' end
	return 'in ' .. ( countryConvert( args.Country ) or args.Country )
end

local function sparse_intro( args, counts )
	local parts = {}
	for _, row in ipairs( counts ) do
		if row.total > 0 then
			table.insert( parts, number_word( row.total ) .. ' '
				.. ( row.total == 1 and row.label or row.plural ):lower() )
		end
	end

	local text
	if #parts == 0 then
		text = 'Coasterpedia holds no attractions ' .. place_phrase( args ) .. ' yet.'
	else
		text = 'Coasterpedia holds ' .. join_list( parts ) .. ' ' .. place_phrase( args ) .. ' so far.'
	end
	return tostring( mw.html.create( 'p' ):addClass( 'cp-country__intro' ):wikitext( text
		.. ' To add something here, write its article. There’s no separate list to update.' ) )
end

--- A Location with the page's own country and state trimmed off the end.
local function local_part( location, args )
	local text = cargoUtils.cleanName( location )
	if not text then return nil end
	for _, suffix in ipairs{ args.Country or '', args.State or '' } do
		if suffix ~= '' then
			text = text:gsub( ',%s*' .. suffix:gsub( '%p', '%%%0' ) .. '%s*$', '' )
		end
	end
	return text ~= '' and text or nil
end

local function when_phrase( date, precision )
	return cargoUtils.format_date( date, precision ) or date:sub( 1, 4 )
end

--- "Travelling (Joe Showman)" when Module:Travelling's rule says the attraction
--- tours, else nil. Asked before the park, because a touring ride's Park= is as
--- often a placeholder -- Mauritius has one reading "Owner unknown" -- as a name.
local function travelling_label( row, args )
	if row.kind == 'park' then return nil end
	local label = Travelling.label( row.park, row.owner, row.location, args.Country )
	if label and ( label:find( '^Travell?ing$' ) or label:find( '^Travell?ing %(' ) ) then
		return label
	end
	return nil
end

local function no_opening_date( row )
	return not ( row.opened or row.openedEdtf or row.opening or row.openingEdtf )
end

--- Park, place and date, in that order. The park stays wikitext, so a linked
--- park with no article shows red -- the same gap the help section names.
local function entry_where( row, args )
	local parts = {}
	local function add( v ) if v then table.insert( parts, v ) end end

	if row.travelling then
		add( row.travelling )
	else
		add( row.park )
		add( local_part( row.location, args ) )
	end

	if row.opened then
		add( 'Opened ' .. when_phrase( row.opened, row.openedPrecision ) )
	elseif row.openedEdtf and FuzzyDate.format( row.openedEdtf ) then
		-- "1989 or earlier": a date, though not an exact one.
		add( 'Opened ' .. FuzzyDate.format( row.openedEdtf ) )
	elseif row.opening then
		add( 'Opening ' .. when_phrase( row.opening, row.openingPrecision ) )
	elseif row.openingEdtf and FuzzyDate.format( row.openingEdtf ) then
		add( 'Opening ' .. FuzzyDate.format( row.openingEdtf ) )
	end
	return table.concat( parts, ' · ' )
end

--- One entry. The photo column is always rendered, placeholder or not, so the
--- names line up down the list.
local function roster_row( row, file, args )
	local line = mw.html.create( 'div' ):addClass( 'cp-country__entry' )

	local photo = line:tag( 'div' ):addClass( 'cp-country__entry-photo' )
	if file then
		-- alt is empty on purpose: the name beside it is the accessible name.
		photo:wikitext( '[[' .. file .. '|240px|alt=|link=' .. row.page .. ']]' )
	else
		photo:addClass( 't-photo-placeholder' )
	end

	local body = line:tag( 'div' ):addClass( 'cp-country__entry-body' )
	local head = body:tag( 'div' ):addClass( 'cp-country__entry-head' )
	head:tag( 'span' ):addClass( 'cp-country__entry-name' )
		:wikitext( '[[' .. row.page .. '|' .. row.display .. ']]' ):done()
	if row.status then head:wikitext( Status.get_pill( row.status ) ) end

	local where = entry_where( row, args )
	if where ~= '' then
		body:tag( 'div' ):addClass( 'cp-country__entry-where' ):wikitext( where ):done()
	end

	-- Not an ipairs over a literal: a blank category would stop it before the
	-- manufacturer.
	local chips = {}
	local category, maker = cargoUtils.cleanName( row.category ), cargoUtils.cleanName( row.manufacturer )
	if category then table.insert( chips, category ) end
	if maker then table.insert( chips, maker ) end
	if #chips > 0 then
		local strip = body:tag( 'div' ):addClass( 'cp-country__entry-chips' )
		for _, value in ipairs( chips ) do
			strip:tag( 'span' ):addClass( 't-chip' ):wikitext( value ):done()
		end
	end

	local missing = {}
	if no_opening_date( row ) then table.insert( missing, 'opening date' ) end
	if row.measured == false then table.insert( missing, 'dimensions' ) end
	if not file then table.insert( missing, 'photograph' ) end
	if #missing > 0 then
		body:tag( 'div' ):addClass( 'cp-country__entry-missing' )
			:wikitext( 'No ' .. join_list( missing, 'or' ) .. ' recorded.' ):done()
	end

	return line
end

local function article_link( row )
	return '[[' .. row.page .. '|' .. row.display .. ']]'
end

local function edit_link( row, text )
	local title = mw.title.new( row.page )
	if not title then return article_link( row ) end
	return '<span class="plainlinks">[' .. title:fullUrl{ action = 'edit' }
		.. ' ' .. ( text or row.display ) .. ']</span>'
end

--- What is missing, as jobs. Derived from the rows, never listed by hand: each
--- one disappears the moment the article is fixed.
local function sparse_gaps( groups, files )
	local gaps = {}
	local listed, cites, citeOrder = {}, {}, {}
	local noPhoto, noDate, noSize = {}, {}, {}

	for _, group in ipairs( groups ) do
		if group.kind == 'park' then
			for _, row in ipairs( group.rows ) do listed[ row.page ] = true end
		end
	end

	for _, group in ipairs( groups ) do
		for _, row in ipairs( group.rows ) do
			if not files[ row.page ] then table.insert( noPhoto, row ) end
			if no_opening_date( row ) then table.insert( noDate, row ) end
			if row.measured == false then table.insert( noSize, row ) end

			-- A wikilinked park only. Bare text is too often a placeholder to
			-- send someone off to write an article about.
			local park = not row.travelling and cargoUtils.extractLinkTarget( row.park )
			-- As MediaWiki writes the title, so [[Foo_Bar]] and [[foo Bar]] are one park.
			local parkTitle = park and mw.title.new( park )
			park = parkTitle and parkTitle.prefixedText or park
			if park and not listed[ park ] then
				if not cites[ park ] then
					cites[ park ] = {}
					table.insert( citeOrder, park )
				end
				table.insert( cites[ park ], article_link( row ) )
			end
		end
	end

	-- An existence check is an expensive lookup, but a page this small cites a
	-- handful of parks at most, and one listed above has an article already.
	for _, park in ipairs( citeOrder ) do
		local title = mw.title.new( park )
		if title and not title.exists then
			table.insert( gaps, {
				what = park .. ' has no article',
				why = 'Linked by ' .. join_list( cites[ park ] ) .. ', but not written yet.',
				action = '[[Coasterpedia:Article Creator|Create it]]',
			} )
		end
	end

	local function add( rows, missing, why, nameLink, action )
		if #rows == 0 then return end
		if #rows == 1 then
			table.insert( gaps, {
				what = rows[ 1 ].display .. ' has no ' .. missing,
				why = why,
				action = action( rows[ 1 ] ),
			} )
			return
		end
		local names = {}
		for _, row in ipairs( rows ) do table.insert( names, nameLink( row ) ) end
		table.insert( gaps, {
			what = lang:ucfirst( number_word( #rows ) ) .. ' articles have no ' .. missing,
			why = join_list( names ) .. '. ' .. why,
		} )
	end

	add( noPhoto, 'photograph', 'Any photo would appear here and on its article.',
		article_link, function() return '[[Coasterpedia:Image Wizard|Upload one]]' end )
	add( noDate, 'opening date', 'A year alone is enough. Dates show as precisely as they were given.',
		edit_link, function( row ) return edit_link( row, 'Edit the article' ) end )
	add( noSize, 'dimensions', 'Records on this page need two attractions with the same measurement to compare.',
		edit_link, function( row ) return edit_link( row, 'Edit the article' ) end )

	return gaps
end

local function gaps_html( gaps )
	local wrap = mw.html.create( 'div' ):addClass( 'cp-country__gaps' )
	-- The jobs are boxed; the invitation beneath them is not one of them. No
	-- jobs, no empty box.
	local list = #gaps > 0 and wrap:tag( 'div' ):addClass( 'cp-country__gap-list' ) or nil
	for _, gap in ipairs( gaps ) do
		local line = list:tag( 'div' ):addClass( 'cp-country__gap' )
		local text = line:tag( 'div' )
		text:tag( 'div' ):addClass( 'cp-country__gap-what' ):wikitext( gap.what ):done()
		text:tag( 'div' ):addClass( 'cp-country__gap-why' ):wikitext( gap.why ):done()
		line:tag( 'div' ):addClass( 'cp-country__gap-action' )
			:wikitext( gap.action and ( gap.action .. ' →' ) or '' ):done()
	end
	wrap:tag( 'div' ):addClass( 'cp-country__aside' ):wikitext(
		'Know of something else here? Write it with the [[Coasterpedia:Article Creator|article creator]]'
		.. ' and it will appear on this page.'
	):done()
	return tostring( wrap )
end

--- The sparse body: intro, map, the entries by type, manufacturers, then the
--- jobs. No counts strip, records, opening-soon or parks grid -- each of those
--- would restate a list this short.
local function render_sparse( frame, args, scope, counts, out )
	out:wikitext( sparse_intro( args, counts ) )

	local groups = relabel( args, Roster.forScope( scope ) )
	if #groups > 0 and not is_ships( args ) then
		out:wikitext( p.map_section( frame ) )
	end

	local lookups = {}
	for _, group in ipairs( groups ) do
		for _, row in ipairs( group.rows ) do
			row.kind = group.kind
			row.display = cargoUtils.cleanName( row.name ) or row.page
			row.travelling = travelling_label( row, args )
			table.insert( lookups, { page = row.page, image = row.image, kind = group.kind } )
		end
	end
	local files = LeadImage.forRows( lookups, { rescue = true } )

	for _, group in ipairs( groups ) do
		local list = mw.html.create( 'div' ):addClass( 'cp-country__roster' )
		for _, row in ipairs( group.rows ) do
			list:node( roster_row( row, files[ row.page ], args ) )
		end
		out:newline()
		out:wikitext( '==' .. group.plural .. '==' ):newline()
		out:wikitext( tostring( list ) ):newline()
	end

	local makers = p.manufacturers_section( frame )
	if makers ~= '' then
		out:newline()
		out:wikitext( '==Manufacturers==' ):newline()
		out:wikitext( makers ):newline()
	end

	out:newline()
	out:wikitext( '==Help fill this in==' ):newline()
	out:wikitext( gaps_html( sparse_gaps( groups, files ) ) ):newline()
end

--------------------------------------------------------------------------------
-- Place index: the countries page, and the USA's states
--------------------------------------------------------------------------------

--- A State value's page, where the value is not already its title: Georgia
--- the country has the plain one.
local STATE_PAGES = { Georgia = 'Georgia (state)' }

--- Display names for the Country values stored abbreviated. The value stays
--- the link target, because it is the country page's title.
local COUNTRY_NAMES = {
	USA = 'United States', UK = 'United Kingdom', UAE = 'United Arab Emirates', Ship = 'Cruise ships',
}

local INDEX_TABLES = { 'Roller_Coasters', 'Rides', 'Water_Slides', 'Amusement_Parks' }

--- Park green is a header swatch beside its own word here, never the only
--- thing telling one column from another (DR-001, 2026-09-12).
local INDEX_COLUMNS = {
	{ kind = 'coaster', label = 'Coasters' },
	{ kind = 'ride',    label = 'Rides' },
	{ kind = 'slide',   label = 'Slides' },
	{ kind = 'park',    label = 'Parks' },
}

--- One row per place, with what Coasterpedia holds there by type. Every status
--- counts, as on the counts strip: a place's page lists its defunct rides too.
--- `flagFor`, optional, names each row's flag file; the states index has none.
local function index_rows( scope, column, pageFor, nameFor, flagFor )
	local out = {}
	for _, row in ipairs( ValueTally.forScope( scope, column, { tables = INDEX_TABLES } ) ) do
		table.insert( out, {
			page = pageFor( row.value ), name = nameFor( row.value ),
			flag = flagFor and flagFor( row.value ) or nil,
			total = row.total, counts = row.counts,
		} )
	end
	return out
end

local function state_rows( args )
	return index_rows( Scope.new{ country = args.Country }, 'State',
		function( value ) return STATE_PAGES[ value ] or value end,
		function( value ) return value end,
		-- Named after the state's page, as its indicator is: Georgia (state).svg.
		function( value )
			return value ~= '' and ( ( STATE_PAGES[ value ] or value ) .. '.svg' ) or nil
		end )
end

--- One column of the index. Each carries its own header row, so a column read
--- alone -- or stacked on a phone -- still says what the numbers are.
local function index_column( rows, from, to, nameLabel )
	local col = mw.html.create( 'div' ):addClass( 'cp-country__index-col' )
	local head = col:tag( 'div' ):addClass( 'cp-country__place cp-country__place--head' )
	head:tag( 'span' ):attr( 'data-sort', 'name' ):wikitext( nameLabel ):done()
	for _, def in ipairs( INDEX_COLUMNS ) do
		local cell = head:tag( 'span' ):attr( 'data-sort', def.kind )
		cell:tag( 'span' ):addClass( 'cp-country__swatch' )
			:cssText( 'background:' .. TYPE_COLOURS[ def.kind ] ):done()
		cell:wikitext( def.label )
	end

	for i = from, to do
		local row = rows[ i ]
		local line = col:tag( 'div' ):addClass( 'cp-country__place' )
		if row.continent then
			line:attr( 'data-continent', row.continent )
		end
		local name = line:tag( 'span' ):addClass( 'cp-country__place-name' )
		-- A fixed box before the name, so every name starts at the same x. Not
		-- existence-checked: that is an expensive call, and 125 of them is over
		-- the page's limit. Every Country and USA State value had a flag file
		-- in Sept 2026.
		-- Unlinked and alt-less: the name beside it is the link and the label.
		if row.flag then
			name:tag( 'span' ):addClass( 'cp-country__place-flag' )
				:wikitext( '[[File:' .. row.flag .. '|20x14px|link=|alt=]]' ):done()
		end
		name:wikitext( '[[' .. row.page .. '|' .. row.name .. ']]' ):done()
		for _, def in ipairs( INDEX_COLUMNS ) do
			local n = row.counts[ def.kind ] or 0
			-- What a header sorts by: the cell's text is formatted, or a dash.
			line:attr( 'data-' .. def.kind, tostring( n ) )
			local cell = line:tag( 'span' ):addClass( 'cp-country__num' )
			if n > 0 then
				cell:wikitext( lang:formatNum( n ) )
			else
				cell:addClass( 'cp-country__num--none' ):wikitext( '—' )
			end
		end
	end
	return col
end

local function index_list( rows, nameLabel )
	local wrap = mw.html.create( 'div' ):addClass( 'cp-country__index' )
	local half = math.ceil( #rows / 2 )
	wrap:node( index_column( rows, 1, half, nameLabel ) )
	if #rows > half then
		wrap:node( index_column( rows, half + 1, #rows, nameLabel ) )
	end
	return tostring( wrap )
end

--- Gadget:PlaceFilter loads on its members only. It fills the countries
--- index's filter bar and makes every index's headers sort.
local FILTER_CATEGORY = 'Pages with a place filter'

--- Numbers, not bars: this is for finding a place, then seeing how much is
--- there. Rendered A–Z; the headers re-sort it, so there are no A–Z and By
--- size panels. `first`, optional, is `{ label, render }`: a grouped panel
--- ahead of the plain list, and so the default, its control in the section
--- head's slot.
local function index_html( rows, nameLabel, first )
	if #rows == 0 then return '' end
	local byName = {}
	for i, row in ipairs( rows ) do byName[ i ] = row end
	table.sort( byName, function( a, b ) return a.name < b.name end )
	local body
	if first then
		body = Segmented.render( {
			{ label = first.label, content = first.render( byName ) },
			{ label = 'One list', content = index_list( byName, nameLabel ) },
		}, { label = 'Arrangement', slot = true } )
	else
		body = index_list( byName, nameLabel )
	end
	return body .. '[[Category:' .. FILTER_CATEGORY .. ']]'
end

--- A row's group on the countries index. A country in two continents counts
--- once, under Continents.primaryOf, so the groups add up to the intro's
--- total. Ships are in no continent; a value no list holds goes under
--- Elsewhere rather than off the page.
local function continent_of( row )
	if row.page == 'Ship' then return 'sea' end
	return Continents.primaryOf( row.page ) or 'elsewhere'
end

--- Continents largest first, by everything held there, as the By size panel
--- ranks countries. Ships and Elsewhere follow, whatever their size: neither
--- is a continent.
local function continent_groups( rows )
	local byKey, continents = {}, {}
	for _, continent in ipairs( Continents.all() ) do
		byKey[ continent.key ] = { key = continent.key, label = continent.label, counted = true, rows = {}, total = 0 }
		table.insert( continents, byKey[ continent.key ] )
	end
	local tail = {
		{ key = 'sea', label = 'At sea', counted = false, rows = {}, total = 0 },
		{ key = 'elsewhere', label = 'Elsewhere', counted = true, rows = {}, total = 0 },
	}
	for _, group in ipairs( tail ) do byKey[ group.key ] = group end

	for _, row in ipairs( rows ) do
		local group = byKey[ row.continent ]
		table.insert( group.rows, row )
		group.total = group.total + row.total
	end
	table.sort( continents, function( a, b )
		if a.total ~= b.total then return a.total > b.total end
		return a.label < b.label
	end )

	local out = {}
	for _, list in ipairs{ continents, tail } do
		for _, group in ipairs( list ) do
			if #group.rows > 0 then table.insert( out, group ) end
		end
	end
	return out
end

--- A heading and the usual two-column index per group. The heading is a
--- role=heading div, as Segmented's labels are: a real one would join the
--- contents and point into a panel that may be hidden. The label has its own
--- span because Gadget:PlaceFilter names its facets from it.
local function continents_html( rows )
	local list = mw.html.create( 'div' ):addClass( 'cp-country__groups' )
	for _, group in ipairs( continent_groups( rows ) ) do
		local wrap = list:tag( 'div' ):addClass( 'cp-country__group' )
			:attr( 'data-continent', group.key )
		local head = wrap:tag( 'div' ):addClass( 'cp-country__group-head' )
			:attr( 'role', 'heading' ):attr( 'aria-level', '4' )
		head:tag( 'span' ):addClass( 'cp-country__group-label' ):wikitext( group.label )
		if group.counted then
			local n = #group.rows
			head:tag( 'span' ):addClass( 'cp-country__group-count' )
				:wikitext( lang:formatNum( n ) .. ( n == 1 and ' country' or ' countries' ) )
		end
		wrap:wikitext( index_list( group.rows, 'Country' ) )
	end
	return tostring( list )
end

--- The search box and continent facets, empty: the sanitiser strips <input>
--- and <button>, so Gadget:PlaceFilter builds them here. The switcher's slot
--- shares the row. Without JS the bar stays empty and the page is the full
--- index.
local function filter_bar()
	local bar = mw.html.create( 'div' ):addClass( 'cp-placefilter' )
		:attr( 'data-placeholder', 'Find a country' )
	bar:tag( 'div' ):addClass( 'cp-placefilter__row' )
		:tag( 'div' ):addClass( 'cp-placefilter__search' ):done()
		:wikitext( Segmented.slot() )
	return tostring( bar )
end

function p.states_section( frame )
	return index_html( state_rows( getArgs( frame ) ), 'State' )
end

--- How many countries head the countries index as cards.
local LEADERS = 8

local function attractions_in( row )
	return ( row.counts.coaster or 0 ) + ( row.counts.ride or 0 ) + ( row.counts.slide or 0 )
end

--- The countries index's head: where Coasterpedia is deepest, before the full
--- list. Ranked by the number each card leads with -- attractions, not the By
--- size panel's total -- so no card shows a smaller number than the one after
--- it. Parks are the detail line. Framed as the country pages' count tiles are.
--- '' when there are not more countries than cards: the cards would be the list.
local function leaders_html( rows )
	local ranked, all = {}, 0
	for _, row in ipairs( rows ) do
		local n = attractions_in( row )
		all = all + n
		if row.page ~= 'Ship' then
			table.insert( ranked, { row = row, n = n } )
		end
	end
	if #ranked <= LEADERS or all == 0 then return '' end
	table.sort( ranked, function( a, b )
		if a.n ~= b.n then return a.n > b.n end
		return a.row.name < b.row.name
	end )

	local held = 0
	for i = 1, LEADERS do held = held + ranked[ i ].n end
	local out = mw.html.create( 'div' ):addClass( 'cp-country__leaders-wrap' )
	out:tag( 'p' ):addClass( 'cp-country__intro' ):wikitext(
		lang:ucfirst( number_word( LEADERS ) ) .. ' countries hold '
		.. math.floor( held / all * 100 + 0.5 ) .. '% of the attractions.' )

	local grid = out:tag( 'div' ):addClass( 'cp-country__leaders' )
	for i = 1, LEADERS do
		local row, n = ranked[ i ].row, ranked[ i ].n
		local card = grid:tag( 'div' ):addClass( 'cp-country__leader' )
		local name = card:tag( 'div' ):addClass( 'cp-country__leader-name' )
		if row.flag then
			name:tag( 'span' ):addClass( 'cp-country__leader-flag' )
				:wikitext( '[[File:' .. row.flag .. '|32x22px|link=|alt=]]' ):done()
		end
		name:wikitext( '[[' .. row.page .. '|' .. row.name .. ']]' )
		local count = card:tag( 'div' ):addClass( 'cp-country__leader-count' )
		count:tag( 'span' ):addClass( 'cp-country__tile-n' ):wikitext( lang:formatNum( n ) )
		count:tag( 'span' ):addClass( 'cp-country__tile-label' )
			:wikitext( n == 1 and 'attraction' or 'attractions' )
		local parks = row.counts.park or 0
		if parks > 0 then
			card:tag( 'div' ):addClass( 'cp-country__leader-detail' )
				:wikitext( 'and ' .. lang:formatNum( parks ) .. ( parks == 1 and ' park' or ' parks' ) )
		end
	end
	return tostring( out )
end

--- Where every count on a country page and the countries index comes from,
--- and what to edit instead, since the header no longer offers Edit.
local SOURCE_LINE = 'Counted from attraction and park articles. Edit one to change a number.'

--- Gadget:AtlasMap's element: it fetches countries, then parks for the view,
--- and attractions only once zoomed in, so the page holds an empty div.
--- @param bounds string|nil "s,w,n,e" to open on; nil for the world
local function atlas_map( bounds )
	-- Not cp-country__map: this map has its filters above it and frames itself
	local wrap = mw.html.create( 'div' ):addClass( 'cp-country__atlas' )
	if not bounds then wrap:addClass( 'cp-country__atlas--world' ) end
	local mount = wrap:tag( 'div' ):addClass( 'cpAtlasMap' ):attr( 'data-status', 'operating' )
	if bounds then mount:attr( 'data-bounds', bounds ) end
	return tostring( wrap )
end

--- What a circle counts, because the cards above it count every attraction,
--- closed ones included.
local MAP_LINE = 'Each circle is a country, sized by its operating attractions that have coordinates. '
	.. 'Select one to open its page, or zoom in to see parks and then single attractions.'

--- Every country, for the main page to link to instead of Category:Countries.
--- Coasterpedia:Map redirects to the Map section, so keep that heading.
--- {{#invoke:CountryPage|countries_page}}
function p.countries_page( frame )
	local rows = index_rows( Scope.new(), 'Country',
		function( value ) return lang:ucfirst( value ) end,
		function( value )
			local page = lang:ucfirst( value )
			return COUNTRY_NAMES[ page ] or page
		end,
		-- The country page's own flag, as its indicator uses: Ship.svg included.
		function( value )
			return value ~= '' and ( lang:ucfirst( value ) .. '.svg' ) or nil
		end )

	local countries = 0
	for _, row in ipairs( rows ) do
		row.continent = continent_of( row )
		if row.page ~= 'Ship' then countries = countries + 1 end
	end

	-- cp-module-page: a module writes this page, so Common.css gives it a
	-- Special-page header and no page footer (CLAUDE.md, "The page's chrome
	-- follows who writes it").
	local out = mw.html.create( 'div' ):addClass( 'cp-country cp-module-page' )
	out:wikitext( frame:extensionTag{ name = 'templatestyles',
		args = { src = 'Module:CountryPage/styles.css' } } )
	out:tag( 'p' ):wikitext( SOURCE_LINE )
	local leaders = leaders_html( rows )
	if leaders ~= '' then out:wikitext( leaders ) end
	out:wikitext( '\n==Map==\n' )
	out:tag( 'p' ):addClass( 'cp-country__intro' ):wikitext( MAP_LINE )
	out:wikitext( atlas_map() )
	out:wikitext( '\n==All countries==\n' )
	out:wikitext( filter_bar() )
	out:wikitext( index_html( rows, 'Country',
		{ label = 'By continent', render = continents_html } ) )
	return tostring( out )
end

--- The USA's map is the world map opened on the lower 48, not the country map:
--- 4,281 points is more than a page should carry. Alaska and Hawaii are a pan
--- away.
local USA_BOUNDS = '24.4,-124.8,49.4,-66.9'

--- The way back up, above everything as on a ranking page: a state to the USA,
--- every other place to the countries index.
local function back_link( args )
	local page, label = 'Coasterpedia:Countries', 'All countries'
	if args.State then
		page, label = args.Country, COUNTRY_NAMES[ args.Country ] or args.Country
	end
	return tostring( mw.html.create( 'div' ):addClass( 'cp-country__back' )
		:wikitext( '← [[' .. page .. '|' .. label .. ']]' ) )
end

--- The page body, as Template:Country Page calls it.
function p.render_page_v2( frame )
	local args = getArgs( frame )
	set_short_description( frame, args )

	-- cp-module-page: a module writes this page, so Common.css gives it a
	-- Special-page header and no page footer (CLAUDE.md, "The page's chrome
	-- follows who writes it").
	local out = mw.html.create( 'div' ):addClass( 'cp-country cp-module-page' )
	out:wikitext( frame:extensionTag{ name = 'templatestyles',
		args = { src = 'Module:CountryPage/styles.css' } } )
	out:wikitext( back_link( args ) )
	out:tag( 'p' ):wikitext( SOURCE_LINE )
	-- The flag the infobox used to lead with, as a page indicator beside the
	-- title. Same choice of file: the state's own on a state page.
	local flag = args.State or args.Country
	if args.State == 'Georgia' then flag = 'Georgia (state)' end
	out:wikitext( frame:extensionTag{ name = 'indicator', args = { name = 'flag' },
		content = '[[File:' .. flag .. '.svg|32px|link=|alt=]]' } )
	-- No infobox. Its four operating/defunct rows are what the counts strip
	-- says, and its map is now a section of its own -- so keeping it would put
	-- every number on the page twice.
	-- Counted once: the tiles and the parks band both read it.
	local scope = scope_from_args( args )
	local counts = relabel( args, Counts.forScope( scope ) )

	if attraction_total( counts ) < SPARSE_BELOW then
		render_sparse( frame, args, scope, counts, out )
		return tostring( out )
	end

	-- Heading syntax is only a heading at the start of a line, and each of
	-- these follows a block of HTML, so the newline before is load-bearing.
	local function section( title, body, aside )
		if body == '' then return end
		out:newline()
		out:wikitext( section_head( title, aside ) ):newline()
		out:wikitext( body ):newline()
	end

	if args.Country == 'USA' and not args.State then
		local states = state_rows( args )
		out:wikitext( counts_html( args, counts ) )
		out:wikitext( atlas_map( USA_BOUNDS ) )
		section( 'States and territories', index_html( states, 'State' ) )
		section( 'National records', records_html( frame, args, scope ) )
		section( 'Opening soon', p.upcoming_section( frame ) )
		section( 'Manufacturers', p.manufacturers_section( frame ) )
		section( 'Traveling', p.travelling_section( frame ) )
		return tostring( out )
	end

	out:wikitext( counts_html( args, counts ) )
	-- A ship has no fixed place to pin, and none of them records coordinates.
	if not is_ships( args ) then
		out:wikitext( p.map_section( frame ) )
	end

	section( 'Records', records_html( frame, args, scope ) )
	section( 'Opening soon', p.upcoming_section( frame ) )
	local parks, more = parks_html( frame, args, scope, counts )
	section( is_ships( args ) and 'Biggest ships' or 'Biggest parks', parks, more )
	section( 'Manufacturers', p.manufacturers_section( frame ) )
	section( 'Travelling', p.travelling_section( frame ) )

	return tostring( out )
end

return p
