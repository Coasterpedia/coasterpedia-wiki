--[[
	Module:RankingsTable

	One ranking page: the answer in a sentence, where the figures come from, a
	switcher, the table, and the record's history.

		{{#invoke:RankingsTable|ranking|record=coaster-height}}
		{{#invoke:RankingsTable|ranking|record=coaster-height|region=europe}}
		{{#invoke:RankingsTable|ranking|record=coaster-length|limit=25}}
		{{#invoke:RankingsTable|ranking|record=coaster-speed|material=wooden}}
		{{#invoke:RankingsTable|ranking|record=slide-height
		 |note-Emerald Blur = Height of the tower the slide starts from.}}

	A renderer. Module:RankingsRegistry says which records exist and where their
	pages are, Module:Continents says what is in Europe, Module:Records does the
	counting. Nothing here writes a Cargo query.

	SWITCHING IS NAVIGATION, NOT FILTERING. Every switcher here is a row of
	links to other articles, never a control that rewrites the table in place.
	That is a deliberate reversal of the first design: the regional pages out-
	earn their worldwide parents by two to six times, so a JS filter that folded
	seven URLs into one would delete the thing that earns. It also means the
	page needs no gadget and works with scripting off.

	It also decides what a "qualifier" is. A qualifier worth offering is worth
	its own page -- Longest wooden roller coasters is one line of wikitext under
	this module -- and one that is not worth a page was not worth a control.

	THREE TIERS, EACH COMPLETE ON ITS OWN. Roughly four in five readers arrive
	from a search engine, so the lead sentence must answer the question by
	itself; the table serves everyone; the history below costs the newcomer
	nothing. See the rankings canvas.
]]

require('strict')

local checkType = require('libraryUtil').checkType

local Registry = require('Module:RankingsRegistry')
local Records = require('Module:Records')
local Scope = require('Module:Scope')
local Status = require('Module:Status')
local Continents = require('Module:Continents')
local Format = require('Module:RankingsFormat')
local LeadImage = require('Module:LeadImage')
local Segmented = require('Module:Segmented')

local lang = mw.language.getContentLanguage()

local p = {}

--- Rows shown before the reader has to ask for more.
---
--- Ten matches how people search ("top 10 tallest roller coasters in the UK" is
--- one of Google's own suggested questions) and twenty-five gives the
--- enthusiast somewhere to go at no cost to anyone above the fold.
local DEFAULT_LIMIT = 25

--- A continent's ranking stops at ten. Below that its lists run out of record
--- material and into whoever filled the field in: Africa holds 15 coasters with
--- a height. A record's own smaller limit (water slides) still applies.
local REGIONAL_LIMIT = 10

--- How the lead sentence says the figure, per measure. A ranking page's one
--- sentence is the sentence a search engine quotes back at the reader, so
--- "at 162 metres" for every record is not good enough -- a coaster stands
--- tall, reaches a speed and runs a length.
---
--- No phrase puts an article before the figure. Gadget:UnitSelect rewrites the
--- number in the reader's browser, so "an 18 m drop" becomes "an 59 ft drop":
--- no article chosen on the server is right in both units.
local PHRASE = {
	height = 'standing %s tall',
	speed = 'reaching %s',
	length = 'running %s',
	drop = 'dropping %s',
	inversions = 'with %s inversions',
	inversionsRider = 'inverting its riders %s times',
	angle = 'dropping at %s',
	gforce = 'pulling %s',
	opened = 'open since %s',
}

--- What the holder IS, per measure, around the page's noun. A record's label is
--- a card heading, and only some of them work as an adjective: "the tallest
--- roller coaster" does, "the most inversions roller coaster" does not.
local SUBJECT = {
	height = 'the tallest %s',
	speed = 'the fastest %s',
	length = 'the longest %s',
	drop = 'the %s with the biggest drop',
	inversions = 'the %s with the most inversions',
	inversionsRider = 'the %s with the most inversions',
	angle = 'the %s with the steepest drop',
	gforce = 'the %s with the highest g-force',
	opened = 'the oldest operating %s',
}

--- "the tallest wooden roller coaster", for a measure and a noun.
local function subject(record, measureKey, noun)
	local pattern = SUBJECT[measureKey] or ('the ' .. record.label:lower() .. ' %s')
	return string.format(pattern, noun.one)
end

--- The row a sentence or a photograph may call the holder: the first that
--- takes a rank. The first row can be one that does not -- Kingda Ka tops the
--- North America list at 139 m, and it was demolished in 2024.
local function holder(rows)
	for _, row in ipairs(rows) do
		if row.ranked then return row end
	end
	return nil
end

--- Countries whose name takes "the" in a sentence: "in the USA", not "in USA".
local TAKES_THE = {
	['USA'] = true, ['UK'] = true, ['UAE'] = true,
	['United States'] = true, ['United Kingdom'] = true,
	['United Arab Emirates'] = true, ['Netherlands'] = true,
	['Czech Republic'] = true, ['Philippines'] = true,
	['Dominican Republic'] = true, ['Bahamas'] = true, ['Maldives'] = true,
}

--- "the world", "Europe", "the USA": a scope label as it reads after "in".
local function inScope(label)
	return TAKES_THE[label] and ('the ' .. label) or label
end

--- What the lead sentence calls the thing being ranked.
local NOUN = {
	Roller_Coasters = { one = 'roller coaster', many = 'roller coasters' },
	Water_Slides = { one = 'water slide', many = 'water slides' },
	Rides = { one = 'ride', many = 'rides' },
}

--------------------------------------------------------------------------------
-- Formatting
--------------------------------------------------------------------------------

local function link(page, label)
	if not page then return label or '' end
	return string.format('[[%s|%s]]', page, label or page)
end

--------------------------------------------------------------------------------
-- Ranks
--------------------------------------------------------------------------------

--- Rank each row, sharing a rank between equal figures and skipping the ranks a
--- tie consumes -- two coasters at 10 inversions are both 2nd and the next is
--- 4th.
---
--- A row that is not operating takes no rank at all. It is in the table because
--- a former or unbuilt record holder is worth seeing beside the current one,
--- but it does not hold a position in a ranking of what is standing. The live
--- pages say this with an asterisk and a key the reader has to go and find;
--- these say it in the row, in words, which is both the accessible answer and
--- the one people click -- the two asterisked rows on Tallest (North America)
--- take 17% of everything that page sends onward.
---
--- The rank is written into a NAMED field, because a page that offers its
--- exclusion as a toggle ranks the same rows twice — once with the excluded
--- ones and once without — and the two answers have to sit on the row
--- together. `ranked` is shared: whether a ride is standing does not depend on
--- which rows it is being counted against.
---
--- EQUAL IS EQUAL AS PRINTED. Behemoth is entered as 70.1 m and Diamondback as
--- 230 ft, which converts to 70.104: both print 70.1, and ranking them on the
--- stored figure put one 13th beside two 11ths. A rank that disagrees with the
--- figure beside it is the one thing a ranking cannot say, so `shown` -- the
--- figure as the cell writes it -- decides a tie. Rows that print the same are
--- already adjacent, since rounding never reorders, and each run is put in
--- title order, as Cargo orders an exact tie.
---
--- @param rows table[]
--- @param key string  the field to write the position into
--- @param shown function|nil  (value, row) -> what the cell prints; the raw
---		   value if nil
--- @return table[]  each gains `[key]` (number|nil) and `ranked` (boolean)
local function rank(rows, key, shown)
	shown = shown or function(value) return value end

	local function title(row) return mw.ustring.lower(row.page or row.name or '') end
	local first = 1
	while first <= #rows do
		local last = first
		while last < #rows and shown(rows[last + 1].value, rows[last + 1])
				== shown(rows[first].value, rows[first]) do
			last = last + 1
		end
		if last > first then
			local run = {}
			for i = first, last do run[#run + 1] = rows[i] end
			table.sort(run, function(a, b) return title(a) < title(b) end)
			for i = first, last do rows[i] = run[i - first + 1] end
		end
		first = last + 1
	end

	local position, current = 0, nil
	for _, row in ipairs(rows) do
		row.ranked = Status.group(row.status) == 'live'
		if row.ranked then
			position = position + 1
			local figure = shown(row.value, row)
			if current == nil or figure ~= current.figure then
				row[key] = position
				current = { figure = figure, rank = position }
			else
				row[key] = current.rank
			end
		end
	end
	return rows
end

--------------------------------------------------------------------------------
-- Switchers
--------------------------------------------------------------------------------

--- A row of links to sibling pages: one option each, the current page marked,
--- and an option whose article does not exist as a red link to create it.
---
--- The appearance is .t-pagenav, a Common.css primitive, because the portal
--- draws the same control and TemplateStyles cannot reach across modules. It is
--- deliberately NOT .t-segmented: a joined track promises the page will change
--- under you, and every option here loads a different article.
---
--- A missing region is deliberately visible rather than hidden: Template:Rankings
--- currently promises eleven regional pages that do not exist, silently, at the
--- foot of every ranking page. Showing the gap where the reader starts is how
--- it stops being invisible. A red link, so the gap is one click from being
--- written; Common.css dashes its pill off the link's own `new` class, so no
--- option costs an existence lookup.
---
--- @param options table[]  `{ label, page, current }`
--- @param label string
--- @param minimum number|nil  options offered before the bar shows, default 2.
---		   The country bar takes 1: a single country page is still a place to go.
--- @return string|nil  nil when there is nothing to switch between
local function switcher(options, label, minimum)
	-- Counted on whether an option is OFFERED, not on whether its article has
	-- been written. Counting only live pages hid the whole bar until someone
	-- created one of its targets -- so the four cuts of Tallest roller coasters
	-- were invisible, which is the exact failure this control exists to fix.
	-- A record with nothing to switch between is still suppressed: that case
	-- returns before it gets here.
	local offered = 0
	for _, option in ipairs(options) do
		if option.current or option.page then offered = offered + 1 end
	end
	if offered < (minimum or 2) then return nil end

	local root = mw.html.create('div'):addClass('t-pagenav cp-rk__nav')
	root:tag('span'):addClass('t-pagenav__label'):wikitext(label)
	local group = root:tag('span'):addClass('t-pagenav__list'):attr('role', 'group')
		:attr('aria-label', label)

	for _, option in ipairs(options) do
		if option.current then
			-- 'true' rather than 'page' when this option is where the reader is
			-- in this bar but the page is a cut of it: Tallest, on Tallest wooden.
			-- The Sanitizer strips aria-current, so the hidden words are what a
			-- screen reader actually hears.
			group:tag('span')
				:addClass('t-pagenav__opt t-pagenav__opt--current')
				:attr('aria-current', option.current == 'within' and 'true' or 'page')
				:wikitext(option.label)
				:tag('span'):addClass('t-visually-hidden')
					:wikitext(option.current == 'within' and ' (current)' or ' (current page)')
		elseif option.page then
			-- `within`: the place that holds this page, still a link up to it --
			-- Europe, on the United Kingdom's page.
			group:tag('span')
				:addClass(option.within and 't-pagenav__opt cp-rk__opt--within' or 't-pagenav__opt')
				:wikitext(link(option.page, option.label))
		else
			group:tag('span')
				:addClass('t-pagenav__opt t-pagenav__opt--absent t-pagenav__opt--none')
				:wikitext(option.label)
		end
	end
	return tostring(root)
end

--- A record's page in a region, in a country, or worldwide.
local function pageIn(key, regionKey, countryKey)
	if countryKey then return Registry.countryPageFor(key, countryKey) end
	return Registry.pageFor(key, regionKey)
end

--- The continent a country page sits in, by its Cargo value.
local function continentOf(countryKey)
	local country = countryKey and Registry.country(countryKey)
	return country and Continents.primaryOf(country.value) or nil
end

--- Worldwide plus every continent, for a record that is split by region.
---
--- On a preset's page, the preset's regions: Tallest wooden roller coasters
--- (Europe), not the parent's. A cut made by arguments alone has no pages to
--- offer, so its options are unlinked and the bar does not render. On a
--- country page its continent is marked as the place that holds it, and stays
--- a link up to it; the country row below marks the page itself.
local function regionSwitcher(record, regionKey, asked, countryKey)
	if not record.regional then return nil end
	local holder = continentOf(countryKey)

	local options = { {
		label = 'Worldwide',
		page = Registry.pageFor(asked),
		current = regionKey == nil and countryKey == nil,
	} }
	for _, region in ipairs(Continents.all()) do
		-- A continent where the set is empty is not offered at all: a red link
		-- there would invite a page that should never exist.
		if regionKey == region.key or not Registry.absentIn(asked, region.key) then
			table.insert(options, {
				label = region.label,
				page = Registry.pageFor(asked, region.key),
				current = regionKey == region.key,
				within = holder == region.key,
			})
		end
	end
	return switcher(options, 'Region')
end

--- The countries under one continent that this record has pages in: on
--- Europe's page and on the United Kingdom's, the United Kingdom. Worldwide
--- there is no row -- two countries out of every one on the wiki would read
--- as a choice the page had made about which countries matter.
local function countrySwitcher(asked, regionKey, countryKey)
	local continent = regionKey or continentOf(countryKey)
	if not continent then return nil end
	local options = {}
	for _, country in ipairs(Registry.countriesFor(asked)) do
		local inRegion = Continents.primaryOf(country.value) == continent
		if inRegion and (countryKey == country.key
				or not Registry.absentIn(asked, country.key)) then
			table.insert(options, {
				label = country.label,
				page = Registry.countryPageFor(asked, country.key),
				current = countryKey == country.key,
			})
		end
	end
	return switcher(options, 'Country', 1)
end

--- The other cuts of the same list that have pages of their own: the presets.
--- A preset with no article is not offered -- there is nothing to link to and
--- nothing for the reader to do about it.
---
--- On a regional page every option stays in the region: Longest alpine from
--- Longest roller coasters (Africa) is Longest alpine roller coasters (Africa),
--- a red link if unwritten, as on the region bar. A preset declared absent
--- there is not offered.
---
--- The parent is named by its table's noun, not "All": the table's BASELINE
--- keeps alpine and powered coasters off it, so beside an Alpine option "All"
--- read as if it included them.
local function presetSwitcher(record, group, asked, regionKey, countryKey)
	local place = countryKey or regionKey
	local noun = NOUN[record.table]
	local options = { {
		label = noun and (noun.many:sub(1, 1):upper() .. noun.many:sub(2)) or 'All',
		page = pageIn(record.key, regionKey, countryKey), current = asked == record.key,
	} }
	local found = false
	for _, other in ipairs(Registry.group(group)) do
		if other.source == 'preset' and other.of == record.key
				and (asked == other.key or not Registry.absentIn(other.key, place)) then
			table.insert(options, {
				label = other.short or other.label, page = pageIn(other.key, regionKey, countryKey),
				current = asked == other.key,
			})
			found = true
		end
	end
	if not found then return nil end
	return switcher(options, 'Showing')
end

--- Two `qualify` tables fixing the same choices.
local function sameQualify(a, b)
	a, b = a or {}, b or {}
	for name, choice in pairs(a) do
		if b[name] ~= choice then return false end
	end
	for name in pairs(b) do
		if a[name] == nil then return false end
	end
	return true
end

--- The other records of this kind, in the same place: Fastest roller coasters
--- in the United States from Tallest roller coasters in the United States,
--- without going back through the portal.
---
--- Only computed records, and only those with a page in this place -- the UK
--- has no Biggest drop page, so the bar does not offer one there. On a
--- preset's page each option keeps the cut where a matching preset exists in
--- this place (Tallest wooden to Fastest wooden) and falls back to the whole
--- list where none does.
local function recordSwitcher(record, group, asked, regionKey, countryKey)
	local place = countryKey or regionKey
	local preset = Registry.record(asked)
	preset = preset and preset.source == 'preset' and preset or nil
	local options = {}
	for _, other in ipairs(Registry.group(group)) do
		if other.source == 'measure' then
			if other.key == record.key then
				table.insert(options, {
					label = other.short or other.label, current = preset and 'within' or true,
				})
			elseif not Registry.absentIn(other.key, place) then
				local page = pageIn(other.key, regionKey, countryKey)
				if page and preset then
					for _, cut in ipairs(Registry.group(group)) do
						if cut.source == 'preset' and cut.of == other.key
								and sameQualify(cut.qualify, preset.qualify)
								and not Registry.absentIn(cut.key, place) then
							page = pageIn(cut.key, regionKey, countryKey) or page
							break
						end
					end
				end
				if page then
					table.insert(options, { label = other.short or other.label, page = page })
				end
			end
		end
	end
	return switcher(options, 'Ranking')
end

--------------------------------------------------------------------------------
-- Pieces
--------------------------------------------------------------------------------

--- The answer, in one sentence, with the figure and the place in it.
---
--- This is the sentence a search engine lifts into its own answer panel, which
--- is where a large part of this page's audience reads it -- so it has to be
--- complete on its own rather than an introduction to the table.
local function lede(frame, record, measureKey, rows, unit, scopeLabel, noun, system)
	local first = holder(rows)
	local where = inScope(scopeLabel)
	if not first then
		return tostring(mw.html.create('p'):addClass('cp-rk__lede'):wikitext(string.format(
			'No %s%s in %s has a recorded figure for this yet.',
			#rows > 0 and 'operating ' or '', noun.one, where)))
	end

	-- The scope is named every time, worldwide included: "the tallest roller
	-- coaster in Europe is Red Force" is the answer to the regional search,
	-- and the Europe page saying only "the tallest roller coaster is Red
	-- Force" is wrong.
	local at = first.park and first.park ~= '' and (' at ' .. first.park) or ''
	local phrase = string.format(PHRASE[measureKey] or 'at %s',
		Format.figure(frame, first.value, unit, system, first.display))
	local sentence = string.format('%s in %s is %s%s, %s.',
		lang:ucfirst(subject(record, measureKey, noun)), where,
		link(first.page, first.name or first.page), at, phrase)

	return tostring(mw.html.create('p'):addClass('cp-rk__lede'):wikitext(sentence))
end

--- The country cell: the flag, then the name.
---
--- The flag is checked for before it is asked for. {{Flag}} builds
--- [[File:<country>.svg]] from whatever it is handed, so a country with no file
--- renders a red link in every row that holds it -- which the hand-written
--- pages do today. One mw.title lookup per distinct country, memoised, keeps
--- the expensive-parser-function count in single figures.
local flagCache = {}
local function flag(frame, country)
	if not country or country == '' then return nil end
	if flagCache[country] == nil then
		flagCache[country] = mw.title.new('File:' .. country .. '.svg').exists
	end
	if not flagCache[country] then return nil end
	return frame:expandTemplate{ title = 'Flag', args = { country } }
end

--- A Manufacturer value as its makers: Cargo joins several with <br>.
--- @param value string|nil
--- @return string[]
local function makers(value)
	local out = {}
	if not value or value == '' then return out end
	value = value:gsub('%s*<[bB][rR]%s*/?>%s*', '\n')
	for one in (value .. '\n'):gmatch('(.-)\n') do
		one = mw.text.trim(one)
		if one ~= '' then table.insert(out, one) end
	end
	return out
end

--- Editorial notes, from the page's own arguments: `|note-Eejanaika = Riders
--- are inverted fourteen times through rotation of the cars.`
---
--- Keyed by page name, never by rank: rank is the one thing about a row that
--- changes, and a note has to follow its ride wherever it lands. The name is
--- normalised the way Cargo stores _pageName, so `note-emerald_Blur` matches.
---
--- @param prefix string  'note', or 'rank' for the overrides below
--- @return table  page -> `{ page, text, used }`
local function collectNotes(args, prefix)
	local notes = {}
	for name, text in pairs(args) do
		local page = type(name) == 'string' and name:match('^' .. (prefix or 'note') .. '%-(.+)$')
		if page and mw.text.trim(text) ~= '' then
			local title = mw.title.new(mw.text.trim(page))
			notes[title and title.prefixedText or page] = { page = page, text = mw.text.trim(text) }
		end
	end
	return notes
end

--- Ranked despite the measure's own exclusion: `|rank-Spitfire = Riders go
--- over the 73 m top hat; the spikes above it are not counted.`
---
--- Shuttles leave coaster height because a rider never reaches the top of the
--- spike. Spitfire is a shuttle whose recorded height is its top hat, which
--- riders do cross -- the category is right and the exclusion is wrong for it.
--- That is a judgement about this ranking's definition, not a fact about the
--- ride, so it is made here rather than in the infobox, and Category stays
--- free to describe the ride accurately.
---
--- The reason is required (a blank one is no override) and is shown as the
--- row's note, beside any `note-` for the same page. It applies to the table
--- and the history alike: one page, one definition.
---
--- @return table overrides  page -> `{ page, text, used }`
local function collectOverrides(args, notes)
	local overrides = collectNotes(args, 'rank')
	for page, override in pairs(overrides) do
		local note = notes[page]
		if note then
			note.text = override.text .. ' ' .. note.text
		else
			-- Reported by unneeded(), not as an unmatched note.
			notes[page] = { page = override.page, text = override.text, override = true }
		end
	end
	return overrides
end

--- A note no row claimed. Never dropped silently -- a typo in the page name
--- must not look like a working note that simply never appears -- but never
--- shown to readers either: a warning above the edit preview, and a hidden
--- category for the note that goes stale later, when the data changes rather
--- than the page.
local UNMATCHED_CATEGORY = 'Ranking pages with unmatched notes'

local function unmatched(notes)
	local missing = {}
	for _, note in pairs(notes) do
		if not note.used and not note.override then table.insert(missing, note.page) end
	end
	if #missing == 0 then return '' end
	table.sort(missing)
	if mw.addWarning then
		mw.addWarning('Module:RankingsTable: no row in this ranking is '
			.. mw.text.listToText(missing) .. ', so '
			.. (#missing == 1 and 'its note is' or 'their notes are') .. ' not shown.')
	end
	return '[[Category:' .. UNMATCHED_CATEGORY .. ']]'
end

--- An override that kept nothing back: the ride is not excluded any more, has
--- left the ranking, or the record has no exclusion to lift. Reported the way
--- an unmatched note is, and for the same reason -- it goes stale when the
--- data changes, not the page.
local function unneeded(overrides)
	local idle = {}
	for _, override in pairs(overrides) do
		if not override.used then table.insert(idle, override.page) end
	end
	if #idle == 0 then return '' end
	table.sort(idle)
	if mw.addWarning then
		mw.addWarning('Module:RankingsTable: rank-' .. table.concat(idle, ', rank-')
			.. (#idle == 1 and ' keeps' or ' keep') .. ' nothing in this ranking:'
			.. ' no row by that name is left out by the record\'s own exclusion.')
	end
	return '[[Category:' .. UNMATCHED_CATEGORY .. ']]'
end

--- A row's photo: the holder's lead image, or the placeholder holding its
--- space.
---
--- The first column, fixed and always drawn, so the rank and every field
--- after it start at one edge down the whole table; a column that came and
--- went would move every field beside it. 72x48, the portal's shelf thumbnail (Module:RankingsPortal), asked for
--- at twice its height. Linked to the article, as every photo box on the site
--- is, and it joins Common.css's "Photo hover zoom" list.
local function thumbnail(file, page, name)
	local box = mw.html.create('div'):addClass('cp-rk__thumb')
	if not file then
		return tostring(box:addClass('cp-rk__thumb--empty'):addClass('t-photo-placeholder'))
	end
	return tostring(box:wikitext(string.format('[[%s|link=%s|alt=%s|x96px]]',
		file, page or '', name or page or '')))
end

--- The photo cell, which leads every row.
local function thumbCell(tr, row, images)
	tr:tag('td'):addClass('cp-rk__c cp-rk__c--thumb')
		:wikitext(thumbnail(images[row.page], row.page, row.name or row.page))
end

--- The cells after the rank or the dates: figure, name, park, country and,
--- unless `noMaker`, maker. `row` is `{ page, name, value, park, country,
--- manufacturer }`; `extra(name)` adds to the name cell.
local function cells(frame, tr, row, unit, system, extra, noMaker)
	-- measurement, not figure: a column repeats its unit on every row, so
	-- the unit recedes and the numbers are what reads down. It is also the
	-- markup Gadget:UnitSelect rewrites span by span, so a switch keeps
	-- that. The lede sentence above still takes figure -- prose wants
	-- "162 metres", one text node, from the conversion template.
	tr:tag('td'):addClass('cp-rk__c cp-rk__c--value')
		:wikitext(Format.measurement(row.value, unit, system, row.display))

	local name = tr:tag('td'):addClass('cp-rk__c cp-rk__c--name')
	name:wikitext(link(row.page, row.name or row.page))
	if extra then extra(name) end

	tr:tag('td'):addClass('cp-rk__c cp-rk__c--park'):wikitext(row.park or '')

	-- Country, not Location. Location is free text at whatever grain the
	-- author chose -- "Sandusky" beside "Xinjian, Nanchang, Jiangxi, China"
	-- -- so a column of it cannot be read down. Country is one value from a
	-- closed set, and it is the one the flag belongs to.
	local place = tr:tag('td'):addClass('cp-rk__c cp-rk__c--place')
	local mark = flag(frame, row.country)
	if mark then place:tag('span'):addClass('cp-rk__flag'):wikitext(mark) end
	place:wikitext(row.country or '')
	if noMaker then return end

	-- One span per maker. Cargo joins several with <br>, which stacks
	-- them on a wide screen and is what a phone's flowing line cannot
	-- hold: the second name wrapped under the first, out of line with
	-- the rest of the row. The stylesheet stacks or runs them.
	local maker = tr:tag('td'):addClass('cp-rk__c cp-rk__c--maker')
	for _, one in ipairs(makers(row.manufacturer)) do
		maker:tag('span'):addClass('cp-rk__maker'):wikitext(one)
	end
end

--- A table's header row, photo column first. Its header is empty: every photo
--- is alt-texted and linked, and "Photo" over a column of photos says nothing.
---
--- NO <thead> AND NO <tbody>. MediaWiki's Sanitizer allows table, caption, tr,
--- td and th, and nothing else inside a table -- thead and tbody are escaped to
--- text, and RemexHtml then foster-parents that text out of the table, which is
--- why "<thead></thead><tbody></tbody>" appeared above the table as words. The
--- header row is a <tr> of <th scope="col"> with a class, which is what carried
--- the accessible semantics anyway; the browser inserts its own tbody, so a CSS
--- rule on tbody still matches.
local function headRow(root, first, valueLabel, noMaker)
	local head = root:tag('tr'):addClass('cp-rk__row--head')
	local columns = {
		{ '', 'thumb' }, first, { valueLabel, 'value' }, { 'Name', 'name' },
		{ 'Park', 'park' }, { 'Country', 'place' },
	}
	if not noMaker then table.insert(columns, { 'Manufacturer', 'maker' }) end
	for _, column in ipairs(columns) do
		head:tag('th'):attr('scope', 'col')
			:addClass('cp-rk__h cp-rk__h--' .. column[2]):wikitext(column[1])
	end
end

--- The table.
local function grid(frame, rows, record, unit, system, rankKey, notes, images)
	-- wikitable--fluid is Citizen's opt-out from its max-content cap on the
	-- table's overflow wrapper; without it a phone's one-column rows stop
	-- short of the right edge.
	local root = mw.html.create('table'):addClass('cp-rk__table wikitable wikitable--fluid')
	headRow(root, { 'Rank', 'rank' }, record.label)

	for _, row in ipairs(rows) do
		local tr = root:tag('tr')
		if row[rankKey] == 1 then tr:addClass('cp-rk__row--current') end
		if not row.ranked then tr:addClass('cp-rk__row--unranked') end

		thumbCell(tr, row, images)
		tr:tag('th'):attr('scope', 'row'):addClass('cp-rk__c cp-rk__c--rank')
			:wikitext(row.ranked and row[rankKey] and tostring(row[rankKey]) or '—')

		cells(frame, tr, row, unit, system, function(name)
			-- A duelling coaster's figure is one track's: say whose, beside the name.
			if row.track then
				name:wikitext(' '):tag('span'):addClass('cp-rk__track'):wikitext('(' .. row.track .. ')')
			end
			if not row.ranked then
				-- The state in words, in the row. No asterisk, no key to look up.
				-- Lower-cased because Status is free text: "Defunct" and "defunct"
				-- both reach Cargo, and the row reads "Thunderbolt defunct".
				local state = row.status and row.status ~= ''
					and mw.language.getContentLanguage():lc(row.status) or 'not operating'
				name:tag('span'):addClass('cp-rk__state')
					:addClass('cp-rk__state--' .. Status.group(row.status))
					:wikitext(state)
			end
			-- An editor's note, in the row and in words, as the state is: the
			-- footnote marker the live pages use is the asterisk-and-key again.
			local note = notes and row.page and notes[row.page]
			if note then
				note.used = true
				name:tag('span'):addClass('cp-rk__note'):wikitext(note.text)
			end
		end)
	end

	return tostring(root)
end

--- The way back to the portal: the region's own on a regional page, else the
--- worldwide one. A country page has no portal of its own. Linked without an
--- existence check: every regional portal is written alongside its rankings.
local function backLink(regionKey)
	local page, label = Registry.titleFor(Registry.PORTAL_PAGE), 'All rankings'
	if regionKey then
		local regional = Registry.portalPageFor(regionKey)
		local region = Continents.get(regionKey)
		if regional and region then
			page, label = regional, 'All rankings in ' .. region.label
		end
	end
	return tostring(mw.html.create('div'):addClass('cp-rk__back')
		:wikitext('← ' .. link(page, label)))
end

--- The record holder's photograph, beside the lede rather than floated.
---
--- The hand-written pages open with [[File:…|thumb]], which floats; this page's
--- body is a flex column, and a float neither enters a flex container nor lets
--- one wrap around it. So the picture is a column of the head instead.
---
--- The caption is the name and nothing else. A longer one said "Falcon's
--- Flight, the tallest roller coaster" beside a sentence saying the same;
--- the name alone tells a reader which coaster they are looking at when the
--- sentence names a park as well. `alt` carries the fuller description.
---
--- @return string|nil  nil when the holder has no photograph, in which case the
---		   lede simply takes the full width. No placeholder: this is one
---		   picture, not a row of cards that must stay level.
local function figure(entry, record, measureKey, noun, images)
	if not entry or not entry.page then return nil end
	local file = images[entry.page]
	if not file then return nil end

	local name = entry.name or entry.page
	local root = mw.html.create('div'):addClass('cp-rk__figure')
	root:tag('div'):addClass('cp-rk__figure-img'):wikitext(string.format(
		'[[%s|link=%s|alt=%s|400x400px]]', file, entry.page,
		string.format('%s, %s', name, subject(record, measureKey, noun))))
	root:tag('div'):addClass('cp-rk__figure-caption'):wikitext(link(entry.page, name))
	return tostring(root)
end

--- Cut the fetched rows to `limit` RANKED rows.
---
--- The query has to over-fetch, because a row that takes no rank still takes a
--- row: worldwide, three of the top twenty-five coasters are defunct, under
--- construction or under refurbishment, so a limit of 25 produced a list whose
--- last rank was 22 and a page that looked like it had been cut off at an
--- arbitrary number. The unranked rows between the ranked ones are kept -- a
--- former record holder beside the current one is the point -- but the trailing
--- ones after the last wanted rank are not.
---
--- Copied element by element rather than sliced: Scribunto is Lua 5.1, where
--- table.unpack does not exist (it is the global `unpack`) and an unpack of 50
--- rows would be a stack of 50 values either way. A loop is version-proof and
--- costs nothing at these sizes.
---
--- A tie on the last rank is kept whole: a list showing one of two 25ths says
--- the other is not 25th.
---
--- @param key string|nil  the rank field, to keep a tie on the last rank whole
--- @return table[] rows, boolean truncated
local function cut(rows, limit, key)
	local ranked = 0
	for i, row in ipairs(rows) do
		if row.ranked then
			ranked = ranked + 1
			if ranked == limit then
				local last = i
				if key then
					for j = i + 1, #rows do
						if rows[j].ranked then
							if rows[j][key] ~= row[key] then break end
							last = j
						end
					end
				end
				local kept = {}
				for j = 1, last do kept[j] = rows[j] end
				return kept, #rows > last
			end
		end
	end
	return rows, false
end

--- A reign's dates, at the precision they are known to.
---
--- Cargo keeps a year-only 1983 as 1983-01-01 with precision 3, so printing
--- every date as a day invents a January. Month and year is the register the
--- succession wants anyway: "Jun 1983 – Jul 1996" reads, and the exact day a
--- record changed hands is on the article.
local function when(from, to)
	local function one(stamp)
		if not stamp then return nil end
		return lang:formatDate((stamp.precision or 1) >= 3 and 'Y' or 'M Y', stamp.date)
	end
	local opened = one(from)
	if not opened then return '' end
	return opened .. ' – ' .. (one(to) or 'present')
end

--- The succession: who has held this record, and when.
---
--- Heading and table, and nothing else. It ran with three paragraphs around it
--- — what the list counted, what it never counts, and what it could not place
--- — and every one of them was there to explain a contradiction rather than to
--- say something a reader wanted: the list included shuttles while the table
--- above excluded them. Taking the contradiction out took the paragraphs with
--- it.
---
--- The ranking table's columns, with the dates where the rank was and no
--- maker: a maker is the attraction's, so a rebuilt ride would credit its
--- rebuilder with a reign from before the rebuild (Zamperla on Top Thrill
--- Dragster, 2003). Newest first, because the recent holders are the ones a
--- reader came for -- Europe's goes back to 1907. Park and country are where
--- it stood WHILE it held the record (a past stint's, from Module:Records),
--- not where it is now.
---
--- It renders ONE succession. Which one is the panel's business — the shuttle
--- switch is Module:Segmented, and each of its panels is a whole answer.
---
--- @return string|nil  nil when there is no succession to tell: one holder, or
---		   a measure that has none (the oldest coaster in operation has no
---		   succession, only an incumbent).
local function history(frame, reigns, unit, system, images, valueLabel)
	if not reigns or #reigns < 2 then return nil end

	local root = mw.html.create('div'):addClass('cp-rk__history')
	root:tag('h2'):addClass('cp-rk__h2'):wikitext('History')

	local list = root:tag('table')
		:addClass('cp-rk__table cp-rk__table--history wikitable wikitable--fluid')
	headRow(list, { 'Held', 'held' }, valueLabel, true)

	for i = #reigns, 1, -1 do
		local reign = reigns[i]
		local tr = list:tag('tr')
		if reign.current then tr:addClass('cp-rk__row--current') end
		thumbCell(tr, reign, images)
		tr:tag('th'):attr('scope', 'row'):addClass('cp-rk__c cp-rk__c--held')
			:wikitext(when(reign.from, reign.to))
		cells(frame, tr, reign, unit, system, nil, true)
	end
	return tostring(root)
end

--------------------------------------------------------------------------------
-- Entry
--------------------------------------------------------------------------------

--- @param frame table  `record` (required, a registry key), `region` or
---		   `country` (a RankingsRegistry country key), `limit`.
--- @return string
function p.ranking(frame)
	local args = frame.args or {}
	local styles = frame:extensionTag{
		name = 'templatestyles',
		args = { src = 'Module:RankingsTable/styles.css' },
	}

	-- A preset is the same record with a qualifier fixed, so resolve to the
	-- record that owns the column. The page's own qualifier arguments are laid
	-- over it -- |material=wooden -- and `asked` becomes the preset they name,
	-- or nil for a cut no preset names, which then has no pages to switch to.
	local key = args.record
	local record, qualification, asked
	if key and key ~= '' then record, qualification, asked = Registry.resolveWith(key, args) end

	if not record then
		return styles .. tostring(mw.html.create('div'):addClass('cp-rk__error error')
			:wikitext('Module:RankingsTable: no record named "'
				.. tostring(key) .. '". See Module:RankingsRegistry.'))
	end
	if record.source ~= 'measure' then
		return styles .. tostring(mw.html.create('div'):addClass('cp-rk__error error')
			:wikitext('Module:RankingsTable: "' .. record.key
				.. '" is not computed from a column, so it has no table to draw.'))
	end

	local regionKey = args.region ~= '' and args.region or nil
	local region = regionKey and Continents.get(regionKey) or nil
	local country = args.country ~= '' and args.country or nil
	-- |country=united-states, or the Country value itself. A country the
	-- registry knows is named properly and takes part in the switchers; any
	-- other value still filters, and reads as entered.
	local known = country and Registry.country(country) or nil
	local countryKey = known and known.key or nil
	local place = countryKey or regionKey

	-- A continent where the set itself is empty: say so, query nothing. The
	-- region bar does not link here, but a page someone makes anyway, or an
	-- old link, still reads as an answer rather than an empty table.
	local absent = (region or known) and Registry.absentIn(asked or record.key, place)
	if absent then
		local root = mw.html.create('div'):addClass('cp-rk cp-module-page')
		root:wikitext(backLink(regionKey))
		root:tag('p'):addClass('cp-rk__lede'):wikitext(absent .. '.')
		local named = asked and Registry.record(asked)
		root:tag('div'):addClass('cp-rk__feedback'):wikitext(Format.feedback{
			noun = named and named.noun or NOUN[record.table],
			create = Registry.createPageFor(record.table, qualification),
		})
		return styles .. tostring(root)
	end

	-- A country scope wins over a region: a page is about one or the other,
	-- and 'Tallest roller coasters in the United States' is the case the
	-- search data actually asks for.
	local dimensions, scopeLabel, scopeCountry = {}, 'the world', nil
	if known then
		dimensions.country, dimensions.label = known.value, known.label
		scopeLabel, scopeCountry = known.name, known.value
	elseif country then
		dimensions.country, dimensions.label = country, country
		scopeLabel, scopeCountry = country, country
	elseif region then
		-- Each country on one continent's page only: Module:Continents' primary,
		-- so St Petersburg is not on the Asia page (decided 2026-10-05).
		scopeCountry = Continents.countriesIn(regionKey, { primaryOnly = true })
		dimensions.country, dimensions.label = scopeCountry, region.label
		scopeLabel = region.label
	end

	-- What a preset fixes. `qualify` speaks the registry's vocabulary
	-- (material = 'wooden'); the registry translates it into a Scope dimension
	-- and the value that dimension takes, so nothing here knows which column
	-- material lives in or that 'wooden' is stored capitalised.
	local measureKey = record.measure
	local options = { lifecycle = 'any', includeExcluded = false }
	for name, choice in pairs(qualification or {}) do
		local target, dimension, value = Registry.applyQualifier(name, choice)
		if target == 'scope' then
			dimensions[dimension] = value
		elseif target == 'records' then
			options[dimension] = value
		elseif target == 'measure' then
			measureKey = value
		end
	end

	local scope = Scope.new(dimensions)

	-- Site policy: imperial on United States pages, metric elsewhere, and
	-- convertible either way. |units= overrides where a page disagrees.
	local system = Format.system{ units = args.units, country = scopeCountry }

	local measure
	for _, m in ipairs(Records.MEASURES[record.table] or {}) do
		if m.key == measureKey then measure = m end
	end

	-- A preset may rank a set the table's noun does not name: an alpine
	-- coaster is not a roller coaster. A cut made by arguments alone has no
	-- preset to say so, and is named from its qualifiers.
	local base = NOUN[record.table] or { one = 'attraction', many = 'attractions' }
	local named = asked and Registry.record(asked)
	local noun = named and named.noun or Registry.nounFor(base, qualification)

	local limit = record.limit or DEFAULT_LIMIT
	if region or country then limit = math.min(limit, REGIONAL_LIMIT) end
	limit = tonumber(args.limit) or limit
	local notes = collectNotes(args)
	local overrides = collectOverrides(args, notes)

	-- AT MOST ONE THING CHANGES IN PLACE. Everything else on this bar is a link
	-- to another article; an argument about the measure is a switch on this
	-- one, and its panels are whole answers -- table and succession each.
	--
	--   * The measure's own exclusion (shuttles, off coaster height), unless a
	--     preset has already lifted it. One fetch with the exclusion lifted,
	--     applied in Lua, because the rows it drops are the only difference.
	--   * An in-place qualifier that picks the MEASURE (inversions counted by
	--     track or by rider), unless the page has fixed it. A fetch per option:
	--     the two order on different values.
	--
	-- A panel is `{ label, measureKey, entries, reigns }`. With no switch there
	-- is one, and it renders without the segmented wrapper.
	local switch, panels = nil, {}
	local fetch = {
		table = record.table,
		lifecycle = options.lifecycle,
		-- Over-fetch: unranked rows take a row without taking a rank. See cut().
		limit = limit * 2,
	}

	if measure and measure.excludes and not options.includeExcluded then
		switch = Registry.QUALIFIERS.shuttles
		fetch.measures, fetch.includeExcluded = { measureKey }, true
		local result = Records.forScope(scope, fetch)[1] or {}
		local all = result.entries or {}
		local kept = {}
		local keep = {}
		for page in pairs(overrides) do keep[page] = true end
		for _, entry in ipairs(all) do
			local override = entry.excluded and entry.page and overrides[entry.page]
			if override then override.used = true end
			if not entry.excluded or override then table.insert(kept, entry) end
		end
		local reigns = Records.successions(scope, {
			table = record.table, measure = measureKey, keep = keep,
		})
		for _, option in ipairs(switch.options) do
			table.insert(panels, {
				label = option.label, measureKey = measureKey, unit = result.unit,
				entries = option.value and all or kept,
				reigns = reigns[option.value],
			})
		end
	else
		for _, name in ipairs(record.qualifiers or {}) do
			local definition = Registry.QUALIFIERS[name]
			if definition and definition.inPlace and definition.target == 'measure'
				and not (qualification or {})[name] then
				switch = definition
			end
		end

		local keys = {}
		if switch then
			for _, option in ipairs(switch.options) do table.insert(keys, option.value) end
		else
			keys = { measureKey }
		end
		fetch.measures, fetch.includeExcluded = keys, options.includeExcluded
		local byKey = {}
		for _, result in ipairs(Records.forScope(scope, fetch)) do byKey[result.key] = result end

		for i, one in ipairs(keys) do
			local result = byKey[one] or {}
			table.insert(panels, {
				label = switch and switch.options[i].label or nil,
				measureKey = one, unit = result.unit,
				entries = result.entries or {},
				reigns = Records.succession(scope, {
					table = record.table, measure = one,
					includeExcluded = options.includeExcluded,
				}),
			})
		end
	end

	--- One whole answer: the table and the succession, for one panel.
	---
	--- The rank is written into a field named after the panel, so ranking the
	--- second cannot disturb the first where they share rows: the shuttle panels
	--- are the same rows twice, and the day an operating shuttle comes near the
	--- top of a list the positions differ between them.
	for i, panel in ipairs(panels) do
		panel.rankKey = i == 1 and 'rank' or ('rank' .. i)
		panel.rows = cut(rank(panel.entries, panel.rankKey, function(value, row)
			return Format.measurement(value, panel.unit, system, row and row.display)
		end), limit, panel.rankKey)
	end

	-- Every photo on the page in ONE LeadImage call: both panels' rows and
	-- both histories share most of their coasters, and the head's photograph
	-- is the first of them.
	local wanted, seen = {}, {}
	local function want(page, image)
		if page and not seen[page] then
			seen[page] = true
			table.insert(wanted, { page = page, image = image, kind = 'attraction' })
		end
	end
	for _, panel in ipairs(panels) do
		for _, row in ipairs(panel.rows) do want(row.page, row.image) end
		for _, reign in ipairs(panel.reigns or {}) do want(reign.page, reign.image) end
	end
	local images = #wanted > 0 and LeadImage.forRows(wanted) or {}

	local function answer(panel)
		local parts = {}
		if #panel.rows > 0 then
			table.insert(parts, grid(frame, panel.rows, record, panel.unit, system,
				panel.rankKey, notes, images))
		end
		local told = history(frame, panel.reigns, panel.unit, system, images, record.label)
		if told then table.insert(parts, told) end
		return table.concat(parts)
	end

	-- The first panel is the page's default: its answer is the one the lede
	-- states and the photograph shows.
	local first = panels[1]
	local body, topRows = answer(first), first.rows

	-- The foot: where to fix a figure, argue a definition, or add what is
	-- missing altogether.
	local feedback = Format.feedback{
		noun = noun, create = Registry.createPageFor(record.table, qualification),
	}

	-- cp-module-page: a module writes this page, so Common.css gives it a
	-- Special-page header and no page footer (CLAUDE.md, "The page's chrome
	-- follows who writes it"). No source line above the answer:
	-- the sentence a search engine lifts stays first, and the feedback foot
	-- already says to correct a figure on the attraction's page.
	local root = mw.html.create('div'):addClass('cp-rk cp-module-page')

	-- Head: the sentence and the switchers on the left, the record holder's
	-- photograph on the right.
	--
	-- Both of the first two attempts left a hole. Inside a narrow column the
	-- switchers wrapped and still finished 100px clear of the table; moved out
	-- to their own full-width row they sat right above the table but left the
	-- photograph towering over a one-line sentence with 180px of nothing under
	-- it. The answer is that the photograph must not be taller than the column
	-- beside it: it is narrower and cropped to a band (see the stylesheet), so
	-- the text column sets the height and the switchers land directly above
	-- the table because there is nothing left over.
	root:wikitext(backLink(regionKey))

	local head = root:tag('div'):addClass('cp-rk__head')
	local intro = head:tag('div'):addClass('cp-rk__intro')
	intro:wikitext(lede(frame, record, first.measureKey, topRows, first.unit,
		scopeLabel, noun, system))
	-- Straight under the answer, because the answer is what a reader from a
	-- search takes away: where coverage is known to be short at the top of the
	-- list, the order is not settled and the page says so before the table.
	local incomplete = Registry.incompleteIn(asked or record.key, place)
	if incomplete then
		intro:tag('div'):addClass('cp-rk__incomplete'):attr('role', 'note'):wikitext(string.format(
			'<p><b>This ranking is incomplete.</b> %s.</p><p>Know one that is missing? '
			.. '[[%s|Create its article]] and it will appear here.</p>',
			incomplete, Registry.createPageFor(record.table, qualification)))
	end

	local navs = mw.html.create('div'):addClass('cp-rk__navs')
	local any = false
	for _, rendered in ipairs{
		asked and recordSwitcher(record, record.group, asked, regionKey, countryKey) or '',
		asked and regionSwitcher(record, regionKey, asked, countryKey) or '',
		asked and countrySwitcher(asked, regionKey, countryKey) or '',
		asked and presetSwitcher(record, record.group, asked, regionKey, countryKey) or '',
	} do
		if rendered ~= '' then navs:wikitext(rendered); any = true end
	end
	-- The two switches that change this page rather than load another share one
	-- row, so the table starts nearer the top: a reader from a search has
	-- already scrolled past the answer's sentence to get here.
	local units = Format.SYSTEMS.metric[first.unit] ~= nil
	local switches = (switch or units) and navs:tag('div'):addClass('cp-rk__switches')
	if switch then
		-- An empty place for Gadget:Segmented to put the control in, so the
		-- switch sits with the other switchers instead of above the table.
		--
		-- The label comes AFTER the slot and is drawn first by `order`, so the
		-- stylesheet can hide it with .cp-segmented__slot:empty ~ -- no gadget,
		-- no control, no label -- without :has(). aria-hidden because the
		-- tablist already carries the same words as its aria-label.
		local toggle = switches:tag('div'):addClass('t-pagenav cp-rk__toggle')
		toggle:wikitext(Segmented.slot())
		toggle:tag('span'):addClass('t-pagenav__label cp-rk__toggle-label')
			:attr('aria-hidden', 'true'):wikitext(switch.label)
		any = true
	end
	-- The units, for a reader who arrives from a search and would never find
	-- Citizen's panel. Gadget:UnitSelect fills the slot with a Metric |
	-- Imperial track that switches this page only; the saved preference is the
	-- panel's. Only where the figures convert: an inversion count has no units
	-- to switch.
	if units then
		local toggle = switches:tag('div'):addClass('t-pagenav cp-rk__toggle')
		toggle:tag('div'):addClass('cp-units__slot')
		toggle:tag('span'):addClass('t-pagenav__label cp-rk__toggle-label')
			:attr('aria-hidden', 'true'):wikitext('Units')
		any = true
	end
	if any then intro:wikitext(tostring(navs)) end

	local photo = figure(holder(topRows), record, first.measureKey, noun, images)
	if photo then head:wikitext(photo) end

	if not switch then
		root:wikitext(body)
		root:tag('div'):addClass('cp-rk__feedback'):wikitext(feedback)
		return styles .. tostring(root) .. unmatched(notes) .. unneeded(overrides)
	end

	-- Every answer as a panel. The control is built by Gadget:Segmented because
	-- MediaWiki's sanitiser strips <button> from wikitext — the same list that
	-- strips <thead>. Without the gadget every panel stays, each under its own
	-- label, which is the whole page twice rather than a dead control.
	local items = { { label = first.label, content = body } }
	for i = 2, #panels do
		table.insert(items, { label = panels[i].label, content = answer(panels[i]) })
	end
	root:wikitext(Segmented.render(items, { label = switch.label, slot = true, headingLevel = 2 }))
	-- After the panels, not inside one: it is about the page, whichever answer
	-- the reader is looking at.
	root:tag('div'):addClass('cp-rk__feedback'):wikitext(feedback)

	return styles .. tostring(root) .. unmatched(notes) .. unneeded(overrides)
end

p._internal = { rank = rank, cut = cut, makers = makers, DEFAULT_LIMIT = DEFAULT_LIMIT,
	REGIONAL_LIMIT = REGIONAL_LIMIT }

return p
