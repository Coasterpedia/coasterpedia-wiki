require("strict");
--- @module OnThisDay
--- {{On this day page}}: every opening and closing on one day of the year,
--- grouped by year, newest first.
---
--- The renderer only. The events, the day-precision rule, past locations and
--- the collapse of rides that opened with their park are Module:Milestones',
--- the same rules the main page's cards follow (DR-004 §11).
---
--- The day block -- the list beside a month calendar -- is drawn here and
--- nowhere else: the day pages, the main page's card and Attractions by year's
--- By day all show it, so they cannot drift apart.

local aOrAnModule = require('Module:A or an')
local Scope = require('Module:Scope')
local Milestones = require('Module:Milestones')
local cargoUtils = require('Module:CargoUtils')
local lang = mw.language.getContentLanguage()

local p = {}

--- What each table contributes to the sentence. A past-location stint reads
--- these from the attraction's current table.
local EXTRA_FIELDS = {
	Roller_Coasters = { 'Track_Material', 'Category1', 'Category2', 'Class', 'Manufacturer', 'Builder' },
	Rides = { 'Category1', 'Product', 'Manufacturer', 'Builder' },
	Water_Slides = { 'Class', 'Category1', 'Category2', 'Category3', 'Category4', 'Category5', 'Category6', 'Manufacturer' },
}

local function v(value)
	if value == nil or value == '' then return nil end
	return value
end

local function ride_name(name, pageTitle)
	if name == nil then
		return '[[' .. pageTitle .. ']]'
	end
	return '[[' .. pageTitle .. '|' .. name .. ']]'
end

-- Text generation
local function linked(category)
	return '[[' .. category .. '|' .. lang:lc(category) .. ']]'
end

--- The track materials a sentence names. Mixed and Other say nothing a reader
--- would miss.
local SPOKEN_MATERIALS = { Steel = true, Wooden = true }

local function coaster_category(x)
	local words = {}
	if SPOKEN_MATERIALS[v(x.Track_Material) or ''] then table.insert(words, linked(x.Track_Material)) end
	if v(x.Category1) then table.insert(words, linked(x.Category1)) end
	if v(x.Category2) then table.insert(words, linked(x.Category2)) end
	local category = ','
	if #words > 0 then
		words[1] = aOrAnModule._main({ words[1] })
		category = category .. ' ' .. table.concat(words, ' ')
	end
	if v(x.Class) then
		category = category .. ' [[' .. x.Class .. ' coaster]]'
	else
		category = category .. ' [[roller coaster]]'
	end
	return category
end

local function ride_category(x)
	local category = ','
	if v(x.Category1) then
		category = category .. ' ' .. aOrAnModule._main({ linked(x.Category1) })
	elseif v(x.Product) then
		category = category .. ' ' .. aOrAnModule._main({ x.Product })
	end
	return category .. ' ride'
end

local function water_slide_category(x)
	local category = ','
	local class = v(x.Class)
	if class then
		class = class:match('^[^#]+') or class
		category = category .. ' ' .. aOrAnModule._main({ linked(class) })
	end
	for i = 1, 6 do
		if v(x['Category' .. i]) then category = category .. ' ' .. linked(x['Category' .. i]) end
	end
	return category .. ' water slide'
end

local CATEGORY_TEXT = {
	Roller_Coasters = coaster_category,
	Rides = ride_category,
	Water_Slides = water_slide_category,
}

--- Whole years between two Cargo dates, as TIMESTAMPDIFF(YEAR, …) counts them.
local function years_between(from, to)
	local y1, m1, d1 = tostring(from or ''):match('^(%d+)-(%d+)-(%d+)')
	local y2, m2, d2 = tostring(to or ''):match('^(%d+)-(%d+)-(%d+)')
	if not y1 or not y2 then return nil end
	local years = tonumber(y2) - tonumber(y1)
	if tonumber(m2) < tonumber(m1) or (m2 == m1 and tonumber(d2) < tonumber(d1)) then
		years = years - 1
	end
	return years
end

