--[[
	Module:RankingsPortal

	The rankings portal: every record, each stating who holds it and what the
	figure is, rather than linking to the page that would say.

	Three tiers, so the page can be scanned for the record a reader wants:

	  * a hero, when one attraction holds several of a group's records;
	  * cards for the rest of the group's plain records -- the headline ones;
	  * a row each for everything else, grouped under the set it names, with
	    a fixed thumbnail column so the record names line up down the list;

	and one line of links for the records the portal cannot compute. Every
	record name is the link to its ranking, in all three tiers.

		{{#invoke:RankingsPortal|portal}}
		{{#invoke:RankingsPortal|portal|region=europe}}

	A renderer, and only a renderer. It builds a Module:Scope, asks
	Module:Records and Module:LeadImage, and draws the result -- it runs no
	Cargo query of its own. Which records exist, what they are called and where
	their pages are is Module:RankingsRegistry's; which countries are in Europe
	is Module:Continents'. See design-system/DR-004-scoped-aggregates.md §4.

	UNITS ARE Module:RankingsFormat's, never markup written here. A card writes
	Format.measurement, which is the infobox's number-and-unit pair: the figure
	at size and the unit receded beside it, and Gadget:UnitSelect rewriting the
	two spans in place so a switch keeps that. The conversion templates emit one
	text node, which the gadget replaces whole -- a card styled for a big number
	would lose it on the first switch.

	Which system the figures are in is Format.system's, from the scope. Every
	continent contains a country that is not the United States, so the portal is
	metric today whichever region it is drawn for; a column mixing feet and
	metres cannot be read down either way.
]]

require('strict')

local checkType = require('libraryUtil').checkType

local Registry = require('Module:RankingsRegistry')
local Records = require('Module:Records')
local Scope = require('Module:Scope')
local LeadImage = require('Module:LeadImage')
local Continents = require('Module:Continents')
local Format = require('Module:RankingsFormat')

local p = {}

--- Groups in the order the portal shows them, with the word each section puts
--- beside its type mark. The mark is a fill and the word is always next to it,
--- which is what lets the park's green accent be used at all: nothing here is
--- told apart by colour.
---
--- `cards` says whether the group's plain records are cards or rows. A card
--- earns its photograph by being a record readers come for; the coaster
--- headlines are, and the three slide records read as well as a short list --
--- none of their holders has a photo yet, so as cards they were three grey
--- placeholders. Declared rather than measured from the photos, so the layout
--- does not change shape when someone uploads one.
---
--- `noun` names a shelf whose presets state none of their own.
local GROUPS = {
	{ key = 'coaster', label = 'Roller coasters', table = 'Roller_Coasters', cards = true,
	  noun = { one = 'roller coaster', many = 'roller coasters' } },
	{ key = 'slide',   label = 'Water slides',    table = 'Water_Slides', cards = false,
	  noun = { one = 'water slide', many = 'water slides' } },
	{ key = 'ride',    label = 'Rides',           table = 'Rides', cards = false,
	  noun = { one = 'ride', many = 'rides' } },
	{ key = 'park',    label = 'Amusement parks', table = 'Amusement_Parks', cards = false,
	  noun = { one = 'amusement park', many = 'amusement parks' } },
}

--- The shelf for presets that share their cut with no other: inverting,
--- duelling, alpine, powered. Each is a kind of coaster, and one row apiece
--- under a heading of its own would be a heading per row.
local LONE_SHELF = 'By type'

--- Tied holders a card names, as Module:CountryPage's MAX_JOINT. Rows asked of
--- each measure are one more, so a fourth tie shows as "and others" rather
--- than not at all. South America's most inversions is Desafío, Firewhip and
--- Raptor at five each; with two rows the portal named the first two.
local MAX_JOINT = 3
local HOLDER_ROWS = MAX_JOINT + 1

--- How many records one attraction must hold before it gets the hero instead
--- of a card each.
---
--- Falcon's Flight holds four at once -- tallest, fastest, longest and biggest
--- drop -- and the live portal's answer to that is the same photograph four
--- times, which hides the interesting fact rather than stating it. Two would
--- fire too often to mean anything; three is the point at which "this one ride
--- holds several" is the story.
local HERO_MIN = 3


--------------------------------------------------------------------------------
-- Formatting
--------------------------------------------------------------------------------


--- Where the holder is: the park as the article entered it, which is usually a
--- wikilink already, then the country.
---
--- Country rather than Location, for the reason Module:Records gives: Location
--- is free text at whatever grain the author chose, so "Sandusky" sits beside
--- "Xinjian, Nanchang, Jiangxi, China" and neither tells a reader which country
--- they are looking at. The park alone does not either -- a card that says
--- "Six Flags Qiddiya City" and nothing else is asking the reader to already
--- know where that is.
---
--- @param entry table
--- @return string
local function metaLine(entry)
	local parts = {}
	if entry.park and entry.park ~= '' then table.insert(parts, entry.park) end
	if entry.country and entry.country ~= '' then table.insert(parts, entry.country) end
	return table.concat(parts, ' · ')
end

--------------------------------------------------------------------------------
-- Scope
--------------------------------------------------------------------------------

--- The region this portal is about, set once per invocation by p.portal. A
--- card links the ranking for the same scope it states the holder of, and a
--- record whose set is empty there is left out.
local linkRegion = nil

--- The scope a portal is drawn for.
---
--- A continent is not a column, so it is asked for as its set of Country
--- values -- with the continent's own name passed as the label, or Scope
--- recites all forty-nine of them.
---
--- @param regionKey string|nil
--- @return table scope, table|nil region, table dimensions
local function scopeFor(regionKey)
	if not regionKey or regionKey == '' then return Scope.new{}, nil, {} end

	local region = Continents.get(regionKey)
	if not region then return Scope.new{}, nil, {} end

	local dimensions = {
		country = Continents.countriesIn(regionKey, { primaryOnly = true }),
		label = region.label,
	}
	return Scope.new(dimensions), region, dimensions
end

--- Worldwide plus every continent.
---
--- Rendered whether or not the regional portals exist yet, which is the one
--- place this differs from a ranking page's qualifier bars. Those are secondary
--- and hide themselves when there is nothing to switch between; this is the
--- portal's primary navigation, and a row of dashed red links is a list of the
--- pages that still need writing rather than a control that has failed.
---
--- @param regionKey string|nil
--- @return string
local function regionNav(regionKey)
	local root = mw.html.create('div'):addClass('t-pagenav cp-rank__nav')
	root:tag('span'):addClass('t-pagenav__label'):wikitext('Region')
	local list = root:tag('span'):addClass('t-pagenav__list')
		:attr('role', 'group'):attr('aria-label', 'Region')

	local options = { { label = 'Worldwide', page = Registry.titleFor(Registry.PORTAL_PAGE), key = nil } }
	for _, region in ipairs(Continents.all()) do
		table.insert(options, {
			label = region.label,
			page = Registry.portalPageFor(region.key),
			key = region.key,
		})
	end

	for _, option in ipairs(options) do
		if option.key == regionKey then
			list:tag('span'):addClass('t-pagenav__opt t-pagenav__opt--current')
				:attr('aria-current', 'page'):wikitext(option.label)
				:tag('span'):addClass('t-visually-hidden'):wikitext(' (current page)')
		else
			list:tag('span'):addClass('t-pagenav__opt')
				:wikitext(string.format('[[%s|%s]]', option.page, option.label))
		end
	end
	return tostring(root)
end

--------------------------------------------------------------------------------
-- Gathering
--------------------------------------------------------------------------------

--- The holder of a record, with the rows level with it hung on it as `joint`
--- (up to MAX_JOINT holders in all), and `jointMore` when a further row ties
--- too.
--- @param result table|nil  a Records result
--- @return table|nil
local function holderOf(result)
	local entries = result and result.entries or {}
	local first = entries[1]
	if not first then return nil end
	local joint = {}
	for i = 2, #entries do
		local entry = entries[i]
		if not (entry.value and entry.value == first.value) then break end
		if #joint + 1 < MAX_JOINT then
			table.insert(joint, entry)
		else
			first.jointMore = true
		end
	end
	if #joint > 0 then first.joint = joint end
	return first
end

--- The holder of a preset: the parent record's measure, asked with the
--- qualifier the preset fixes.
---
--- The registry owns the translation -- `qualify = { material = 'wooden' }`
--- becomes Scope's `material` dimension set to 'Wooden' -- so nothing here
--- knows which column anything lives in.
---
--- @param record table	 the preset
--- @param scope table	 the portal's scope, for its dimensions
--- @param dimensions table  the same, as the table Scope.new took
--- @return table|nil  a Records result, or nil when nothing qualifies
local function presetResult(record, scope, dimensions)
	local parent, qualification = Registry.resolve(record.key)
	if not parent or parent.source ~= 'measure' then return nil end

	local args, options, measureKey = {}, {}, parent.measure
	for key, value in pairs(dimensions) do args[key] = value end
	for name, choice in pairs(qualification or {}) do
		local target, key, value = Registry.applyQualifier(name, choice)
		if target == 'scope' then
			args[key] = value
		elseif target == 'records' then
			options[key] = value
		elseif target == 'measure' then
			measureKey = value
		end
	end

	local results = Records.forScope(Scope.new(args), {
		table = parent.table,
		measures = { measureKey },
		includeExcluded = options.includeExcluded,
		lifecycle = options.lifecycle,
		limit = HOLDER_ROWS,
	})
	return results[1]
end

--- Every computed record in a group, as `{ record, entry }` pairs in registry
--- order.
---
--- One Records.forScope call per group rather than per record: it takes the
--- measure keys it should ask for, and asking for eight in one call is eight
--- queries either way but one round of lifecycle and status work.
---
--- A record whose measure returns nothing is kept with no entry. A scope
--- holding no coaster with a recorded g-force still has a g-force record; it
--- has no holder, and saying so is better than a grid that reflows per region.
---
--- @param group table
--- @param scope table
--- @return table[]
local function gather(group, scope, dimensions)
	-- A regional portal leaves out a record whose set is empty there -- no
	-- wooden coasters stand in Africa -- rather than drawing it with no holder.
	local records = {}
	for _, record in ipairs(Registry.group(group.key)) do
		if not (linkRegion and Registry.absentIn(record.key, linkRegion)) then
			table.insert(records, record)
		end
	end

	local wanted, byMeasure = {}, {}
	for _, record in ipairs(records) do
		if record.source == 'measure' and record.table == group.table
			and not record.handWritten then
			table.insert(wanted, record.measure)
			byMeasure[record.measure] = record
		end
	end

	-- The table's baseline, as a ranking page applies it: the coaster cards
	-- are roller coasters, not the longest alpine coaster as well.
	local groupScope = scope
	local baseline = Registry.baselineFor(group.table)
	if next(baseline) then
		local args = {}
		for key, value in pairs(dimensions) do args[key] = value end
		for name, choice in pairs(baseline) do
			local target, key, value = Registry.applyQualifier(name, choice)
			if target == 'scope' then args[key] = value end
		end
		groupScope = Scope.new(args)
	end

	local found = {}
	if #wanted > 0 then
		for _, result in ipairs(Records.forScope(groupScope, {
			table = group.table,
			measures = wanted,
			limit = HOLDER_ROWS,
		})) do
			found[result.key] = result
		end
	end

	local out = {}
	for _, record in ipairs(records) do
		local result = record.source == 'measure' and found[record.measure] or nil

		-- A preset is the same column with a qualifier fixed, and it needs a
		-- query of its own -- a different WHERE cannot ride along with the
		-- others. One extra query each, three on the whole portal today. The
		-- alternative is what this replaces: three cards reading "Nothing
		-- recorded yet" about records the wiki holds perfectly good data for.
		if record.source == 'preset' and not record.handWritten then
			result = presetResult(record, scope, dimensions)
		end

		table.insert(out, {
			record = record,
			entry = holderOf(result),
			unit = result and result.unit or nil,
		})
	end
	return out
end

--- The page holding HERO_MIN or more of a group's records, with those records.
---
--- The page holding the MOST of them, not the first one to reach the floor.
--- `order` is registry order, so taking the first past HERO_MIN would give the
--- hero to a coaster holding three because "tallest" is listed above "steepest
--- drop", and leave one holding five as five separate cards with the same
--- photograph -- which is the thing the hero exists to prevent. Registry order
--- still breaks a tie, so the answer is stable when two pages hold as many.
---
--- @param rows table[]
--- @return string|nil page, table[] rows held
local function findSweep(rows)
	local byPage, order = {}, {}
	for _, row in ipairs(rows) do
		-- A preset is a cut of a record, not a record of its own. Falcon's
		-- Flight being the tallest and the tallest including shuttles is one
		-- fact told twice, and counting both would hand the hero to a ride
		-- that holds a single record under three names.
		local page = row.record.source ~= 'preset' and row.entry and row.entry.page
		if page then
			if not byPage[page] then byPage[page] = {}; table.insert(order, page) end
			table.insert(byPage[page], row)
		end
	end

	local best, bestHeld = nil, nil
	for _, page in ipairs(order) do
		local held = byPage[page]
		if #held >= HERO_MIN and (not bestHeld or #held > #bestHeld) then
			best, bestHeld = page, held
		end
	end
	if best then return best, bestHeld end
	return nil, {}
end

--------------------------------------------------------------------------------
-- Rendering
--------------------------------------------------------------------------------

--- A photo box, or the placeholder that holds its space.
---
--- t-photo-placeholder is a primitive and lives in Common.css because a module
--- stylesheet cannot hold a URL. The box keeps its size either way: a card that
--- loses its picture must not move the cards beside it, and a row that loses
--- its thumbnail must not move the record names below it.
---
--- @param file string|nil  'File:…'
--- @param page string|nil
--- @param alt string
--- @param class string|nil  the box: 'cp-rank__photo' (default) or 'cp-rank__thumb'
--- @param size string|nil   the size the file is asked for
--- @return string
local function photo(file, page, alt, class, size)
	class = class or 'cp-rank__photo'
	if not file then
		return tostring(mw.html.create('div')
			:addClass(class):addClass(class .. '--empty'):addClass('t-photo-placeholder'))
	end

	local image = string.format('[[%s|link=%s|alt=%s|class=cp-rank__img|%s]]',
		file, page or '', alt, size or '300x300px')
	return tostring(mw.html.create('div'):addClass(class):wikitext(image))
end

--- A record's name as the link to its ranking, or plain text where it has no
--- page. The same link in all three tiers: the record name is always the way to
--- its ranking, so nothing on the page needs a separate "Full ranking" line.
--- On a regional portal, the regional ranking; a record not split by region
--- falls back to its worldwide page.
--- @param record table
--- @param label string|nil  in place of the record's own label
--- @return string
local function recordLink(record, label)
	label = label or record.label
	local page = linkRegion and Registry.pageFor(record.key, linkRegion)
		or Registry.pageFor(record.key)
	if not page then return label end
	return string.format('[[%s|%s]]', page, label)
end

--- The holder as a link, or every named holder of a tie. Past MAX_JOINT the
--- ranking has the rest, so "others" links it.
--- @param entry table
--- @param record table
--- @return string
local function holderLinks(entry, record)
	local function one(e) return string.format('[[%s|%s]]', e.page, e.name or e.page) end
	local names = { one(entry) }
	for _, e in ipairs(entry.joint or {}) do table.insert(names, one(e)) end
	if entry.jointMore then table.insert(names, recordLink(record, 'others')) end
	-- A duelling coaster's figure is one track's (Module:CoasterTracks).
	if #names == 1 then return entry.track and (names[1] .. ' (' .. entry.track .. ')') or names[1] end
	return table.concat(names, ', ', 1, #names - 1) .. ' and ' .. names[#names]
end

--- metaLine(), with each tied holder's place added when it is somewhere else.
--- @param entry table
--- @return string
local function placeOf(entry)
	local lines, seen = {}, {}
	local function add(e)
		local line = metaLine(e)
		if line ~= '' and not seen[line] then
			seen[line] = true
			table.insert(lines, line)
		end
	end
	add(entry)
	for _, e in ipairs(entry.joint or {}) do add(e) end
	return table.concat(lines, '; ')
end

--- One record card.
---
--- Four registers, so that four different kinds of thing do not read as one
--- paragraph of the same grey: the record is the WAY IN (a link at reading
--- size), the figure is the FACT (large, emphasized), the holder is a NAME (a
--- link at reading size) and the place is CONTEXT (small, subtle).
--- Module:CountryPage's record cards are built this way and these are the same
--- object.
---
--- The record name is the link to the ranking, at the holder's size and above
--- it. It used to sit at the label size, the smallest text on the card, under a
--- much larger link to the attraction, so the attraction is what got clicked;
--- at reading size and first in the stack it is the obvious way in.
---
--- @param row table
--- @param group table
--- @param images table<string, string>
--- @param system string  'metric' or 'imperial'
--- @return string
local function card(row, group, images, system)
	local record, entry = row.record, row.entry

	local root = mw.html.create('div')
		:addClass('cp-rank__card')
		:addClass('cp-rank__card--' .. group.key)

	root:wikitext(photo(entry and images[entry.page] or nil,
		entry and entry.page or nil, entry and entry.name or record.label))
	root:tag('div'):addClass('cp-rank__rule')

	local body = root:tag('div'):addClass('cp-rank__body')
	body:tag('div'):addClass('cp-rank__record'):wikitext(recordLink(record))

	if entry then
		body:tag('div'):addClass('cp-rank__value')
			:wikitext(Format.measurement(entry.value, row.unit, system, entry.display))
		body:tag('div'):addClass('cp-rank__holder'):wikitext(holderLinks(entry, record))
		body:tag('div'):addClass('cp-rank__meta'):wikitext(placeOf(entry))
	else
		body:tag('div'):addClass('cp-rank__value cp-rank__value--absent'):wikitext('—')
		body:tag('div'):addClass('cp-rank__absent')
			:wikitext('No figure recorded yet. Add one to an infobox and it will show here.')
	end

	return tostring(root)
end

--- One list row: thumbnail, record, figure, holder, place.
---
--- The thumbnail column is fixed and always drawn, the placeholder standing in
--- where there is no photo, so the record names start at one edge down the
--- whole list. A column that came and went would move every field beside it.
---
--- @param row table
--- @param label string|nil  the record's name on this shelf
--- @param images table<string, string>
--- @param system string
--- @return string
local function listRow(row, label, images, system)
	local entry = row.entry
	local root = mw.html.create('div'):addClass('cp-rank__row')

	root:wikitext(photo(images[entry.page], entry.page, entry.name or entry.page,
		'cp-rank__thumb', 'x96px'))
	root:tag('div'):addClass('cp-rank__row-record'):wikitext(recordLink(row.record, label))
	root:tag('div'):addClass('cp-rank__row-value')
		:wikitext(Format.measurement(entry.value, row.unit, system, entry.display))

	-- Cells of the row, not a box round the two: the phone layout re-places
	-- them by line number, which needs them to be the grid's own children.
	root:tag('div'):addClass('cp-rank__row-holder'):wikitext(holderLinks(entry, row.record))
	root:tag('div'):addClass('cp-rank__row-meta'):wikitext(placeOf(entry))

	return tostring(root)
end

--- A shelf: an optional heading and its rows. Rows with no holder are left
--- out -- a list just gets shorter, where a card grid would ripple -- and a
--- shelf left with none is not drawn at all.
--- @param parent table  mw.html
--- @param title string|nil
--- @param items table[]  `{ row, label }`
--- @param images table<string, string>
--- @param system string
--- @return boolean  whether anything was drawn
local function shelf(parent, title, items, images, system)
	local drawn = {}
	for _, item in ipairs(items) do
		if item.row.entry then
			table.insert(drawn, listRow(item.row, item.label, images, system))
		end
	end
	if #drawn == 0 then return false end

	if title then parent:tag('div'):addClass('cp-rank__shelf-label'):wikitext(title) end
	parent:tag('div'):addClass('cp-rank__list'):wikitext(table.concat(drawn))
	return true
end

--- A preset's cut, written in a fixed order so presets that fix the same
--- qualifiers land on the same shelf.
--- @param record table
--- @return string
local function cutOf(record)
	local parts = {}
	for name, choice in pairs(record.qualify or {}) do
		table.insert(parts, name .. '=' .. tostring(choice))
	end
	table.sort(parts)
	return table.concat(parts, ',')
end

--- The group's presets as shelves, in registry order.
---
--- Presets sharing a cut get a shelf named for the set -- "Wooden roller
--- coasters" -- and each row there is named by the record it cuts, since the
--- heading already says wooden. A cut only one preset makes goes on a shared
--- LONE_SHELF under its own full name. Membership is the registry's, not the
--- data's, so a shelf does not move when a region has fewer holders.
---
--- @param presets table[]  rows whose record is a preset
--- @param group table
--- @return table[]  `{ title, items }`, the lone shelf last
local function shelvesFor(presets, group)
	local order, byCut = {}, {}
	for _, row in ipairs(presets) do
		local cut = cutOf(row.record)
		if not byCut[cut] then
			byCut[cut] = { rows = {}, qualify = row.record.qualify }
			table.insert(order, byCut[cut])
		end
		local bucket = byCut[cut]
		table.insert(bucket.rows, row)
		bucket.noun = bucket.noun or row.record.noun
	end

	local out, lone = {}, { title = LONE_SHELF, items = {} }
	local lang = mw.language.getContentLanguage()
	for _, bucket in ipairs(order) do
		if #bucket.rows > 1 then
			local noun = bucket.noun or Registry.nounFor(group.noun, bucket.qualify)
			local items = {}
			for _, row in ipairs(bucket.rows) do
				local parent = Registry.record(row.record.of)
				table.insert(items, { row = row, label = parent and parent.label or row.record.label })
			end
			table.insert(out, { title = lang:ucfirst(noun.many), items = items })
		else
			table.insert(lone.items, { row = bucket.rows[1] })
		end
	end
	if #lone.items > 0 then table.insert(out, lone) end
	return out
end

--- The hero: one attraction, its photograph once, and every record it holds.
--- Its records are rows of record and figure, the same shape as the list below,
--- each record name the link to its ranking.
--- @param page string
--- @param held table[]
--- @param group table
--- @param images table<string, string>
--- @param system string  'metric' or 'imperial'
--- @return string
local function hero(page, held, group, images, system)
	local first = held[1].entry
	local root = mw.html.create('div')
		:addClass('cp-rank__hero')
		:addClass('cp-rank__card--' .. group.key)

	root:tag('div'):addClass('cp-rank__rule')

	local inner = root:tag('div'):addClass('cp-rank__hero-inner')
	inner:wikitext(photo(images[page], page, first.name or page))

	local body = inner:tag('div'):addClass('cp-rank__hero-body')
	body:tag('div'):addClass('cp-rank__hero-name')
		:wikitext(string.format('[[%s|%s]]', page, first.name or page))
	body:tag('div'):addClass('cp-rank__meta'):wikitext(metaLine(first))
	body:tag('p'):addClass('cp-rank__hero-lede')
		:wikitext(string.format('Holds %d of the %s records at once.', #held, group.noun.one))

	local list = body:tag('div'):addClass('cp-rank__hero-list')
	for _, row in ipairs(held) do
		local line = list:tag('div'):addClass('cp-rank__hero-row')
		line:tag('div'):addClass('cp-rank__hero-record'):wikitext(recordLink(row.record))
		line:tag('div'):addClass('cp-rank__value')
			:wikitext(Format.measurement(row.entry.value, row.unit, system, row.entry.display))
	end

	return tostring(root)
end

--- One group: heading, hero, cards, shelves, and the records it cannot compute.
--- @param group table
--- @param scope table
--- @param system string  'metric' or 'imperial'
--- @param dimensions table  the scope's own args, for a preset's second query
--- @return string|nil  nil when the group has nothing to show
local function section(group, scope, system, dimensions)
	local rows = gather(group, scope, dimensions)
	if #rows == 0 then return nil end

	-- One LeadImage call for the whole group rather than one per card or row.
	local pages, kind = {}, group.key == 'park' and 'park' or 'attraction'
	for _, row in ipairs(rows) do
		if row.entry and row.entry.page then
			table.insert(pages, { page = row.entry.page, image = row.entry.image, kind = kind })
		end
	end
	local images = LeadImage.forRows(pages) or {}

	local sweepPage, held = findSweep(rows)
	local inSweep = {}
	for _, row in ipairs(held) do inSweep[row.record.key] = true end

	-- Sort every record into its tier. The hero has already told its own.
	local cards, plain, presets, also = {}, {}, {}, {}
	for _, row in ipairs(rows) do
		local source = row.record.source
		if inSweep[row.record.key] then
			-- in the hero
		elseif source == 'declared' or source == 'tally' or row.record.handWritten then
			-- Not computable from a column, or computable but its page is still
			-- written by hand: the ranking page is the holder's source and says
			-- so itself, so the portal names the page and no figure. A figure
			-- here could disagree with the page it links to.
			--
			-- On a regional portal, only a record with a page for that continent:
			-- a link to a worldwide-only ranking says nothing about Europe.
			if not linkRegion or Registry.pageFor(row.record.key, linkRegion) then
				table.insert(also, row.record)
			end
		elseif source == 'preset' then
			table.insert(presets, row)
		elseif group.cards then
			table.insert(cards, row)
		else
			table.insert(plain, { row = row })
		end
	end

	local root = mw.html.create('div'):addClass('cp-rank__section')
	local head = root:tag('div'):addClass('cp-rank__section-head')
	head:tag('span'):addClass('cp-rank__mark'):addClass('cp-rank__mark--' .. group.key)
	head:tag('span'):addClass('cp-rank__section-label'):wikitext(group.label)

	-- A regional scope can leave a group with nothing to say; then the group
	-- is left out rather than drawn as a heading over nothing.
	local drawn = false

	if sweepPage then
		root:wikitext(hero(sweepPage, held, group, images, system))
		drawn = true
	end

	if #cards > 0 then
		local grid = root:tag('div'):addClass('cp-rank__grid')
		for _, row in ipairs(cards) do grid:wikitext(card(row, group, images, system)) end
		drawn = true
	end

	if shelf(root, nil, plain, images, system) then drawn = true end
	for _, s in ipairs(shelvesFor(presets, group)) do
		if shelf(root, s.title, s.items, images, system) then drawn = true end
	end

	if #also > 0 then
		local links = {}
		for _, record in ipairs(also) do table.insert(links, recordLink(record)) end
		local line = root:tag('p'):addClass('cp-rank__also')
		line:tag('span'):addClass('cp-rank__also-label'):wikitext('Also ranked:')
		line:wikitext(' ' .. table.concat(links, ' · '))
		drawn = true
	end

	if not drawn then return nil end
	return tostring(root)
end

--------------------------------------------------------------------------------
-- Entry
--------------------------------------------------------------------------------

--- @param frame table  `region` optionally names a Module:Continents key;
---		   `units` forces 'metric' or 'imperial' against the scope's own answer.
--- @return string
function p.portal(frame)
	local args = frame.args or {}
	local regionKey = args.region ~= '' and args.region or nil
	local scope, region, dimensions = scopeFor(regionKey)
	linkRegion = region and regionKey or nil

	-- One decision for the whole portal, made where the site's unit policy
	-- lives. `units=` on the invocation overrides it, as it does on a ranking
	-- page; otherwise the scope's countries decide.
	local system = Format.system{
		units = args.units,
		country = region and Continents.countriesIn(regionKey, { primaryOnly = true }) or nil,
	}

	local styles = frame:extensionTag{
		name = 'templatestyles',
		args = { src = 'Module:RankingsPortal/styles.css' },
	}

	-- cp-module-page: a module writes this page, so Common.css gives it a
	-- Special-page header and no page footer (CLAUDE.md, "The page's chrome
	-- follows who writes it"). The feedback foot says what to edit.
	local root = mw.html.create('div'):addClass('cp-rank cp-module-page')
	if region then root:addClass('cp-rank--regional') end
	root:wikitext(regionNav(regionKey))

	local any = false
	for _, group in ipairs(GROUPS) do
		local rendered = section(group, scope, system, dimensions)
		if rendered then root:wikitext(rendered); any = true end
	end

	if not any then
		return styles .. tostring(mw.html.create('div')
			:addClass('cp-rank__empty cp-module-page')
			:wikitext('No records to show for ' .. scope:label() .. '.'))
	end

	root:tag('div'):addClass('cp-rank__feedback'):wikitext(Format.feedback{ create = Registry.CREATE_ANY })
	return styles .. tostring(root)
end

--- Exposed for the offline harness, which drives the pieces without a frame.
p._internal = {
	findSweep = findSweep,
	scopeFor = scopeFor,
	gather = gather,
	regionNav = regionNav,
	holderOf = holderOf,
	holderLinks = holderLinks,
	placeOf = placeOf,
	shelvesFor = shelvesFor,
	HERO_MIN = HERO_MIN,
}

return p
