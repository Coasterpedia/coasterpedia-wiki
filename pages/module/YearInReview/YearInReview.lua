--[[
	Module:YearInReview

	The "2023 in coasters / rides / water slides" pages: what opened for the
	first time, what moved, what was renamed and what closed, in one year, for
	one attraction type.

	Replaces Template:Ride In Year and Template:Water Slide In Year, which listed
	every row with that year's Opened in one table, and the hand-written coaster
	pages, which stopped at 2023.

	Layer 3 of DR-004 §11: it asks Milestones, Provenance and Records, and
	draws the rows. It queries nothing itself.

	What the page has to get right, and the old one did not:

	* OPENED IS THE CURRENT LOCATION'S DATE. A row whose page has a past
	  location opened somewhere new that year; it did not open for the first
	  time. Provenance says which, and those rows are Moved.
	* AN ATTRACTION OPENING WITH ITS PARK IS THE PARK'S NEWS. Milestones'
	  collapseIntoPark puts it on the park's card and not again below.
	* A YEAR-ONLY DATE IS NOT 1 JANUARY. It prints as the year, in the subtle
	  colour, and sorts after the dates known to the month or day.
	* NOTHING IS CURATED. Biggest is Module:Records over the year's scope;
	  everything else is a count or an order.
	* A YEAR STILL TO COME IS ANNOUNCED, NOT OPENED. After the current year
	  the page reads Opening, as the year hub does, and says announced. An
	  attraction carries Opening or Opened, never both, so the current year's
	  Opening rows are the ones still due.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargoUtils = require('Module:CargoUtils')
local Scope = require('Module:Scope')
local Milestones = require('Module:Milestones')
local Provenance = require('Module:Provenance')
local Records = require('Module:Records')
local Travelling = require('Module:Travelling')
local Format = require('Module:RankingsFormat')
local LeadImage = require('Module:LeadImage')
local Details = require('Module:Details')

local lang = mw.language.getContentLanguage()

local p = {}

--------------------------------------------------------------------------------
-- Configuration
--------------------------------------------------------------------------------

--- One entry per page family. `key` is how the page title spells it.
---
--- `typeColumn` is what the type column shows. A coaster's first type tag
--- (Kiddie, Spinning) is blank on almost half of them, so coasters show height
--- instead.
local TYPES = {
	coasters = {
		table = 'Roller_Coasters', kind = 'coaster', label = 'Coasters',
		noun = 'roller coaster', nouns = 'roller coasters', column = 'Coaster',
		measure = 'Height_Metric',
		records = { 'height', 'speed', 'length', 'inversions' },
	},
	rides = {
		table = 'Rides', kind = 'ride', label = 'Rides',
		noun = 'ride', nouns = 'rides', column = 'Ride',
		typeColumn = 'Category1',
		records = { 'height', 'speed' },
		mostAtPark = true,
	},
	['water slides'] = {
		table = 'Water_Slides', kind = 'slide', label = 'Water slides',
		noun = 'water slide', nouns = 'water slides', column = 'Slide',
		typeColumn = 'Category1',
		records = { 'length', 'height' },
		mostAtPark = true,
	},
}
local TYPE_ORDER = { 'coasters', 'rides', 'water slides' }

--- Rows asked of each table. A busy year is a little over 400 rides.
local FETCH = 5000

--- Rows a table shows before "Show all".
local ROWS_SHOWN = 10

--- A country with fewer openings than this folds into Elsewhere.
local OWN_SECTION_AT = 8

--- Records rows read per measure, before moved ones are dropped.
local RECORD_FETCH = 20
local RECORDS_SHOWN = 3

--- Photo cards shown before "Show all".
local STRIP = 8

--- A park that closed at least this many in a year gets a sentence.
local CLOSURE_CLUSTER = 5

--- Years either side in the year switcher.
local YEAR_SPAN = 3

--- Every year and every type on one page; the year switcher ends with it.
local HUB_TITLE = 'Attractions by year'

--- How a Country value reads as a heading.
local COUNTRY_NAMES = {
	USA = 'United States', UK = 'United Kingdom', UAE = 'United Arab Emirates',
	ship = 'Cruise ships',
}

--- Countries a sentence names with "the".
local WITH_THE = {
	['United States'] = true, ['United Kingdom'] = true, ['United Arab Emirates'] = true,
	Netherlands = true, ['Czech Republic'] = true, Philippines = true,
}

--------------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------------

local function plain(value)
	if value == nil or value == '' then return nil end
	return cargoUtils.cleanName(value)
end

local function countryName(value)
	local name = plain(value)
	if not name then return 'Unknown' end
	return COUNTRY_NAMES[name] or lang:ucfirst(name)
end

local function count(n, noun, nouns)
	return lang:formatNum(n) .. ' ' .. (n == 1 and noun or nouns)
end

local function isApprox(precision)
	return precision == nil or precision == '' or tonumber(precision) == 3
end

--- 7 Apr, Apr, or 2023: the finest unit the date claims.
local function dateText(date, precision)
	if not date or date == '' then return '' end
	local n = tonumber(precision)
	if n == 1 or n == 0 then return lang:formatDate('j M', date) end
	if n == 2 then return lang:formatDate('M', date) end
	return lang:formatDate('Y', date)
end

--- Sorts firm dates before year-only ones, then by date.
local function dateKey(date, precision)
	return (isApprox(precision) and '1' or '0') .. (date or '')
end

local function yearOf(date)
	return date and tonumber(date:sub(1, 4)) or nil
end

--- Years from opening to closing, and whether that is only the least it can
--- be: an opening known as "1971 or earlier" ran at least from 1971.
local function runLength(opened, openedLatest, closed)
	local from, atLeast = yearOf(opened), false
	if not from and openedLatest then from, atLeast = yearOf(openedLatest), true end
	local to = yearOf(closed)
	if not (from and to) then return nil, false end
	return math.max(0, to - from), atLeast
end

--- "12 years", or "52+ years" when that is the least it ran.
local function ranText(n, atLeast)
	return lang:formatNum(n) .. (atLeast and '+' or '') .. ((n == 1 and not atLeast) and ' year' or ' years')
end

--- The year the page is read in. The parser cache expires daily, so a page
--- turns from announced to opened within a day of the new year.
local function currentYear()
	return tonumber(os.date('!%Y'))
end

local function link(page, name)
	if not page then return name or '' end
	if name and name ~= '' and name ~= page then
		return '[[' .. page .. '|' .. name .. ']]'
	end
	return '[[' .. page .. ']]'
end

--- "Sandusky, Ohio": Location, then State where Location does not already
--- say it, with the country dropped from the end -- the heading says that.
local function whereText(location, state, country)
	local parts = {}
	local loc = plain(location)
	local st = plain(state)
	local co = plain(country)
	if loc then
		if co then
			loc = loc:gsub(',%s*' .. co:gsub('%p', '%%%0') .. '$', '')
			if COUNTRY_NAMES[co] then
				loc = loc:gsub(',%s*' .. COUNTRY_NAMES[co]:gsub('%p', '%%%0') .. '$', '')
			end
		end
		table.insert(parts, loc)
	end
	if st and not (loc and loc:find(st, 1, true)) then table.insert(parts, st) end
	return table.concat(parts, ', ')
end

--- "a", "a and b", "a, b and c".
local function listText(items)
	if #items == 0 then return '' end
	if #items == 1 then return items[1] end
	return table.concat(items, ', ', 1, #items - 1) .. ' and ' .. items[#items]
end

--------------------------------------------------------------------------------
-- Model
--------------------------------------------------------------------------------

local announcedModel

--- Where an attraction is, as the row shows it: a park links, anything else is
--- text. `key` groups rows under one place.
local function placeOf(park, owner, location, state, country)
	local where = Travelling.classify(park, owner, location)
	local place = { kind = where.kind, showman = where.owner, sub = whereText(location, state, country) }
	if where.kind == 'park' or (where.kind == 'storage' and where.park) then
		place.key = 'park:' .. where.park
		place.text = park
		place.linked = true
	elseif where.kind == 'travelling' then
		place.key = 'showman:' .. (where.owner or '')
		place.text = where.owner or 'Travelling'
		place.sub = countryName(country)
	else
		local text = where.venue or where.place or 'Standalone'
		place.key = 'place:' .. text
		place.text = text
		if text == where.place then place.sub = '' end
	end
	return place
end

local function fieldsFor(tableName)
	local columns = Scope.entry(tableName).columns
	local out = {}
	for _, col in ipairs({ 'Owner', 'Manufacturer', 'Category1', 'Height_Metric', 'Status' }) do
		if columns[col] then table.insert(out, col) end
	end
	return out
end

local function attraction(row, spec)
	local extra = row.extra or {}
	local owner = extra.Owner
	return {
		page = row.page,
		name = row.name or row.page,
		date = row.date,
		precision = row.precision,
		opened = row.opened,
		openedLatest = row.openedLatest,
		country = countryName(row.country),
		countryRaw = plain(row.country),
		maker = extra.Manufacturer ~= '' and extra.Manufacturer or nil,
		type = spec.typeColumn and cargoUtils.categoryText(extra[spec.typeColumn]) or nil,
		height = tonumber(extra.Height_Metric),
		status = extra.Status and extra.Status ~= '' and mw.text.trim(extra.Status):lower() or nil,
		image = row.image,
		place = placeOf(row.park, owner, row.location, row.state, row.country),
	}
end

--- Where a moved attraction came from, from its latest stint. The country is
--- named only where it differs from where the attraction is now.
local function cameFrom(stint, currentCountry)
	if not stint then return nil end
	local place = placeOf(stint.park, stint.owner, stint.location, stint.state, stint.country)
	local country = plain(stint.country) and countryName(stint.country) or nil
	if country == currentCountry then country = nil end
	if place.kind == 'unknown' then
		place.text, place.sub, place.unknown = 'Not recorded', '', true
	elseif place.kind == 'travelling' then
		place.sub = 'Travelling' .. (country and (', ' .. country) or '')
	elseif country then
		place.sub = place.sub == '' and country or (place.sub .. ', ' .. country)
	end
	return place
end

local function byDate(a, b)
	local ka, kb = dateKey(a.date, a.precision), dateKey(b.date, b.precision)
	if ka ~= kb then return ka < kb end
	return (a.name or '') < (b.name or '')
end

--- Counts by month, for the chart. A year-only date has no month and is
--- counted apart rather than in January.
local function byMonth(items)
	local months, yearOnly = {}, 0
	for i = 1, 12 do months[i] = 0 end
	for _, item in ipairs(items) do
		local month = not isApprox(item.precision) and tonumber((item.date or ''):sub(6, 7)) or nil
		if month and months[month] then
			months[month] = months[month] + 1
		else
			yearOnly = yearOnly + 1
		end
	end
	return months, yearOnly
end

--- A year still to come: what is announced to open, from Opening. Nothing has
--- moved, closed or been renamed, so the model is the new list and its
--- counts, in the shape newRides draws.
announcedModel = function(m, scope)
	local rows = Milestones.forScope(scope, {
		event = 'opening', inYear = m.year, tables = { m.spec.table },
		order = 'asc', fetch = FETCH, fields = fieldsFor, safe = true,
	})
	local c = { announced = 0, atParks = 0, travelling = 0, alone = 0 }
	m.counts, m.fresh, m.road, m.dated = c, {}, {}, {}
	local byStatus, statuses = {}, {}
	for _, row in ipairs(rows) do
		local item = attraction(row, m.spec)
		c.announced = c.announced + 1
		if item.place.kind == 'park' then c.atParks = c.atParks + 1
		elseif item.place.kind == 'travelling' then c.travelling = c.travelling + 1
		else c.alone = c.alone + 1 end
		table.insert(item.place.kind == 'travelling' and m.road or m.fresh, item)
		if not isApprox(item.precision) then table.insert(m.dated, item) end
		-- Counted raw: the page says what the articles say.
		local status = item.status
		if status then
			if not byStatus[status] then
				byStatus[status] = { label = status, n = 0 }
				table.insert(statuses, byStatus[status])
			end
			byStatus[status].n = byStatus[status].n + 1
		end
	end
	table.sort(statuses, function(a, b)
		if a.n ~= b.n then return a.n > b.n end
		return a.label < b.label
	end)
	table.sort(m.dated, byDate)
	m.statuses = statuses
	-- Nothing has opened; the chart is all still due.
	m.months, m.yearOnly = byMonth({})
	m.due, m.dueYearOnly = byMonth(rows)
	m.renames, m.closed, m.records = {}, {}, {}
	return m
end

--- Everything the page says, gathered before anything is drawn.
---
--- @param year number
--- @param typeKey string  'coasters', 'rides' or 'water slides'
--- @param opts table|nil  `today`, the current year; defaults to the clock's
--- @return table
function p.model(year, typeKey, opts)
	checkType('Module:YearInReview.model', 1, year, 'number')
	checkType('Module:YearInReview.model', 2, typeKey, 'string')
	checkType('Module:YearInReview.model', 3, opts, 'table', true)
	local spec = TYPES[typeKey]
	if not spec then error('Module:YearInReview: unknown type ' .. typeKey) end

	local scope = Scope.new()
	local today = (opts and opts.today) or currentYear()
	local m = { year = year, typeKey = typeKey, spec = spec, today = today, future = year > today }
	if m.future then return announcedModel(m, scope) end

	-- Parks are the year page's, not this one's: attractions only, and none
	-- folded into a park's opening day.
	local rows = Milestones.forScope(scope, {
		event = 'opened', inYear = year, tables = { spec.table },
		order = 'asc', fetch = FETCH, fields = fieldsFor, safe = true,
	})

	local pages = {}
	for _, row in ipairs(rows) do table.insert(pages, row.page) end
	local history = Provenance.previousLocations(pages, { safe = true })

	m.counts = { opened = 0, atParks = 0, travelling = 0, alone = 0,
		moved = 0, movedToPark = 0, movedOnRoad = 0, closed = 0 }
	m.fresh, m.road, m.movedIn, m.movedRoad = {}, {}, {}, {}
	m.movedPages = {}

	local function tally(item)
		local c = m.counts
		if item.moved then
			c.moved = c.moved + 1
			if item.place.kind == 'travelling' then
				c.movedOnRoad = c.movedOnRoad + 1
			else
				c.movedToPark = c.movedToPark + 1
			end
		else
			c.opened = c.opened + 1
			if item.place.kind == 'park' then c.atParks = c.atParks + 1
			elseif item.place.kind == 'travelling' then c.travelling = c.travelling + 1
			else c.alone = c.alone + 1 end
		end
	end

	local function withHistory(item)
		local h = history[item.page]
		if h then
			item.moved = true
			item.from = cameFrom(h.latest, item.country)
			local was = h.latest and plain(h.latest.name)
			if was and was ~= plain(item.name) then item.was = was end
			m.movedPages[item.page] = true
		end
		return item
	end

	for _, row in ipairs(rows) do
		local item = withHistory(attraction(row, spec))
		tally(item)
		if item.moved then
			table.insert(item.place.kind == 'travelling' and m.movedRoad or m.movedIn, item)
		elseif item.place.kind == 'travelling' then
			table.insert(m.road, item)
		else
			table.insert(m.fresh, item)
		end
	end

	table.sort(m.road, byDate)
	table.sort(m.movedIn, byDate)
	table.sort(m.movedRoad, byDate)

	-- Most new at one park, from every new one including those on park cards.
	if spec.mostAtPark then
		local byPark, order = {}, {}
		local function add(item, text, sub)
			if item.moved or item.place.kind ~= 'park' then return end
			local key = item.place.key
			if not byPark[key] then
				byPark[key] = { text = text, sub = sub, n = 0, page = key:sub(6) }
				table.insert(order, key)
			end
			byPark[key].n = byPark[key].n + 1
		end
		for _, item in ipairs(m.fresh) do add(item, item.place.text, item.place.sub) end
		local ranked = {}
		for _, key in ipairs(order) do
			if byPark[key].n >= 2 then table.insert(ranked, byPark[key]) end
		end
		table.sort(ranked, function(a, b)
			if a.n ~= b.n then return a.n > b.n end
			return a.text < b.text
		end)
		m.mostAtPark = {}
		for i = 1, math.min(RECORDS_SHOWN, #ranked) do table.insert(m.mostAtPark, ranked[i]) end
	end

	-- Biggest, from Records over the year's scope, minus the ones that moved.
	m.records = {}
	for _, measure in ipairs(Records.forScope(Scope.new({ year = year }), {
		table = spec.table, measures = spec.records, lifecycle = 'any', limit = RECORD_FETCH,
	})) do
		local kept = {}
		for _, entry in ipairs(measure.entries) do
			if not m.movedPages[entry.page] and #kept < RECORDS_SHOWN then
				table.insert(kept, entry)
			end
		end
		if #kept > 0 then
			table.insert(m.records, { key = measure.key, label = measure.label, unit = measure.unit, entries = kept })
		end
	end

	-- Every attraction that opened for the first time, wherever it is listed.
	local new = {}
	for _, item in ipairs(m.fresh) do table.insert(new, item) end
	for _, item in ipairs(m.road) do table.insert(new, item) end

	m.months, m.yearOnly = byMonth(new)

	-- One photo per page, in one batch: the new attractions, the record
	-- holders, and the parks on cards.
	local wanted, asked = {}, {}
	local function want(page, image, kind)
		if page and not asked[page] then
			asked[page] = true
			table.insert(wanted, { page = page, image = image, kind = kind })
		end
	end
	for _, item in ipairs(new) do want(item.page, item.image, 'attraction') end
	for _, measure in ipairs(m.records) do
		for _, entry in ipairs(measure.entries) do want(entry.page, entry.image, 'attraction') end
	end
	for _, park in ipairs(m.mostAtPark or {}) do want(park.page, nil, 'park') end
	m.photos = LeadImage.forRows(wanted, { rescue = true })

	-- The photo strip, picked by rule rather than by hand: one per month, the
	-- first opening known to the day that has a photo, one per park. A thin
	-- year fills up from the rest in date order, still one per park.
	m.photographed = {}
	for _, item in ipairs(new) do
		if m.photos[item.page] then table.insert(m.photographed, item) end
	end
	table.sort(m.photographed, byDate)
	local picked, months, parksUsed = {}, {}, {}
	local function pick(item)
		picked[item] = true
		parksUsed[item.place.key] = true
	end
	for _, item in ipairs(m.photographed) do
		local month = item.date and item.date:sub(6, 7)
		local firm = (tonumber(item.precision) or 3) <= 1
		if firm and not months[month] and not parksUsed[item.place.key] then
			months[month] = true
			pick(item)
		end
	end
	local chosen = 0
	for _ in pairs(picked) do chosen = chosen + 1 end
	for _, item in ipairs(m.photographed) do
		if chosen >= STRIP then break end
		if not picked[item] and not parksUsed[item.place.key] then
			pick(item)
			chosen = chosen + 1
		end
	end
	m.strip, m.stripRest = {}, {}
	for _, item in ipairs(m.photographed) do
		if picked[item] and #m.strip < STRIP then
			table.insert(m.strip, item)
		else
			table.insert(m.stripRest, item)
		end
	end

	-- Renamed at the same location.
	m.renames = {}
	for _, r in ipairs(Provenance.renames({ year = year, table = spec.table, safe = true })) do
		table.insert(m.renames, {
			page = r.page, name = r.name, date = r.date, precision = r.precision,
			previous = r.previous,
			place = placeOf(r.park, r.owner, r.location, r.state, r.country),
			country = countryName(r.country),
		})
	end

	-- Closed, longest-running first.
	m.closed = {}
	for _, row in ipairs(Milestones.forScope(scope, {
		event = 'closed', inYear = year, tables = { spec.table },
		order = 'asc', fetch = FETCH, fields = fieldsFor, safe = true,
	})) do
		local item = attraction(row, spec)
		item.ran, item.ranAtLeast = runLength(item.opened, item.openedLatest, item.date)
		table.insert(m.closed, item)
	end
	table.sort(m.closed, function(a, b)
		if (a.ran ~= nil) ~= (b.ran ~= nil) then return a.ran ~= nil end
		if a.ran and a.ran ~= b.ran then return a.ran > b.ran end
		return byDate(a, b)
	end)
	m.counts.closed = #m.closed

	-- A park that removed a cluster gets a sentence.
	local closedAt, top = {}, nil
	for _, item in ipairs(m.closed) do
		if item.place.linked then
			local key = item.place.key
			closedAt[key] = closedAt[key] or { text = item.place.text, n = 0 }
			closedAt[key].n = closedAt[key].n + 1
			if not top or closedAt[key].n > top.n then top = closedAt[key] end
		end
	end
	if top and top.n >= CLOSURE_CLUSTER then m.closureCluster = top end

	-- This year's Opening rows have not opened yet; the chart stacks them on
	-- what has.
	if year == today then
		local due = Milestones.forScope(scope, {
			event = 'opening', inYear = year, tables = { spec.table }, fetch = FETCH, safe = true,
		})
		m.counts.due = #due
		m.due, m.dueYearOnly = byMonth(due)
	end

	return m
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------

--- The attractions browser for each page family. Every count on the page links
--- into it, filtered, for the full list: the page answers "what happened", the
--- browser lists it.
local BROWSER = { coasters = 'Coasters', rides = 'Rides', ['water slides'] = 'Water_slides' }

--- A link into the browser. `query` adds to the page's base; external-link
--- syntax in plainlinks, as Module:CountryPage writes its browser links.
local function browse(m, query, text)
	local q = {}
	for k, v in pairs(query or {}) do q[k] = v end
	return '<span class="plainlinks">[' .. tostring(mw.uri.fullUrl(BROWSER[m.typeKey], q))
		.. ' ' .. text .. ']</span>'
end

--- The year's openings as the browser filters them: Opened in the year, and
--- whether it has stood anywhere before.
local function openedQuery(m, moved, extra)
	local q = { opened_min = m.year, opened_max = m.year, moved = moved, sort = 'opened-asc' }
	for k, v in pairs(extra or {}) do q[k] = v end
	return q
end

--- The year's new attractions as the browser filters them: first openings, or
--- for a year still to come, what is announced for it.
local function newQuery(m, extra)
	if not m.future then return openedQuery(m, 'no', extra) end
	local q = { opening_min = m.year, opening_max = m.year, sort = 'opening-asc' }
	for k, v in pairs(extra or {}) do q[k] = v end
	return q
end

--- What is announced for this year and not yet open.
local function dueQuery(m)
	return { opening_min = m.year, opening_max = m.year, sort = 'opening-asc' }
end

local function yearTitle(year, typeKey)
	return tostring(year) .. ' in ' .. typeKey
end

--- A heading with a count on its right. The heading stays wikitext, so it
--- keeps its place in the contents and its anchor.
local function head(level, title, aside, lead)
	local marks = string.rep('=', level)
	local heading = marks .. ' ' .. title .. ' ' .. marks
	if (not aside or aside == '') and not lead then return '\n' .. heading .. '\n' end
	return '\n<div class="cp-yir__head">' .. (lead or '') .. '\n' .. heading .. '\n'
		.. tostring(mw.html.create('span'):addClass('cp-yir__head-aside'):wikitext(aside))
		.. '</div>\n'
end

--- The year and type switchers: t-pagenav, because each option is another page.
local function navigation(m)
	local nav = mw.html.create('div'):addClass('cp-yir__nav')

	-- The option is the span and the link sits inside it. A page not yet
	-- written is a normal red link, as anywhere else on the wiki.
	local function pagenav(label, options)
		local block = nav:tag('div'):addClass('t-pagenav')
		block:tag('span'):addClass('t-pagenav__label'):wikitext(label)
		local list = block:tag('span'):addClass('t-pagenav__list'):attr('role', 'group')
			:attr('aria-label', label)
		for _, o in ipairs(options) do
			if o.current then
				list:tag('span'):addClass('t-pagenav__opt t-pagenav__opt--current')
					:attr('aria-current', 'page'):wikitext(o.text)
					:tag('span'):addClass('t-visually-hidden'):wikitext(' (current page)')
			else
				list:tag('span'):addClass('t-pagenav__opt'):wikitext('[[' .. o.title .. '|' .. o.text .. ']]')
			end
		end
		return block
	end

	local years = {}
	for y = m.year - YEAR_SPAN, m.year + YEAR_SPAN do
		local title = yearTitle(y, m.typeKey)
		table.insert(years, { text = tostring(y), title = title, current = y == m.year })
	end
	table.insert(years, { text = 'All years', title = HUB_TITLE })
	pagenav('Year', years)

	local types = {}
	for _, key in ipairs(TYPE_ORDER) do
		local title = yearTitle(m.year, key)
		table.insert(types, { text = TYPES[key].label, title = title, current = key == m.typeKey })
	end
	local typeNav = pagenav('Type', types)
	typeNav:tag('span'):addClass('cp-yir__everything')
		:wikitext('[[' .. m.year .. '|Everything in ' .. m.year .. ']]')
	return tostring(nav)
end

--- Said only when there is nothing else to say: the tiles carry the counts.
local function emptyNote(m)
	local c = m.counts
	if m.future then
		if c.announced > 0 then return nil end
		return 'Nothing is announced for ' .. m.spec.nouns .. ' in ' .. m.year .. ' yet.'
	end
	if c.opened == 0 and c.moved == 0 and c.closed == 0 and #m.renames == 0 then
		return 'Nothing is recorded for ' .. m.spec.nouns .. ' in ' .. m.year .. ' yet.'
	end
	return nil
end

--- The four counts, each linking to its full list.
local function tiles(m)
	local spec, c = m.spec, m.counts
	local strip = mw.html.create('div'):addClass('cp-yir__tiles')
	local function parts(list)
		local out = {}
		for _, pair in ipairs(list) do
			if pair[1] > 0 then table.insert(out, lang:formatNum(pair[1]) .. ' ' .. pair[2]) end
		end
		return table.concat(out, ' · ')
	end
	local function tile(n, label, detail, link, more)
		local t = strip:tag('div'):addClass('cp-yir__tile')
		t:tag('div'):addClass('cp-yir__tile-rule cp-yir__tile-rule--' .. spec.kind)
		t:tag('div'):addClass('cp-yir__tile-number'):wikitext(lang:formatNum(n))
		t:tag('div'):addClass('cp-yir__tile-label'):wikitext(label)
		if detail and detail ~= '' then t:tag('div'):addClass('cp-yir__tile-detail'):wikitext(detail) end
		if more then t:tag('div'):addClass('cp-yir__tile-detail'):wikitext(more) end
		if link and n > 0 then t:tag('div'):addClass('cp-yir__tile-link'):wikitext(link) end
	end

	if m.future then
		local statuses = {}
		for _, s in ipairs(m.statuses) do table.insert(statuses, { s.n, s.label }) end
		tile(c.announced, 'Announced to open', parts(statuses),
			browse(m, newQuery(m), 'Browse all ' .. lang:formatNum(c.announced) .. ' →'))
		local dated = {}
		for i = 1, math.min(3, #m.dated) do
			local item = m.dated[i]
			table.insert(dated, link(item.page, item.name) .. ', ' .. dateText(item.date, item.precision))
		end
		if #m.dated > 3 then table.insert(dated, lang:formatNum(#m.dated - 3) .. ' more') end
		tile(#m.dated, 'With a date so far', listText(dated))
		return tostring(strip)
	end

	tile(c.opened, 'Opened for the first time',
		parts({ { c.atParks, 'at parks' }, { c.travelling, 'travelling' }, { c.alone, 'standalone' } }),
		browse(m, openedQuery(m, 'no'), 'Browse all ' .. lang:formatNum(c.opened) .. ' →'),
		(c.due or 0) > 0 and browse(m, dueQuery(m), lang:formatNum(c.due) .. ' still due this year') or nil)
	tile(c.moved, 'Moved to a new home',
		parts({ { c.movedToPark, 'to a park' }, { c.movedOnRoad, 'changed showman' } }),
		browse(m, openedQuery(m, 'yes'), 'Browse all ' .. lang:formatNum(c.moved) .. ' →'))
	local closedDetail
	if m.closureCluster then
		closedDetail = lang:formatNum(m.closureCluster.n) .. ' of them at '
			.. cargoUtils.cleanName(m.closureCluster.text)
	end
	tile(c.closed, 'Closed', closedDetail,
		browse(m, { closed_min = m.year, closed_max = m.year, sort = 'closed-asc' },
			'Browse all ' .. lang:formatNum(c.closed) .. ' →'))
	tile(#m.renames, 'Renamed', #m.renames > 0 and 'at the same park' or nil,
		#m.renames > 0 and '[[#Also in ' .. m.year .. '|See them below]]' or nil)
	return tostring(strip)
end

--- "Show all" as a native <details>, through Extension:Details: a raw
--- <details> from mw.html is escaped by the sanitiser and prints as text.
local function moreDetails(content, showText, hideText, class)
	return Details.getWikitext({
		summary = {
			content = '<span class="cp-yir__more-show">' .. showText .. '</span>'
				.. '<span class="cp-yir__more-hide">' .. hideText .. '</span>',
		},
		details = { content = content, class = 'cp-yir__more' .. (class and (' ' .. class) or ''), open = false },
	})
end

--- A photo box linking to its page, or the placeholder holding its space. alt
--- is empty: the name beside the photo is its accessible name.
local function photoBox(parent, class, file, page, width)
	local box = parent:tag('div'):addClass(class)
	if file and page then
		box:wikitext('[[' .. file .. '|' .. width .. 'px|alt=|link=' .. page .. ']]')
	else
		box:addClass('t-photo-placeholder')
	end
	return box
end

--- A country's flag, as the rankings show it: {{Flag}} only where the file
--- exists, checked once per country, so a missing file is left out rather
--- than drawn as a red link on every row.
local flagCache = {}
local function flag(country)
	if not country or country == '' then return nil end
	if flagCache[country] == nil then
		local t = mw.title.new('File:' .. country .. '.svg')
		flagCache[country] = (t and t.exists) and true or false
	end
	if not flagCache[country] then return nil end
	return '<span class="cp-yir__flag">'
		.. mw.getCurrentFrame():expandTemplate{ title = 'Flag', args = { country } } .. '</span>'
end

--- Bars over one shared axis, one row per type. The count sits on every bar,
--- so the fill is never the only thing saying how many, and a row of more
--- than one names its type in words. Each row is scaled to its own largest
--- bar: the row's shape is the question, and the count says how many.
---
--- @param axis table  one `{ text, note, major }` per column; `major` marks
---   a landmark, such as a decade, for the eye to find while scrolling
--- A row's `due` is what has not opened yet: hatched, stacked on the opened
--- bar, its count lighter and above the opened one, as the stack reads.
---
--- @param rows table  `{ kind, counts, due, label, aside }`; `label` only
---   where the heading does not already name the one type
--- @param opts table|nil  `side` (html beside the plot), `foot`, `class`;
---   `scroll`, the plot's accessible name, makes a long axis a strip that
---   scrolls sideways and opens on its last column; `dueLabel`, the key's
---   word for the hatched part
--- @return string  '' when every row is empty
function p.chart(axis, rows, opts)
	opts = opts or {}
	local shown, anyOpened, anyDue = {}, false, false
	for _, row in ipairs(rows) do
		local max = 0
		for i = 1, #axis do
			local opened, due = row.counts[i] or 0, row.due and row.due[i] or 0
			if opened > 0 then anyOpened = true end
			if due > 0 then anyDue = true end
			if opened + due > max then max = opened + due end
		end
		if max > 0 then table.insert(shown, { row = row, max = max }) end
	end
	if #shown == 0 then return '' end

	local card = mw.html.create('div'):addClass('cp-yir__chart')
	if #shown > 1 then card:addClass('cp-yir__chart--rows') end
	if opts.class then card:addClass(opts.class) end
	local plot = card:tag('div'):addClass('cp-yir__chart-plot')
	local body = plot
	if opts.scroll then
		card:addClass('cp-yir__chart--scroll')
		-- Focusable, so the keyboard can scroll it too.
		body = plot:tag('div'):addClass('cp-yir__scroll')
			:attr('tabindex', '0'):attr('role', 'region'):attr('aria-label', opts.scroll)
			:tag('div'):addClass('cp-yir__scroll-body')
	end
	-- Stacked rows are shorter; the fill leaves room above it for its count.
	local reach = #shown > 1 and 70 or 80
	for _, s in ipairs(shown) do
		local row = body:tag('div'):addClass('cp-yir__chart-row')
		if s.row.label then
			local label = row:tag('div'):addClass('cp-yir__chart-label')
			label:tag('span'):addClass('cp-yir__chart-name'):wikitext(s.row.label)
			if s.row.aside then label:tag('span'):addClass('cp-yir__chart-aside'):wikitext(s.row.aside) end
		end
		local bars = row:tag('div'):addClass('cp-yir__bars')
		for i in ipairs(axis) do
			local n, due = s.row.counts[i] or 0, s.row.due and s.row.due[i] or 0
			local bar = bars:tag('div'):addClass('cp-yir__bar')
			if due > 0 then
				bar:tag('span'):addClass('cp-yir__bar-n cp-yir__bar-n--due'):wikitext(lang:formatNum(due))
			end
			if n > 0 then
				bar:tag('span'):addClass('cp-yir__bar-n'):wikitext(lang:formatNum(n))
			end
			if due > 0 then
				bar:tag('span'):addClass('cp-yir__bar-fill cp-yir__bar-fill--due cp-yir__bar-fill--' .. s.row.kind)
					:css('height', string.format('%.1f%%', due / s.max * reach))
			end
			if n > 0 then
				bar:tag('span'):addClass('cp-yir__bar-fill cp-yir__bar-fill--' .. s.row.kind)
					:css('height', string.format('%.1f%%', n / s.max * reach))
			end
		end
	end
	local labels = body:tag('div'):addClass('cp-yir__axis')
	for _, col in ipairs(axis) do
		local label = labels:tag('span'):wikitext(col.text)
		if col.major then label:addClass('cp-yir__axis-major') end
		if col.note then label:tag('span'):addClass('cp-yir__axis-note'):wikitext(col.note) end
	end
	-- The key, only where two fills need telling apart: each mark beside its
	-- word, in neutral, since the fill style is the question, not the type.
	if anyDue then
		local key = plot:tag('div'):addClass('cp-yir__chart-key')
		if anyOpened then
			local item = key:tag('span'):addClass('cp-yir__chart-key-item')
			item:tag('span'):addClass('cp-yir__chart-key-mark')
			item:wikitext('Opened')
		end
		local item = key:tag('span'):addClass('cp-yir__chart-key-item')
		item:tag('span'):addClass('cp-yir__chart-key-mark cp-yir__chart-key-mark--due')
		item:wikitext(opts.dueLabel or 'Still due')
	end
	if opts.foot then plot:tag('p'):addClass('cp-yir__sub cp-yir__chart-foot'):wikitext(opts.foot) end
	if opts.side then card:tag('div'):addClass('cp-yir__chart-side'):wikitext(opts.side) end
	return tostring(card)
end

--- Jan to Dec of one year.
local function monthAxis(year)
	local axis = {}
	for i = 1, 12 do
		axis[i] = { text = lang:formatDate('M', string.format('%d-%02d-01', year, i)) }
	end
	return axis
end

--- The type page's chart: one row, the heading names it. Dates known only to
--- the year have no month; they are a number beside the bars, not a bar, so a
--- big unknown does not flatten the season.
local function monthChart(m)
	local side = {}
	local function aside(n, text)
		if (n or 0) == 0 then return end
		local block = mw.html.create('div')
		block:tag('div'):addClass('cp-yir__tile-number'):wikitext(lang:formatNum(n))
		block:tag('div'):wikitext(text)
		table.insert(side, tostring(block))
	end
	aside(m.yearOnly, 'with no month recorded')
	aside(m.dueYearOnly, m.future and 'with no month announced' or 'still due, with no month announced')
	return p.chart(monthAxis(m.year), { { kind = m.spec.kind, counts = m.months, due = m.due } }, {
		side = #side > 0 and table.concat(side) or nil,
		dueLabel = m.future and 'Announced' or nil,
	})
end

local function photoCards(parent, m, items)
	for _, item in ipairs(items) do
		local card = parent:tag('div'):addClass('cp-yir__pcard')
		photoBox(card, 'cp-yir__photo', m.photos[item.page], item.page, 480)
		local body = card:tag('div'):addClass('cp-yir__pcard-body')
		body:tag('span'):addClass('cp-yir__pcard-name'):wikitext(link(item.page, item.name))
		local where = item.place.kind == 'travelling' and item.place.text or plain(item.place.text)
		body:tag('span'):addClass('cp-yir__sub')
			:wikitext((where and (where .. ' · ') or '') .. dateText(item.date, item.precision))
	end
end

--- The strip alone: the rest are the browser's to list.
local function pictures(m)
	if #m.strip == 0 then return '' end
	local out = mw.html.create('div'):addClass('cp-yir__strip')
	photoCards(out, m, m.strip)
	return tostring(out)
end

--- Counts of the year's new attractions by one key, largest first.
--- `keysOf(item)` answers the keys an item counts under, and a label for each.
local function tallyBy(items, keysOf)
	local byKey, order = {}, {}
	for _, item in ipairs(items) do
		for _, k in ipairs(keysOf(item)) do
			if not byKey[k.key] then
				byKey[k.key] = { key = k.key, label = k.label, n = 0 }
				table.insert(order, byKey[k.key])
			end
			byKey[k.key].n = byKey[k.key].n + 1
		end
	end
	table.sort(order, function(a, b)
		if a.n ~= b.n then return a.n > b.n end
		return a.key < b.key
	end)
	return order
end

--- A card of the five largest, each a bar and its count. The name links to its
--- own article; the count is the link into the browser, filtered to it, as on
--- the country pages' manufacturer ranking.
local RANKED = 5
local function rankedCard(parent, m, title, rows, nameOf, queryOf, footer)
	if #rows == 0 then return end
	local card = parent:tag('div'):addClass('cp-yir__card')
	card:tag('div'):addClass('cp-yir__card-title'):wikitext(title)
	local max = rows[1].n
	for i = 1, math.min(RANKED, #rows) do
		local r = rows[i]
		local line = card:tag('div'):addClass('cp-yir__rank')
		line:tag('span'):addClass('cp-yir__rank-name'):wikitext(nameOf(r))
		line:tag('span'):addClass('cp-yir__rank-track')
			:tag('span'):addClass('cp-yir__rank-fill cp-yir__rank-fill--' .. m.spec.kind)
				:css('width', string.format('%.1f%%', r.n / max * 100))
		line:tag('span'):addClass('cp-yir__rank-n'):wikitext(browse(m, queryOf(r), lang:formatNum(r.n)))
	end
	if footer then card:tag('div'):addClass('cp-yir__card-foot'):wikitext(footer) end
	return card
end

--- Where the year's new ones opened, who built them, and what they were.
local function newRides(m)
	local spec, c = m.spec, m.counts
	local new = {}
	for _, item in ipairs(m.fresh) do table.insert(new, item) end
	for _, item in ipairs(m.road) do table.insert(new, item) end
	if #new == 0 then return '' end

	local grid = mw.html.create('div'):addClass('cp-yir__cards')

	local countries = tallyBy(new, function(item)
		return item.countryRaw and { { key = item.countryRaw, label = item.country } } or {}
	end)
	local where = rankedCard(grid, m, 'Where', countries, function(r)
		return (flag(r.key) or '') .. '[[' .. r.key .. '|' .. r.label .. ']]'
	end, function(r) return newQuery(m, { country = r.key }) end,
		#countries > RANKED and (lang:formatNum(#countries) .. ' countries in all') or nil)
	if where then
		local split = where:tag('div'):addClass('cp-yir__split')
		local function part(n, label, link)
			if n == 0 then return end
			local cell = split:tag('div')
			cell:tag('span'):addClass('cp-yir__split-n'):wikitext(link or lang:formatNum(n))
			cell:tag('span'):addClass('cp-yir__sub'):wikitext(label)
		end
		part(c.atParks, 'at parks')
		part(c.travelling, 'on the road',
			browse(m, newQuery(m, { travelling = 1 }), lang:formatNum(c.travelling)))
		part(c.alone, 'standalone')
	end

	local makers = tallyBy(new, function(item)
		local out = {}
		for _, t in ipairs(cargoUtils.extractLinkTargets(item.maker)) do
			table.insert(out, { key = t, label = cargoUtils.cleanName(t) })
		end
		return out
	end)
	rankedCard(grid, m, 'Manufacturers', makers, function(r) return '[[' .. r.key .. '|' .. r.label .. ']]' end,
		function(r) return newQuery(m, { manufacturer = r.key }) end,
		#makers > RANKED and (lang:formatNum(#makers) .. ' manufacturers in all') or nil)

	if spec.typeColumn then
		local types = tallyBy(new, function(item)
			return item.type and { { key = item.type, label = item.type } } or {}
		end)
		rankedCard(grid, m, lang:ucfirst(spec.noun) .. ' types', types, function(r) return '[[' .. r.key .. ']]' end,
			function(r) return newQuery(m, { type = r.key }) end,
			#types > RANKED and (lang:formatNum(#types) .. ' types in all') or nil)
	end
	return tostring(grid)
end

local function figure(value, unit)
	if unit == 'length' or unit == 'speed' then
		return Format.measurement(value, unit, 'metric')
	end
	return Format.trim(value)
end

local function biggest(m)
	local cards = {}
	for _, measure in ipairs(m.records) do
		local card = { title = measure.label, rows = {} }
		for _, e in ipairs(measure.entries) do
			table.insert(card.rows, {
				page = e.page,
				value = figure(e.value, measure.unit),
				name = link(e.page, e.name),
				sub = plain(e.park) or whereText(e.location, nil, e.country),
			})
		end
		table.insert(cards, card)
	end
	if m.mostAtPark and #m.mostAtPark > 0 then
		local card = { title = 'Most new ' .. m.spec.nouns .. ' at one park', rows = {} }
		for _, park in ipairs(m.mostAtPark) do
			table.insert(card.rows, { page = park.page, value = lang:formatNum(park.n), name = park.text, sub = park.sub })
		end
		table.insert(cards, card)
	end
	if #cards == 0 then return '' end

	local grid = mw.html.create('div'):addClass('cp-yir__cards cp-yir__cards--' .. #cards)
	for _, card in ipairs(cards) do
		local box = grid:tag('div'):addClass('cp-yir__card')
		box:tag('div'):addClass('cp-yir__card-title'):wikitext(card.title)
		for i, row in ipairs(card.rows) do
			local line = box:tag('div'):addClass('cp-yir__big')
			-- Fixed width and always drawn, so the figures line up down the card.
			photoBox(line, 'cp-yir__thumb', m.photos[row.page], row.page, 112)
			line:tag('span'):addClass('cp-yir__big-value' .. (i == 1 and ' cp-yir__big-value--lead' or ''))
				:wikitext(row.value)
			local who = line:tag('span'):addClass('cp-yir__big-name')
			who:wikitext(row.name)
			if row.sub and row.sub ~= '' then
				who:tag('span'):addClass('cp-yir__sub'):wikitext(row.sub)
			end
		end
	end
	return tostring(grid)
end

local function yearRange(previous)
	local from, to = yearOf(previous.start), yearOf(previous.finish)
	if from and to then return from .. '–' .. to end
	if to then return 'until ' .. to end
	if from then return 'from ' .. from end
	return ''
end

--- Moved, closed and renamed, a few lines each.
local CLOSED_SHOWN = 5
local RENAMED_SHOWN = 8
local function alsoInYear(m)
	local spec, c = m.spec, m.counts
	local grid = mw.html.create('div'):addClass('cp-yir__cards')

	if c.moved > 0 then
		local card = grid:tag('div'):addClass('cp-yir__card')
		card:tag('div'):addClass('cp-yir__card-title'):wikitext('Moved')
		local function row(n, text, link)
			if n == 0 then return end
			local line = card:tag('div'):addClass('cp-yir__stat')
			line:tag('span'):addClass('cp-yir__stat-n'):wikitext(lang:formatNum(n))
			local what = line:tag('span'):wikitext(text)
			if link then what:tag('span'):addClass('cp-yir__stat-link'):wikitext(link) end
		end
		row(c.movedToPark, 'moved to a park')
		row(c.movedOnRoad, 'went out with a new showman',
			browse(m, openedQuery(m, 'yes', { travelling = 1 }), 'Browse them →'))
		card:tag('div'):addClass('cp-yir__card-foot')
			:wikitext(browse(m, openedQuery(m, 'yes'), 'All ' .. lang:formatNum(c.moved) .. ' that moved →'))
	end

	if #m.closed > 0 then
		local card = grid:tag('div'):addClass('cp-yir__card')
		card:tag('div'):addClass('cp-yir__card-title'):wikitext('Closed, longest-running first')
		for i = 1, math.min(CLOSED_SHOWN, #m.closed) do
			local item = m.closed[i]
			local line = card:tag('div'):addClass('cp-yir__stat')
			line:tag('span'):addClass('cp-yir__stat-n'):wikitext(item.ran and ranText(item.ran, item.ranAtLeast) or '')
			local what = line:tag('span'):wikitext(link(item.page, item.name))
			what:tag('span'):addClass('cp-yir__sub'):wikitext(plain(item.place.text) or '')
		end
		card:tag('div'):addClass('cp-yir__card-foot')
			:wikitext(browse(m, { closed_min = m.year, closed_max = m.year, sort = 'closed-asc' },
				'All ' .. lang:formatNum(c.closed) .. ' closures →'))
	end

	if #m.renames > 0 then
		local card = grid:tag('div'):addClass('cp-yir__card')
		card:tag('div'):addClass('cp-yir__card-title'):wikitext('Renamed')
		for i = 1, math.min(RENAMED_SHOWN, #m.renames) do
			local item = m.renames[i]
			local line = card:tag('div'):addClass('cp-yir__stat cp-yir__stat--wide')
			local what = line:tag('span'):wikitext(link(item.page, item.name))
			local range = yearRange(item.previous)
			what:tag('span'):addClass('cp-yir__sub'):wikitext('was ' .. (item.previous.name or '')
				.. (range ~= '' and (', ' .. range) or '') .. ' · ' .. (plain(item.place.text) or ''))
		end
		if #m.renames > RENAMED_SHOWN then
			card:tag('div'):addClass('cp-yir__card-foot')
				:wikitext('and ' .. lang:formatNum(#m.renames - RENAMED_SHOWN) .. ' more')
		end
	end
	return tostring(grid)
end

--- The whole page body, as wikitext with HTML blocks between headings.
--- @param m table  from p.model
--- @return string
function p.render(m)
	checkType('Module:YearInReview.render', 1, m, 'table')
	local spec, c = m.spec, m.counts
	local out = {}
	table.insert(out, navigation(m))
	local empty = emptyNote(m)
	if empty then
		table.insert(out, tostring(mw.html.create('p'):addClass('cp-yir__lead'):wikitext(empty)))
		return table.concat(out, '\n')
	end
	table.insert(out, tiles(m))

	if m.future then
		local chart = monthChart(m)
		if chart ~= '' then
			table.insert(out, head(2, 'When they open', 'Announced ' .. spec.nouns .. ' by month'))
			table.insert(out, chart)
		end
		local rides = newRides(m)
		if rides ~= '' then
			table.insert(out, head(2, 'Announced ' .. spec.nouns))
			table.insert(out, rides)
		end
		return table.concat(out, '\n')
	end

	local photos = pictures(m)
	if photos ~= '' then
		table.insert(out, head(2, 'In pictures',
			browse(m, openedQuery(m, 'no'), 'Browse all ' .. lang:formatNum(c.opened) .. ' new ' .. spec.nouns .. ' →')))
		table.insert(out, photos)
	end
	local chart = monthChart(m)
	if chart ~= '' then
		table.insert(out, head(2, 'When they opened', 'New ' .. spec.nouns .. ' by month'
			.. ((m.counts.due or 0) > 0 and ', and what is still due' or '')))
		table.insert(out, chart)
	end
	local rides = newRides(m)
	if rides ~= '' then
		table.insert(out, head(2, 'The new ' .. spec.nouns))
		table.insert(out, rides)
	end
	local big = biggest(m)
	if big ~= '' then
		table.insert(out, head(2, 'Biggest new ' .. spec.nouns))
		table.insert(out, big)
	end
	if c.moved + c.closed + #m.renames > 0 then
		table.insert(out, head(2, 'Also in ' .. m.year))
		table.insert(out, alsoInYear(m))
	end
	return table.concat(out, '\n')
end

--------------------------------------------------------------------------------
-- The year page: every type at once, and the parks
--------------------------------------------------------------------------------

--- What the "2023" page says: per type, how many opened for the first time,
--- moved and closed, by the same rules as the type pages, so its counts are
--- theirs; and the parks that opened and closed. A year still to come counts
--- what is announced, as its type pages do.
--- @param year number
--- @param opts table|nil  `today`, the current year; defaults to the clock's
--- @return table
function p.yearModel(year, opts)
	checkType('Module:YearInReview.yearModel', 1, year, 'number')
	checkType('Module:YearInReview.yearModel', 2, opts, 'table', true)
	local scope = Scope.new()
	local today = (opts and opts.today) or currentYear()
	local future = year > today
	local y = { year = year, types = {}, byPark = {}, today = today, future = future }
	local event = future and 'opening' or 'opened'
	local parkLinks = {}

	for _, key in ipairs(TYPE_ORDER) do
		local spec = TYPES[key]
		local rows = Milestones.forScope(scope, {
			event = event, inYear = year, tables = { spec.table },
			order = 'asc', fetch = FETCH, safe = true,
		})
		local pages = {}
		for _, row in ipairs(rows) do table.insert(pages, row.page) end
		local history = future and {} or Provenance.previousLocations(pages, { safe = true })
		local t = { key = key, spec = spec, new = 0, moved = 0, closed = 0 }
		local new = {}
		for _, row in ipairs(rows) do
			if history[row.page] then
				t.moved = t.moved + 1
			else
				t.new = t.new + 1
				table.insert(new, row)
				-- Counted against the park it opened at, for that park's card,
				-- once the links are resolved below.
				local target = cargoUtils.extractLinkTarget(row.park)
				local title = target and mw.title.new(target)
				if title then table.insert(parkLinks, { title = title.prefixedText, key = key }) end
			end
		end
		if not future then
			t.closed = #Milestones.forScope(scope, {
				event = 'closed', inYear = year, tables = { spec.table }, fetch = FETCH, safe = true,
			})
		end
		-- By month, as the type page's chart counts them: a year to come is
		-- all still due, and the current year stacks its due on its opened.
		t.months, t.yearOnly = byMonth(future and {} or new)
		if future then
			t.dueMonths, t.dueYearOnly = byMonth(new)
		elseif year == today then
			local due = Milestones.forScope(scope, {
				event = 'opening', inYear = year, tables = { spec.table }, fetch = FETCH, safe = true,
			})
			t.due = #due
			t.dueMonths, t.dueYearOnly = byMonth(due)
		end
		table.insert(y.types, t)
	end

	-- The park card looks itself up by its own page title; a ride may link it
	-- through a redirect, a working name or underscores.
	local titles = {}
	for _, link in ipairs(parkLinks) do table.insert(titles, link.title) end
	local ok, resolved = pcall(cargoUtils.resolvePageTitles, titles)
	if not ok then resolved = {} end
	for _, link in ipairs(parkLinks) do
		local park = resolved[link.title] or link.title
		y.byPark[park] = y.byPark[park] or {}
		y.byPark[park][link.key] = (y.byPark[park][link.key] or 0) + 1
	end

	y.parks =Milestones.forScope(scope, {
		event = event, inYear = year, tables = { 'Amusement_Parks' },
		order = 'asc', fetch = FETCH, safe = true,
	})
	y.closedParks = future and {} or Milestones.forScope(scope, {
		event = 'closed', inYear = year, tables = { 'Amusement_Parks' },
		order = 'asc', fetch = FETCH, safe = true,
	})
	for _, park in ipairs(y.closedParks) do
		park.ran, park.ranAtLeast = runLength(park.opened, park.openedLatest, park.date)
	end
	table.sort(y.closedParks, function(a, b)
		if (a.ran ~= nil) ~= (b.ran ~= nil) then return a.ran ~= nil end
		if a.ran and a.ran ~= b.ran then return a.ran > b.ran end
		return (a.page or '') < (b.page or '')
	end)

	local wanted = {}
	for _, park in ipairs(y.parks) do table.insert(wanted, { page = park.page, image = park.image, kind = 'park' }) end
	for _, park in ipairs(y.closedParks) do table.insert(wanted, { page = park.page, image = park.image, kind = 'park' }) end
	y.photos = LeadImage.forRows(wanted, { rescue = true })
	return y
end

--- Park cards shown before "Show all".
local PARKS_SHOWN = 12

local function parkPlace(park)
	local where = whereText(park.location, park.state, park.country)
	local country = countryName(park.country)
	return (flag(plain(park.country)) or '') .. (where ~= '' and (where .. ', ' .. country) or country)
end

--- The "2023" page body.
--- @param y table  from p.yearModel
--- @return string
function p.yearRender(y)
	checkType('Module:YearInReview.yearRender', 1, y, 'table')
	local out = {}

	local nav = mw.html.create('div'):addClass('cp-yir__nav')
	local block = nav:tag('div'):addClass('t-pagenav')
	block:tag('span'):addClass('t-pagenav__label'):wikitext('Year')
	local list = block:tag('span'):addClass('t-pagenav__list'):attr('role', 'group'):attr('aria-label', 'Year')
	for n = y.year - YEAR_SPAN, y.year + YEAR_SPAN do
		if n == y.year then
			list:tag('span'):addClass('t-pagenav__opt t-pagenav__opt--current'):attr('aria-current', 'page'):wikitext(n)
				:tag('span'):addClass('t-visually-hidden'):wikitext(' (current page)')
		else
			list:tag('span'):addClass('t-pagenav__opt'):wikitext('[[' .. n .. ']]')
		end
	end
	list:tag('span'):addClass('t-pagenav__opt'):wikitext('[[' .. HUB_TITLE .. '|All years]]')
	table.insert(out, tostring(nav))

	-- One tile per type, each the way into its own page, and the parks.
	local tilesRow = mw.html.create('div'):addClass('cp-yir__tiles')
	for _, t in ipairs(y.types) do
		local tile = tilesRow:tag('div'):addClass('cp-yir__tile')
		tile:tag('div'):addClass('cp-yir__tile-rule cp-yir__tile-rule--' .. t.spec.kind)
		tile:tag('div'):addClass('cp-yir__tile-number'):wikitext(lang:formatNum(t.new))
		tile:tag('div'):addClass('cp-yir__tile-label')
			:wikitext('[[' .. yearTitle(y.year, t.key) .. '|' .. (y.future
				and (lang:ucfirst(t.spec.nouns) .. ' announced') or ('New ' .. t.spec.nouns)) .. ']]')
		local detail = {}
		if t.moved > 0 then table.insert(detail, lang:formatNum(t.moved) .. ' moved') end
		if t.closed > 0 then table.insert(detail, lang:formatNum(t.closed) .. ' closed') end
		if #detail > 0 then tile:tag('div'):addClass('cp-yir__tile-detail'):wikitext(table.concat(detail, ' · ')) end
		if (t.due or 0) > 0 then
			tile:tag('div'):addClass('cp-yir__tile-detail'):wikitext(lang:formatNum(t.due) .. ' still due this year')
		end
	end
	local parksHead = y.future and 'Parks announced to open' or 'New parks'
	local parkTile = tilesRow:tag('div'):addClass('cp-yir__tile')
	parkTile:tag('div'):addClass('cp-yir__tile-rule cp-yir__tile-rule--park')
	parkTile:tag('div'):addClass('cp-yir__tile-number'):wikitext(lang:formatNum(#y.parks))
	local parkLabel = y.future and 'Parks announced' or 'Parks opened'
	parkTile:tag('div'):addClass('cp-yir__tile-label')
		:wikitext(#y.parks > 0 and ('[[#' .. parksHead .. '|' .. parkLabel .. ']]') or parkLabel)
	if #y.closedParks > 0 then
		parkTile:tag('div'):addClass('cp-yir__tile-detail'):wikitext(lang:formatNum(#y.closedParks) .. ' closed')
	end
	table.insert(out, tostring(tilesRow))

	-- When the year's new attractions opened, a row per type: the chart on
	-- each type page, stacked over one month axis.
	-- A year to come charts what is announced; the current year stacks what is
	-- still due on what has opened.
	do
		local rows, anyDue = {}, false
		for _, t in ipairs(y.types) do
			local aside = {}
			if t.yearOnly > 0 then table.insert(aside, lang:formatNum(t.yearOnly) .. ' with no month recorded') end
			if (t.dueYearOnly or 0) > 0 then
				table.insert(aside, lang:formatNum(t.dueYearOnly)
					.. (y.future and ' with no month announced' or ' still due with no month announced'))
			end
			if (t.due or 0) > 0 then anyDue = true end
			table.insert(rows, {
				kind = t.spec.kind, counts = t.months, due = t.dueMonths,
				label = '[[' .. yearTitle(y.year, t.key) .. '|' .. t.spec.label .. ']]',
				aside = #aside > 0 and table.concat(aside, ' · ') or nil,
			})
		end
		local chart = p.chart(monthAxis(y.year), rows, {
			foot = 'Each row is scaled to its own busiest month.',
			dueLabel = y.future and 'Announced' or nil,
		})
		if chart ~= '' then
			if y.future then
				table.insert(out, head(2, 'When they open', 'Announced attractions by month'))
			else
				table.insert(out, head(2, 'When they opened', 'New attractions by month'
					.. (anyDue and ', and what is still due' or '')))
			end
			table.insert(out, chart)
		end
	end

	if #y.parks > 0 then
		local function cards(parent, from, to)
			for i = from, to do
				local park = y.parks[i]
				local card = parent:tag('div'):addClass('cp-yir__pcard')
				photoBox(card, 'cp-yir__photo', y.photos[park.page], park.page, 480)
				card:tag('div'):addClass('cp-yir__park-rule')
				local body = card:tag('div'):addClass('cp-yir__pcard-body')
				local top = body:tag('div'):addClass('cp-yir__park-top')
				top:tag('span'):addClass('cp-yir__pcard-name'):wikitext(link(park.page, park.name))
				top:tag('span'):addClass('cp-yir__date' .. (isApprox(park.precision) and ' cp-yir__date--approx' or ''))
					:wikitext(dateText(park.date, park.precision))
				body:tag('span'):addClass('cp-yir__sub'):wikitext(parkPlace(park))
				-- What else opened there that year: a type mark beside its words.
				local counts = y.byPark[park.page]
				if counts then
					local with = body:tag('div'):addClass('cp-yir__with')
					for _, key in ipairs(TYPE_ORDER) do
						local n = counts[key]
						if n then
							local spec = TYPES[key]
							local tag = with:tag('span'):addClass('cp-yir__with-tag')
							tag:tag('span'):addClass('cp-yir__with-mark cp-yir__with-mark--' .. spec.kind)
							tag:wikitext(count(n, spec.noun, spec.nouns))
						end
					end
				end
			end
		end
		table.insert(out, head(2, parksHead, lang:formatNum(#y.parks) .. ', by opening date'))
		local grid = mw.html.create('div'):addClass('cp-yir__strip')
		cards(grid, 1, math.min(PARKS_SHOWN, #y.parks))
		local html = tostring(grid)
		if #y.parks > PARKS_SHOWN then
			local rest = mw.html.create('div'):addClass('cp-yir__strip cp-yir__strip--rest')
			cards(rest, PARKS_SHOWN + 1, #y.parks)
			html = html .. moreDetails(tostring(rest), 'Show all ' .. lang:formatNum(#y.parks), 'Show fewer')
		end
		table.insert(out, html)
	end

	if #y.closedParks > 0 then
		table.insert(out, head(2, 'Parks that closed', 'Longest-running first'))
		local listEl = mw.html.create('div'):addClass('cp-yir__closed-parks')
		for _, park in ipairs(y.closedParks) do
			local row = listEl:tag('div'):addClass('cp-yir__closed-park')
			photoBox(row, 'cp-yir__thumb', y.photos[park.page], park.page, 112)
			local ran = row:tag('span'):addClass('cp-yir__stat-n')
			if park.ran then
				ran:wikitext(ranText(park.ran, park.ranAtLeast))
			else
				ran:addClass('cp-yir__stat-n--unknown'):wikitext('Unknown')
			end
			local name = row:tag('span')
			name:wikitext(link(park.page, park.name))
			name:tag('span'):addClass('cp-yir__sub'):wikitext(parkPlace(park))
			row:tag('span'):addClass('cp-yir__date' .. (isApprox(park.precision) and ' cp-yir__date--approx' or ''))
				:wikitext(dateText(park.date, park.precision))
		end
		table.insert(out, tostring(listEl))
	end
	return table.concat(out, '\n')
end

--------------------------------------------------------------------------------
-- Entry
--------------------------------------------------------------------------------

--- Year and type from the arguments, else from a title like "2023 in rides".
local function resolve(args, title)
	local year = tonumber(args.year or args[1])
	local typeKey = args.type and mw.text.trim(args.type):lower() or nil
	if (not year or not typeKey) and title then
		local y, t = title:match('^(%d%d%d%d) in (.+)$')
		year = year or tonumber(y)
		typeKey = typeKey or (t and t:lower())
	end
	return year, typeKey
end

--- The page's stylesheet and the chart's, which the year hub loads too.
function p.styles(frame)
	return frame:extensionTag{ name = 'templatestyles', args = { src = 'Module:YearInReview/styles.css' } }
		.. p.chartStyles(frame)
end

function p.chartStyles(frame)
	return frame:extensionTag{ name = 'templatestyles', args = { src = 'Module:YearInReview/chart.css' } }
end

--- {{#invoke:YearInReview|main|year=2023|type=rides}}; both default to the
--- page title's.
function p.main(frame)
	local args = {}
	for k, v in pairs(frame:getParent() and frame:getParent().args or {}) do args[k] = v end
	for k, v in pairs(frame.args) do if v ~= '' then args[k] = v end end
	local year, typeKey = resolve(args, mw.title.getCurrentTitle().text)
	if not year or not TYPES[typeKey or ''] then
		return '<strong class="error">Module:YearInReview: give a year and a type'
			.. ' (coasters, rides or water slides).</strong>'
	end
	local styles = p.styles(frame)
	-- cp-module-page: a module writes this page, so Common.css gives it a
	-- Special-page header and no page footer (CLAUDE.md, "The page's chrome
	-- follows who writes it").
	return '<div class="cp-yir cp-module-page">' .. styles .. '\n'
		.. '<p>Listed from attraction articles. Edit one to change what it says here.</p>\n'
		.. p.render(p.model(year, typeKey)) .. '\n</div>'
end

--- {{#invoke:YearInReview|year|year=2023}}; the year defaults to a page title
--- like "2023".
function p.year(frame)
	local args = {}
	for k, v in pairs(frame:getParent() and frame:getParent().args or {}) do args[k] = v end
	for k, v in pairs(frame.args) do if v ~= '' then args[k] = v end end
	local year = tonumber(args.year or args[1]) or tonumber(mw.title.getCurrentTitle().text:match('^(%d%d%d%d)$'))
	if not year then
		return '<strong class="error">Module:YearInReview: give a year.</strong>'
	end
	local styles = p.styles(frame)
	-- cp-module-page: a module writes this page, so Common.css gives it a
	-- Special-page header and no page footer (CLAUDE.md, "The page's chrome
	-- follows who writes it").
	return '<div class="cp-yir cp-module-page">' .. styles .. '\n'
		.. '<p>Counted from attraction and park articles. Edit one to change a number.</p>\n'
		.. p.yearRender(p.yearModel(year)) .. '\n</div>'
end

p.TYPES = TYPES
p.TYPE_ORDER = TYPE_ORDER
p.HUB_TITLE = HUB_TITLE
p._resolve = resolve

return p