local function event_text(row)
	local x = row.extra or {}
	local item = ride_name(v(row.name), row.page)

	local categories = CATEGORY_TEXT[row.table]
	if categories then item = item .. categories(x) end

	local maker = v(x.Manufacturer) or v(x.Builder)
	if maker then item = item .. ' manufactured by ' .. maker end

	if row.kind ~= 'park' then item = item .. ',' end

	if row.event == 'opened' then
		item = item .. ' opens'
	elseif row.event == 'closed' then
		item = item .. ' closes'
		local duration = years_between(row.opened, row.date)
		if duration ~= nil then
			if duration == 0 then
				item = item .. ' after less than one year of operation'
			else
				item = item .. ' after ' .. duration .. ' years of operation'
			end
		end
	end

	if row.collapsed then
		item = item .. ' with ' .. row.collapsed .. (row.collapsed == 1 and ' ride' or ' rides')
	end
	if v(row.park) then
		item = item .. ' at ' .. row.park
	end
	if v(row.location) then
		local location = row.location
		if v(row.state) then
			location = location:gsub(', ' .. cargoUtils.escapePattern(row.state), '')
			location = location .. ', ' .. require('Module:Country handler').stateLink(row.state)
		end
		if v(row.country) then
			location = location:gsub(', ' .. cargoUtils.escapePattern(row.country), '')
			location = location .. ', [[' .. row.country .. ']]'
		end
		item = item .. ' in ' .. location
	end
	return item
end

--- The day this page is about: its subpage is "MM DD"; anything else is today.
local function page_date()
	local month, day = tonumber(os.date('%m')), tonumber(os.date('%d'))
	local title = mw.title.getCurrentTitle()
	if title.rootText == 'On this day' then
		local parts = mw.text.split(title.subpageText, '%s')
		month = tonumber(parts[1]) or month
		day = tonumber(parts[2]) or day
	end
	return month, day
end

--- Every opening and closing on a day of the year, as sentences grouped by
--- year, newest first. Module:YearHub shows the top of this under By day.
--- @param month number
--- @param day number
--- @return table[]  `{ year = n, items = { sentence, ... } }`
function p.byYear(month, day)
	local rows = Milestones.forScope(Scope.new(), {
		events = { 'opened', 'closed' },
		on = { month = month, day = day },
		precision = 'day',
		stints = true,
		collapseIntoPark = true,
		fetch = 500,
		fields = function(tableName) return EXTRA_FIELDS[tableName] end,
	})

	-- Group by year. Within a year, parks lead: a park row is often carrying its
	-- rides with it, and reads as the headline.
	local byYear, years = {}, {}
	for index, row in ipairs(rows) do
		local year = tonumber(tostring(row.date or ''):sub(1, 4))
		if year then
			if not byYear[year] then
				byYear[year] = {}
				table.insert(years, year)
			end
			row.index = index
			table.insert(byYear[year], row)
		end
	end
	table.sort(years, function(a, b) return a > b end)

	local out = {}
	for _, year in ipairs(years) do
		local events = byYear[year]
		table.sort(events, function(a, b)
			local pa, pb = a.kind == 'park', b.kind == 'park'
			if pa ~= pb then return pa end
			return a.index < b.index
		end)
		local items = {}
		for _, row in ipairs(events) do table.insert(items, event_text(row)) end
		table.insert(out, { year = year, items = items })
	end
	return out
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------

local MONTHS = { 'January', 'February', 'March', 'April', 'May', 'June', 'July',
	'August', 'September', 'October', 'November', 'December' }

