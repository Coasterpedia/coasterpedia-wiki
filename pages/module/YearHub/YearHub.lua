--[[
	Module:YearHub

	"Attractions by year": every year and every type on one page. The way in
	from the sidebar, the main page's On this day panel, each year page's
	switcher and the year categories, none of which can link one type's year
	page without favouring it.

	Layer 3 of DR-004 §11: it asks TimeSeries and Provenance, and draws the
	rows. It queries nothing itself.

	* NEW IS THE YEAR PAGE'S NEW. Opened less the pages with a past location,
	  which is Module:YearInReview's test, so a count here is the tile on the
	  page it links to.
	* A MISSING PAGE IS A RED LINK. No existence checks: a red year or type
	  page says the page is wanted.
	* THIS YEAR COMES FROM THE PAGE, as {{CURRENTYEAR}}. The page also passes
	  {{CURRENTDAY}}, unread, so the parser cache expires daily and the counts
	  stay a day old at most.
	* A MODULE WRITES THIS PAGE. The root carries cp-module-page, so Common.css
	  gives it a Special-page header and no page footer (CLAUDE.md, "The page's
	  chrome follows who writes it").
]]

require('strict')

local checkType = require('libraryUtil').checkType
local Scope = require('Module:Scope')
local TimeSeries = require('Module:TimeSeries')
local Provenance = require('Module:Provenance')
local YearInReview = require('Module:YearInReview')
local Details = require('Module:Details')
local Share = require('Module:Share')

local lang = mw.language.getContentLanguage()

local p = {}

--------------------------------------------------------------------------------
-- Configuration
--------------------------------------------------------------------------------

--- Decades shown open, counting back from the current one.
local OPEN_DECADES = 2

--- Everything before this collapses into one group.
local FIRST_DECADE = 1900


--------------------------------------------------------------------------------
-- Model
--------------------------------------------------------------------------------

local function num(n)
	return lang:formatNum(n)
end

--- "1 coaster", "30 coasters": the page key is already the plural.
local function counted(n, key)
	return num(n) .. ' ' .. (n == 1 and key:gsub('s$', '') or key)
end

--- Everything the page says, gathered before anything is drawn.
---
--- @param today table  `{ year }`
--- @return table
function p.model(today)
	checkType('Module:YearHub.model', 1, today, 'table')
	local scope = Scope.new()
	local only = { attractionsOnly = true, period = 'year' }

	local function byTable(series)
		local out = {}
		for _, s in ipairs(series.series) do out[s.table] = s.counts end
		return out
	end
	local opened = byTable(TimeSeries.forScope(scope, only))
	local closed = byTable(TimeSeries.forScope(scope, {
		attractionsOnly = true, period = 'year', column = 'Closed' }))
	local opening = byTable(TimeSeries.forScope(scope, {
		attractionsOnly = true, period = 'year', column = 'Opening' }))
	local moved = Provenance.movedByYear(scope, { safe = true })

	local m = { today = today, types = {}, years = {}, maxNew = 0 }
	for _, key in ipairs(YearInReview.TYPE_ORDER) do
		local spec = YearInReview.TYPES[key]
		table.insert(m.types, { key = key, kind = spec.kind, label = spec.label, nouns = spec.nouns, table = spec.table })
	end

	-- A year is a row when any type has anything in it. Later years are
	-- announcements, and only next year's gets a row.
	local seen = {}
	for _, t in ipairs(m.types) do
		for _, counts in ipairs({ opened[t.table] or {}, closed[t.table] or {} }) do
			for year in pairs(counts) do
				if year <= today.year and not seen[year] then
					seen[year] = true
					table.insert(m.years, year)
				end
			end
		end
	end
	table.sort(m.years, function(a, b) return a > b end)

	-- `sum` is the year across types. Every year's bar shares one scale, the
	-- busiest year's new total, as a manufacturer's does on a country page.
	m.cells, m.sum = {}, {}
	for _, year in ipairs(m.years) do
		m.cells[year] = {}
		local sum = { new = 0, moved = 0, closed = 0 }
		for _, t in ipairs(m.types) do
			local o = (opened[t.table] or {})[year] or 0
			local mv = math.min((moved[t.table] or {})[year] or 0, o)
			local cell = { new = o - mv, moved = mv, closed = (closed[t.table] or {})[year] or 0 }
			m.cells[year][t.key] = cell
			for k in pairs(sum) do sum[k] = sum[k] + cell[k] end
		end
		m.sum[year] = sum
		if sum.new > m.maxNew then m.maxNew = sum.new end
	end

	-- An attraction carries Opening or Opened, never both: this year's Opening
	-- rows are still due, next year's are announced.
	m.announced, m.due = {}, {}
	for _, t in ipairs(m.types) do
		m.announced[t.key] = (opening[t.table] or {})[today.year + 1] or 0
		m.due[t.key] = (opening[t.table] or {})[today.year] or 0
	end

	return m
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------

local function yearTitle(year, key)
	return tostring(year) .. ' in ' .. key
end

--- A heading with an aside on its right. The heading stays wikitext, so it
--- keeps its place in the contents and its anchor. Always wrapped, aside or
--- not, so every section's spacing comes from one rule.
local function head(title, aside, first)
	local wrap = first and 'cp-yh__head cp-yh__head--first' or 'cp-yh__head'
	local out = '\n<div class="' .. wrap .. '">\n== ' .. title .. ' ==\n'
	if aside and aside ~= '' then
		out = out .. tostring(mw.html.create('span'):addClass('cp-yh__head-aside'):wikitext(aside))
	end
	return out .. '</div>\n'
end

--- "16 moved · 29 closed · 29 due". A number never wraps away from its word.
local function joined(parts)
	local out = {}
	for _, part in ipairs(parts) do
		if part[1] > 0 then table.insert(out, num(part[1]) .. '&nbsp;' .. part[2]) end
	end
	return table.concat(out, ' · ')
end

--- The year so far against last year, and what is still to come: "26 short
--- of 2025, with 32 still due." nil when there is nothing to say.
local function against(m, year, total)
	local parts = {}
	local prev = m.sum[year - 1]
	if prev and prev.new > 0 then
		local diff = prev.new - total
		if diff > 0 then
			table.insert(parts, num(diff) .. ' short of ' .. (year - 1))
		elseif diff < 0 then
			table.insert(parts, num(-diff) .. ' more than ' .. (year - 1))
		else
			table.insert(parts, 'level with ' .. (year - 1))
		end
	end
	local due = 0
	for _, t in ipairs(m.types) do due = due + m.due[t.key] end
	if due > 0 then
		table.insert(parts, (#parts > 0 and 'with ' or '') .. num(due) .. ' still due')
	end
	if #parts == 0 then return nil end
	return lang:ucfirst(table.concat(parts, ', ')) .. '.'
end

--- One type's part of the year in words: "A fifth of all new attractions".
local function shareLine(n, total)
	local words = Share.words(n, total)
	if not words then return nil end
	if words == 'all' or words == 'nearly all' then
		return lang:ucfirst(words) .. ' new attractions'
	end
	return lang:ucfirst(words) .. ' of all new attractions'
end

local function thisYear(m)
	local year = m.today.year
	local sum = m.sum[year] or { new = 0, moved = 0, closed = 0 }
	local parts = { head(tostring(year) .. ' so far', nil, true) }

	-- The page's one display element: the year's total.
	local hero = mw.html.create('div'):addClass('cp-yh__hero')
	local figure = hero:tag('div'):addClass('cp-yh__figure')
	figure:tag('span'):addClass('cp-yh__figure-number'):wikitext(num(sum.new))
	local words = figure:tag('span'):addClass('cp-yh__figure-words')
	words:tag('span'):addClass('cp-yh__figure-noun')
		:wikitext(sum.new == 1 and 'new attraction' or 'new attractions')
	local line = against(m, year, sum.new)
	if line then words:tag('span'):addClass('cp-yh__figure-line'):wikitext(line) end
	hero:tag('p'):addClass('cp-yh__everything'):wikitext('[[' .. year .. '|Everything in ' .. year .. ']]')
	table.insert(parts, tostring(hero))

	local tiles = mw.html.create('div'):addClass('cp-yh__tiles')
	for _, t in ipairs(m.types) do
		local c = m.cells[year] and m.cells[year][t.key] or { new = 0, moved = 0, closed = 0 }
		local tile = tiles:tag('div'):addClass('cp-yh__tile')
		tile:tag('div'):addClass('cp-yh__tile-rule cp-yh__tile-rule--' .. t.kind)
		tile:tag('div'):addClass('cp-yh__tile-number'):wikitext(num(c.new))
		tile:tag('div'):addClass('cp-yh__tile-type')
			:wikitext('[[' .. yearTitle(year, t.key) .. '|New ' .. t.nouns .. ']]')
		local share = shareLine(c.new, sum.new)
		if share then tile:tag('div'):addClass('cp-yh__tile-share'):wikitext(share) end
		local detail = joined({ { c.moved, 'moved' }, { c.closed, 'closed' }, { m.due[t.key], 'due' } })
		if detail ~= '' then tile:tag('div'):addClass('cp-yh__tile-detail'):wikitext(detail) end
	end
	table.insert(parts, tostring(tiles))

	local links = {}
	for _, t in ipairs(m.types) do
		local n = m.announced[t.key]
		if n > 0 then
			table.insert(links, '[[' .. yearTitle(year + 1, t.key) .. '|' .. counted(n, t.key) .. ']]')
		end
	end
	if #links > 0 then
		local announced = mw.html.create('p'):addClass('cp-yh__announced')
		announced:tag('span'):addClass('cp-yh__announced-label'):wikitext('Announced for ' .. (year + 1) .. ':')
		announced:wikitext(' ' .. table.concat(links, ' · '))
		table.insert(parts, tostring(announced))
	end
	return table.concat(parts, '\n')
end

-- The rows below borrow the country page's manufacturer table: one bar, the
-- year's new attractions split by type, then a number per column. Each number
-- carries its word, shown only on a narrow screen, where the header is gone
-- and the numbers leave their columns.

--- "coasters", or "coaster" for one: the page key is already the plural.
local function word(n, key)
	return n == 1 and (key:gsub('s$', '')) or key
end

--- One number cell. Zero is a dash; `link`, optional, is the page the
--- number opens.
local function number(row, n, noun, link, extra)
	local box = row:tag('span'):addClass('cp-yh__num')
	if extra then box:addClass(extra) end
	if n == 0 then
		box:addClass('cp-yh__num--none'):wikitext('—')
		return
	end
	box:wikitext(link and ('[[' .. link .. '|' .. num(n) .. ']]') or num(n))
	box:tag('span'):addClass('cp-yh__num-word'):wikitext(' ' .. noun)
end

--- A year's new attractions as one bar, a segment per type. Park and ride are
--- 1.13:1 against each other, so touching fills take a hairline in the page
--- ground (DR-001, 2026-09-12).
local function bar(row, m, year)
	local track = row:tag('span'):addClass('cp-yh__bar')
	local total = m.sum[year].new
	if total == 0 or m.maxNew == 0 then return end
	local fill = track:tag('span'):addClass('cp-yh__bar-fill')
		:attr('style', string.format('width:%.2f%%', 100 * total / m.maxNew))
	local present = {}
	for _, t in ipairs(m.types) do
		if m.cells[year][t.key].new > 0 then table.insert(present, t) end
	end
	for i, t in ipairs(present) do
		local seg = fill:tag('span'):addClass('cp-yh__seg cp-yh__seg--' .. t.kind)
			:attr('style', string.format('width:%.2f%%', 100 * m.cells[year][t.key].new / total))
		if i < #present then seg:addClass('cp-yh__seg--divided') end
	end
end

local function yearCell(row, year, note)
	local y = row:tag('span'):addClass('cp-yh__year')
	y:wikitext('[[' .. year .. ']]')
	if note then y:tag('span'):addClass('cp-yh__sub'):wikitext(note) end
end

local function yearRow(parent, m, year, note)
	local row = parent:tag('div'):addClass('cp-yh__row')
	yearCell(row, year, note)
	bar(row, m, year)
	for _, t in ipairs(m.types) do
		local n = m.cells[year][t.key].new
		number(row, n, word(n, t.key), yearTitle(year, t.key))
	end
	local sum = m.sum[year]
	number(row, sum.new, 'new', nil, 'cp-yh__num--total')
	number(row, sum.moved, 'moved')
	number(row, sum.closed, 'closed')
end

--- Next year: announcements, not openings, so no bar to measure against the
--- years that happened, and no moved or closed to count.
local function announcedRow(parent, m)
	local year = m.today.year + 1
	local row = parent:tag('div'):addClass('cp-yh__row')
	yearCell(row, year, 'announced')
	row:tag('span')
	local total = 0
	for _, t in ipairs(m.types) do
		local n = m.announced[t.key]
		total = total + n
		number(row, n, word(n, t.key), yearTitle(year, t.key))
	end
	number(row, total, 'announced', nil, 'cp-yh__num--total')
	row:tag('span')
	row:tag('span')
end

--- Decades, newest first, as `{ label, from, to, years }`; everything before
--- FIRST_DECADE is one group. `current`, the decade that holds the announced
--- row, is a group even before anything in it has opened or closed.
local function decades(m, current)
	local out, byStart = {}, {}
	if current then
		byStart[current] = { label = current .. 's', start = current, years = {} }
		table.insert(out, byStart[current])
	end
	for _, year in ipairs(m.years) do
		local start = year < FIRST_DECADE and 0 or year - year % 10
		if not byStart[start] then
			byStart[start] = {
				label = start == 0 and ('Before ' .. FIRST_DECADE) or (start .. 's'),
				start = start, years = {},
			}
			table.insert(out, byStart[start])
		end
		table.insert(byStart[start].years, year)
	end
	return out
end

--- Every year from FIRST_DECADE as bars, a row per type: the year page's
--- month chart, by year. A strip that scrolls back from this year; the table
--- below has the counts before it.
local function yearChart(m)
	local last = m.today.year
	local axis = {}
	for year = FIRST_DECADE, last do
		table.insert(axis, {
			-- Plain: a label this small is not a control, and the table links
			-- every year.
			text = tostring(year),
			note = year == last and 'so far' or nil,
			major = year % 10 == 0,
		})
	end
	local rows = {}
	for _, t in ipairs(m.types) do
		local counts = {}
		for year = FIRST_DECADE, last do
			local c = m.cells[year] and m.cells[year][t.key]
			table.insert(counts, c and c.new or 0)
		end
		table.insert(rows, { kind = t.kind, counts = counts, label = t.label })
	end
	local chart = YearInReview.chart(axis, rows, {
		scroll = 'New attractions each year, ' .. FIRST_DECADE .. ' to ' .. last,
		foot = 'New openings only. Each row is scaled to its own busiest year.',
	})
	if chart == '' then return '' end
	-- The chart opens with its finding: the busiest finished year. This year is
	-- left out, as its total is the figure at the top of the page. On a tie the
	-- newest year wins.
	local peak
	for _, year in ipairs(m.years) do
		if year < last and (not peak or m.sum[year].new > m.sum[peak].new) then peak = year end
	end
	local lede = ''
	if peak and m.sum[peak].new > 0 then
		lede = tostring(mw.html.create('p'):addClass('cp-yh__lede'):wikitext(
			'Peaked at ' .. num(m.sum[peak].new) .. ' attractions opened in ' .. peak .. '.')) .. '\n'
	end
	return head('Year by year', 'Newest on the right, back to ' .. FIRST_DECADE) .. '\n' .. lede .. chart
end

local function everyYear(m)
	local first = m.years[#m.years]
	local parts = { head('Every year', first and ('Newest first, back to ' .. first) or nil) }

	local root = mw.html.create('div'):addClass('cp-yh__table')
	-- Before the table: it says what the type columns count.
	root:tag('p'):addClass('cp-yh__sub cp-yh__table-note')
		:wikitext('Moved and closed count all types together.')
	local header = root:tag('div'):addClass('cp-yh__row cp-yh__row--head')
	header:tag('span'):wikitext('Year')
	header:tag('span')
	for _, t in ipairs(m.types) do
		local th = header:tag('span')
		th:tag('span'):addClass('cp-yh__swatch cp-yh__swatch--' .. t.kind)
		th:wikitext(t.label)
	end
	header:tag('span'):wikitext('Total new')
	header:tag('span'):wikitext('Moved')
	header:tag('span'):wikitext('Closed')

	local currentStart = m.today.year - m.today.year % 10
	local hasAnnounced = false
	for _, t in ipairs(m.types) do
		if m.announced[t.key] > 0 then hasAnnounced = true end
	end

	-- A decade is a native <details>, through Extension:Details: one built with
	-- mw.html is escaped by the sanitiser and prints as text. Its summary is a
	-- row on the same columns, holding the decade's sums and no bar: a decade
	-- measured on a year's scale would overrun it tenfold.
	for i, decade in ipairs(decades(m, hasAnnounced and currentStart or nil)) do
		-- Tagless, so the cells are the summary's own grid items.
		local summary = mw.html.create()
		-- The label alone: the current year's row already says "so far".
		summary:tag('span'):addClass('cp-yh__decade-label'):wikitext(decade.label)
		summary:tag('span')
		local sum = { new = 0, moved = 0, closed = 0 }
		for _, year in ipairs(decade.years) do
			for k in pairs(sum) do sum[k] = sum[k] + m.sum[year][k] end
		end
		for _, t in ipairs(m.types) do
			local total = 0
			for _, year in ipairs(decade.years) do total = total + m.cells[year][t.key].new end
			number(summary, total, word(total, t.key))
		end
		number(summary, sum.new, 'new', nil, 'cp-yh__num--total')
		number(summary, sum.moved, 'moved')
		number(summary, sum.closed, 'closed')

		local body = mw.html.create('div'):addClass('cp-yh__decade-body')
		if decade.start == currentStart and hasAnnounced then announcedRow(body, m) end
		for _, year in ipairs(decade.years) do
			yearRow(body, m, year, year == m.today.year and 'so far' or nil)
		end
		root:wikitext(Details.getWikitext({
			summary = { content = tostring(summary), class = 'cp-yh__row cp-yh__row--decade' },
			details = { content = tostring(body), class = 'cp-yh__decade', open = i <= OPEN_DECADES },
		}))
	end
	table.insert(parts, tostring(root))
	return table.concat(parts, '\n')
end

--- @param m table  from p.model
--- @return string
function p.render(m)
	return table.concat({ thisYear(m), yearChart(m), everyYear(m) }, '\n')
end

--------------------------------------------------------------------------------
-- Entry
--------------------------------------------------------------------------------

--- {{#invoke:YearHub|main|year={{CURRENTYEAR}}|month={{CURRENTMONTH}}|day={{CURRENTDAY}}}}
function p.main(frame)
	local args = frame.args
	local today = { year = tonumber(args.year) or tonumber(os.date('%Y')) }
	-- The chart is Module:YearInReview's and brings its own stylesheet.
	local styles = frame:extensionTag{ name = 'templatestyles',
		args = { src = 'Module:YearHub/styles.css' } } .. YearInReview.chartStyles(frame)
	-- cp-module-page: Common.css drops Edit and the page footer, so the line
	-- under the description is how a reader learns what to edit instead.
	local source = tostring(mw.html.create('p'):addClass('cp-yh__source')
		:wikitext('Counted from attraction articles. Edit one to change a number.'))
	return '<div class="cp-yh cp-module-page">' .. styles .. '\n' .. source .. '\n'
		.. p.render(p.model(today)) .. '\n</div>'
end

return p