--- There is a page for 29 February.
local DAYS_IN = { 31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

local function dayTitle(month, day)
	return string.format('Coasterpedia:On this day/%02d %02d', month, day)
end

--- "24 September"
function p.dateText(month, day)
	return day .. ' ' .. MONTHS[month]
end

--- One row per year, the year leading, since the list is ordered by it, and
--- that year's events stacked beside it. `limit` counts events, not years.
--- @return number  events drawn
local function eventRows(list, groups, limit)
	local shown = 0
	for _, group in ipairs(groups) do
		if limit and shown == limit then break end
		local row = list:tag('div'):addClass('cp-otd__event')
		row:tag('span'):addClass('cp-otd__event-year'):wikitext('[[' .. group.year .. ']]')
		local items = row:tag('div'):addClass('cp-otd__event-items')
		for _, item in ipairs(group.items) do
			if limit and shown == limit then break end
			items:tag('div'):addClass('cp-otd__event-item'):wikitext(item)
			shown = shown + 1
		end
	end
	return shown
end

local function nothing(list, month, day)
	list:tag('p'):addClass('cp-otd__sub')
		:wikitext('Nothing is recorded for ' .. p.dateText(month, day) .. ' yet.')
end

--- The month around a day, every other day a link to its page.
--- @param current string  `aria-current` on the marked day: 'date' for today,
---   'page' on that day's own page
local function calendar(month, day, current)
	local nav = mw.html.create('div'):addClass('cp-otd__calendar')
		:attr('role', 'navigation'):attr('aria-label', 'Days of the year')
	local before = month == 1 and 12 or month - 1
	local after = month == 12 and 1 or month + 1
	local top = nav:tag('div'):addClass('cp-otd__calendar-head')
	top:tag('span'):addClass('cp-otd__calendar-step')
		:wikitext('[[' .. dayTitle(before, 1) .. '|' .. MONTHS[before]:sub(1, 3) .. ']]')
	top:tag('span'):addClass('cp-otd__calendar-month'):wikitext(MONTHS[month])
	top:tag('span'):addClass('cp-otd__calendar-step')
		:wikitext('[[' .. dayTitle(after, 1) .. '|' .. MONTHS[after]:sub(1, 3) .. ']]')

	local grid = nav:tag('div'):addClass('cp-otd__calendar-grid')
	for d = 1, DAYS_IN[month] do
		if d == day then
			-- The Sanitizer strips aria-current, so the hidden words are what a
			-- screen reader actually hears.
			grid:tag('span'):addClass('cp-otd__calendar-day cp-otd__calendar-day--current')
				:attr('aria-current', current):wikitext(tostring(d))
				:tag('span'):addClass('t-visually-hidden')
					:wikitext(current == 'date' and ' (today)' or ' (current page)')
		else
			grid:tag('span'):addClass('cp-otd__calendar-day')
				:wikitext('[[' .. dayTitle(month, d) .. '|' .. d .. ']]')
		end
	end
	nav:tag('div'):addClass('cp-otd__calendar-foot')
		:wikitext('[[Coasterpedia:On this day|All 366 days]]')
	return nav
end

--- A day's events beside its month.
--- @param groups table[]  from p.byYear
--- @param opts table|nil  `limit`: rows shown before a link to the day's page;
---   `today`: the day is today, which the head says and the calendar marks
--- @return string
function p.dayBlock(groups, month, day, opts)
	opts = opts or {}
	local wrap = mw.html.create('div'):addClass('cp-otd')
	local list = wrap:tag('div'):addClass('cp-otd__list')
	local top = list:tag('div'):addClass('cp-otd__head')
	top:tag('span'):addClass('cp-otd__date'):wikitext(p.dateText(month, day))
	if opts.today then top:tag('span'):addClass('cp-otd__sub'):wikitext('today') end

	if eventRows(list, groups, opts.limit) == 0 then nothing(list, month, day) end
	if opts.limit then
		list:tag('p'):addClass('cp-otd__more')
			:wikitext('[[' .. dayTitle(month, day) .. '|Everything on ' .. p.dateText(month, day) .. ']]')
	end

	wrap:node(calendar(month, day, opts.today and 'date' or 'page'))
	return tostring(wrap)
end

--- The stylesheet for everything drawn here.
function p.styles(frame)
	return frame:extensionTag{ name = 'templatestyles', args = { src = 'Module:OnThisDay/styles.css' } }
end

--- {{#invoke:OnThisDay|render_onthisday}} draws the rows alone, for the main
--- page's card, which heads them itself. |page=yes draws a day page's block.
function p.render_onthisday(frame)
	local month, day = page_date()
	local groups = p.byYear(month, day)
	if (frame.args.page or '') ~= '' then
		-- cp-module-page: a module writes this page, so Common.css gives it a
		-- Special-page header and no page footer (CLAUDE.md, "The page's chrome
		-- follows who writes it"). Template:On this day page's note
		-- says what to edit.
		return p.styles(frame) .. '<div class="cp-module-page">' .. p.dayBlock(groups, month, day) .. '</div>'
	end
	local list = mw.html.create('div'):addClass('cp-otd__list')
	if eventRows(list, groups) == 0 then nothing(list, month, day) end
	return p.styles(frame) .. tostring(list)
end

return p
