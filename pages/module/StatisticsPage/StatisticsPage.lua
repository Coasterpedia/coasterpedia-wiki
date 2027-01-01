--[[
	Module:StatisticsPage

	Coasterpedia:Statistics: what the wiki holds, in numbers. Layer 3 of DR-004
	§11: it asks Counts, TimeSeries, ValueTally and ManufacturerTally under the
	empty scope, the whole wiki, and draws the rows. Its one query of its own is
	when articles and files were created, which is not a question about
	attractions.

	* NO CHART SCRIPT. Every chart is bars in HTML with its count on it, so the
	  page needs neither Module:Chart data nor the Charts gadget. The growth
	  chart's year and quarter switch is Module:Segmented: without its gadget
	  the two views stack under their names.
	* EVERY COUNT LINKS TO ITS LIST in the attractions browser, so a count here
	  has to be the browser's count. That is why types are read from every
	  Category column and countries are linked with loc=current.
	* TODAY COMES FROM THE PAGE, as {{CURRENTYEAR}} and {{CURRENTMONTH}}. It also passes
	  {{CURRENTDAY}}, unread, so the parser cache expires daily.
	* A MODULE WRITES THIS PAGE. The root carries cp-module-page, so Common.css
	  gives it a Special-page header and no page footer (CLAUDE.md, "The page's
	  chrome follows who writes it").
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local Scope = require('Module:Scope')
local Counts = require('Module:Counts')
local TimeSeries = require('Module:TimeSeries')
local ValueTally = require('Module:ValueTally')
local ManufacturerTally = require('Module:ManufacturerTally')
local YearInReview = require('Module:YearInReview')
local Share = require('Module:Share')
local Segmented = require('Module:Segmented')

local lang = mw.language.getContentLanguage()

local p = {}

--------------------------------------------------------------------------------
-- Configuration
--------------------------------------------------------------------------------

--- The four kinds, in the site's canonical order and at equal size. `browser`
--- is underscored: a space would end the external link it goes into.
local KINDS = {
	{ kind = 'coaster', table = 'Roller_Coasters', label = 'Roller coasters', short = 'Coasters',
	  one = 'coaster', many = 'coasters', browser = 'Coasters' },
	{ kind = 'ride', table = 'Rides', label = 'Rides', short = 'Rides',
	  one = 'ride', many = 'rides', browser = 'Rides' },
	{ kind = 'slide', table = 'Water_Slides', label = 'Water slides', short = 'Water slides',
	  one = 'water slide', many = 'water slides', browser = 'Water_slides' },
	{ kind = 'park', table = 'Amusement_Parks', label = 'Parks', short = 'Parks',
	  one = 'park', many = 'parks', browser = 'Parks' },
}

--- The three that are attractions. A park is never a segment in the same bar:
--- its green can't be told from the ride orange by every reader (DR-001).
local ATTRACTIONS = { KINDS[1], KINDS[2], KINDS[3] }

--- The statuses this page names, as the country pages' tiles bundle them.
--- Whatever is left is cancelled or unknown, under Other.
local STATUSES = {
	{ label = 'Operating', word = 'operating', statuses = { 'operating' } },
	{ label = 'Not operating', word = 'not operating',
	  statuses = { 'standing but not operating', 'in storage', 'under refurbishment' } },
	{ label = 'Upcoming', word = 'upcoming', statuses = { 'under construction', 'planned' } },
	{ label = 'Defunct', word = 'defunct', statuses = { 'defunct' } },
}

--- The first decade with a column. Everything earlier shares one.
local FIRST_DECADE = 1900

local PLACES = 10
local MAKERS = 10
local TYPES_SHOWN = 8

--- The further type columns the browser's Type filter reads, for coasters and
--- water slides. Rides has Category1 alone, and naming another kills the query.
local MORE_TYPES = { 'Category2', 'Category3', 'Category4', 'Category5', 'Category6' }

--- Country values whose page title is not how they read.
local COUNTRY_NAMES = { USA = 'United States', UK = 'United Kingdom', UAE = 'United Arab Emirates' }

--------------------------------------------------------------------------------
-- Model
--------------------------------------------------------------------------------

--- Articles and files still here, by when each was created. A quarter's key is
--- year * 4 + 0 to 3, so quarters sort and step as plain numbers.
--- @return table  `{ years, quarters }`, each `{ articles = { [key] = n }, files }`
local function created()
	local out = {
		years = { articles = {}, files = {} },
		quarters = { articles = {}, files = {} },
	}
	-- From the month, because Cargo refuses QUARTER() and with it the query.
	local rows = cargo.query('_pageData', 'YEAR(_creationDate)=Year,FLOOR((MONTH(_creationDate)+2)/3)=Quarter,'
		.. '_pageNamespace=Namespace,COUNT(*)=N', {
		where = '_pageNamespace IN (0,6) AND _isRedirect=false',
		groupBy = 'Year,Quarter,_pageNamespace',
		limit = '1000',
	})
	for _, row in ipairs(rows) do
		local year, quarter = tonumber(row.Year), tonumber(row.Quarter)
		if year and quarter then
			local what = tonumber(row.Namespace) == 6 and 'files' or 'articles'
			local n, key = tonumber(row.N) or 0, year * 4 + quarter - 1
			out.years[what][year] = (out.years[what][year] or 0) + n
			out.quarters[what][key] = (out.quarters[what][key] or 0) + n
		end
	end
	return out
end

local function sum(rows)
	local n = 0
	for _, row in ipairs(rows) do n = n + row.total end
	return n
end

--- Everything the page says, gathered before anything is drawn.
--- @param today table  `{ year, month }`
--- @return table
function p.model(today)
	checkType('Module:StatisticsPage.model', 1, today, 'table')
	local wiki = Scope.new()
	local m = { today = today, site = mw.site.stats, created = created() }

	m.counts = {}
	for _, row in ipairs(Counts.forScope(wiki)) do m.counts[row.kind] = row end
	m.attractions = 0
	for _, k in ipairs(ATTRACTIONS) do m.attractions = m.attractions + m.counts[k.kind].total end
	m.products = sum(Counts.forScope(wiki, { families = { 'product' } }))
	m.manufacturers = sum(Counts.forScope(wiki, { families = { 'company' } }))

	m.decades = {}
	for _, s in ipairs(TimeSeries.forScope(wiki, { period = 'decade', attractionsOnly = true }).series) do
		m.decades[s.kind] = s.counts
	end

	-- Ranked by attractions, so parks come along without deciding the order.
	-- Cruise ships are stored as parks whose country is "ship", in either case.
	m.countries = {}
	local tables = {}
	for _, k in ipairs(KINDS) do table.insert(tables, k.table) end
	for _, row in ipairs(ValueTally.forScope(wiki, 'Country', { tables = tables })) do
		if row.value:lower() ~= 'ship' then
			row.attractions = row.total - (row.counts.park or 0)
			table.insert(m.countries, row)
		end
	end
	table.sort(m.countries, function(a, b)
		if a.attractions ~= b.attractions then return a.attractions > b.attractions end
		return a.value < b.value
	end)

	m.makers = ManufacturerTally.forScope(wiki, { limit = MAKERS })

	local function types(tableName, also)
		return ValueTally.forScope(wiki, 'Category1', { tables = { tableName }, also = also, limit = TYPES_SHOWN })
	end
	m.types = {
		coaster = types('Roller_Coasters', MORE_TYPES),
		ride = types('Rides'),
		slide = types('Water_Slides', MORE_TYPES),
	}
	-- Class is a list on Water_Slides alone: a slide ridden two ways is in both.
	m.classes = {
		coaster = ValueTally.forScope(wiki, 'Class', { tables = { 'Roller_Coasters' } }),
		slide = ValueTally.forScope(wiki, 'Class', { tables = { 'Water_Slides' }, list = true }),
	}
	return m
end

--------------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------------

local function num(n)
	return lang:formatNum(n)
end

--- A link into the attractions browser, in external-link syntax as the country
--- and year pages write theirs.
local function browse(kind, query, text)
	return '<span class="plainlinks">[' .. tostring(mw.uri.fullUrl(kind.browser, query or {}))
		.. ' ' .. text .. ']</span>'
end

--- Bare, never wrapped in HTML: Parsoid ends a heading's section where its
--- wrapper closes, and Citizen's collapse arrow would then hide nothing.
local function head(title)
	return '\n== ' .. title .. ' ==\n'
end

--- The finding a section opens with.
local function lede(text)
	return tostring(mw.html.create('p'):addClass('cp-stats__lede'):wikitext(text)) .. '\n'
end

local function note(text)
	return tostring(mw.html.create('p'):addClass('cp-stats__note'):wikitext(text))
end

--- "a quarter of all articles", but "one in 12 articles" and "nearly all
--- articles". `of` joins a fraction to its noun. nil when there is no share.
local function shareOf(n, total, of, noun)
	local words = Share.words(n, total)
	if not words then return nil end
	if words:find(' in ', 1, true) or words:find('all$') then return words .. ' ' .. noun end
	return words .. ' ' .. of .. ' ' .. noun
end

--- The largest value in a set of counts and its key. The newest wins a tie.
local function peak(counts)
	local at
	for key, n in pairs(counts) do
		if n > 0 and (not at or n > counts[at] or (n == counts[at] and key > at)) then at = key end
	end
	return at, at and counts[at] or 0
end

--- Every row's figures as a sentence, for a reader who can't see which bar
--- stands over which label.
local function inWords(title, axis, rows)
	local out = {}
	for _, row in ipairs(rows) do
		local parts = {}
		for i, col in ipairs(axis) do
			table.insert(parts, (col.words or col.text) .. ' ' .. num(row.counts[i] or 0))
		end
		table.insert(out, row.label .. ' ' .. title .. ': ' .. table.concat(parts, ', ') .. '.')
	end
	return tostring(mw.html.create('p'):addClass('t-visually-hidden'):wikitext(table.concat(out, ' ')))
end

--- A table: what each row is, a bar, then a number per column.
---
--- @param opts table  `first` (the first column's heading), `columns` (each
---		   `{ label, one, many, kind, strong }`), `rows` (each `{ name, whole,
---		   segments = { { kind, n } }, cells = { { n, link } } }`). A full bar
---		   is `whole`.
local function figures(opts)
	local root = mw.html.create('table'):addClass('cp-stats__table')
	local header = root:tag('tr'):addClass('cp-stats__row--head')
	header:tag('th'):attr('scope', 'col'):wikitext(opts.first)
	header:tag('td'):addClass('cp-stats__bar-cell')
	for _, col in ipairs(opts.columns) do
		local th = header:tag('th'):attr('scope', 'col')
		if col.kind then
			th:tag('span'):addClass('cp-stats__swatch cp-stats__fill--' .. col.kind)
		end
		th:wikitext(col.label)
	end

	for _, row in ipairs(opts.rows) do
		local tr = root:tag('tr')
		tr:tag('th'):attr('scope', 'row'):wikitext(row.name)

		local bar = tr:tag('td'):addClass('cp-stats__bar-cell'):tag('span'):addClass('cp-stats__bar')
		local present = {}
		for _, seg in ipairs(row.segments) do
			if seg.n > 0 then table.insert(present, seg) end
		end
		for i, seg in ipairs(present) do
			local span = bar:tag('span'):addClass('cp-stats__seg cp-stats__fill--' .. seg.kind)
				:css('width', string.format('%.2f%%', 100 * seg.n / row.whole))
			-- Touching type fills take a hairline of page ground (DR-001).
			if i < #present then span:addClass('cp-stats__seg--divided') end
		end

		for i, cell in ipairs(row.cells) do
			local col = opts.columns[i]
			local td = tr:tag('td'):addClass('cp-stats__num')
			if col.strong then td:addClass('cp-stats__num--strong') end
			if cell.n == 0 then
				td:addClass('cp-stats__num--none'):wikitext('—')
			else
				td:wikitext(cell.link or num(cell.n))
				-- Shown only on a phone, where the header row is gone.
				td:tag('span'):addClass('cp-stats__num-word')
					:wikitext(' ' .. (cell.n == 1 and col.one or col.many))
			end
		end
	end
	return tostring(root)
end

--------------------------------------------------------------------------------
-- Sections
--------------------------------------------------------------------------------

--- The page's one display element, then a tile for each kind.
local function overview(m)
	local articles, year = m.site.articles, m.today.year
	local hero = mw.html.create('div'):addClass('cp-stats__figure')
	hero:tag('span'):addClass('cp-stats__figure-number'):wikitext(num(articles))
	local words = hero:tag('span'):addClass('cp-stats__figure-words')
	words:tag('span'):addClass('cp-stats__figure-noun'):wikitext('articles')
	local new = m.created.years.articles[year] or 0
	if new > 0 then
		-- "One in 900" says nothing in the first days of January.
		local line = new * 10 >= articles
			and (lang:ucfirst(Share.words(new, articles)) .. ' were created in ' .. year .. ': ' .. num(new) .. '.')
			or (num(new) .. (new == 1 and ' was' or ' were') .. ' created in ' .. year .. '.')
		words:tag('span'):addClass('cp-stats__figure-line'):wikitext(line)
	end

	local tiles = mw.html.create('div'):addClass('cp-stats__tiles')
	local rest = articles
	for _, k in ipairs(KINDS) do
		local n = m.counts[k.kind].total
		rest = rest - n
		local tile = tiles:tag('div'):addClass('cp-stats__tile')
		tile:tag('div'):addClass('cp-stats__tile-rule cp-stats__fill--' .. k.kind)
		tile:tag('div'):addClass('cp-stats__tile-number'):wikitext(num(n))
		tile:tag('div'):addClass('cp-stats__tile-label'):wikitext(browse(k, nil, k.label))
		local share = shareOf(n, articles, 'of all', 'articles')
		if share then tile:tag('div'):addClass('cp-stats__tile-detail'):wikitext(lang:ucfirst(share)) end
	end

	local out = tostring(hero) .. tostring(tiles)
	if rest > 0 then
		out = out .. tostring(mw.html.create('p'):addClass('cp-stats__rest'):wikitext(
			'The other ' .. num(rest) .. ' articles include ' .. num(m.products)
			.. ' [[:Category:Products|products]] and ' .. num(m.manufacturers)
			.. ' [[:Category:Manufacturers|manufacturers]].'))
	end
	return out
end

--- One view of the growth chart: its finding, then articles and files as rows.
---
--- @param set table  `{ articles, files }`, counts by a key that steps by one
--- @param last number  the key of the period still running
--- @param period string  'year' or 'quarter'
--- @param label function  key -> its axis column; `words` is its full name
local function growthView(set, last, period, label)
	local first = last
	for _, counts in pairs(set) do
		for key in pairs(counts) do first = math.min(first, key) end
	end

	local axis = {}
	local rows = {
		{ kind = 'site', label = 'Articles', counts = {} },
		{ kind = 'site', label = 'Files', counts = {} },
	}
	for key = first, last do
		local col = label(key)
		if key == last then col.note = (col.note and (col.note .. ' ') or '') .. 'so far' end
		table.insert(axis, col)
		table.insert(rows[1].counts, set.articles[key] or 0)
		table.insert(rows[2].counts, set.files[key] or 0)
	end

	local byArticle, byFile = (peak(set.articles)), (peak(set.files))
	local finding = ''
	if byArticle and byArticle == byFile then
		finding = lede('More articles and more files were added in ' .. label(byArticle).words
			.. ' than in any other ' .. period .. '.')
	elseif byArticle and byFile then
		finding = lede('More articles were added in ' .. label(byArticle).words .. ' than in any other '
			.. period .. '. For files, it was ' .. label(byFile).words .. '.')
	end

	return finding .. inWords('created each ' .. period, axis, rows) .. YearInReview.chart(axis, rows, {
		class = 'cp-stats__chart',
		scroll = 'Articles and files created each ' .. period .. ', ' .. label(first).words
			.. ' to ' .. label(last).words,
		foot = 'Counts what is still on the wiki, by the ' .. period .. ' it was created. '
			.. 'Each row is scaled to its own busiest ' .. period .. '.',
	})
end

local function growth(m)
	local today = m.today
	local views = {
		{
			label = 'By year',
			content = growthView(m.created.years, today.year, 'year', function(year)
				return { text = tostring(year), words = tostring(year) }
			end),
		},
		{
			label = 'By quarter',
			content = growthView(m.created.quarters, today.year * 4 + math.floor((today.month - 1) / 3), 'quarter',
				function(key)
					local year, quarter = math.floor(key / 4), 'Q' .. (key % 4 + 1)
					-- The year goes under its first quarter alone, as a landmark.
					local start = key % 4 == 0
					return { text = quarter, words = quarter .. ' ' .. year,
						note = start and tostring(year) or nil, major = start }
				end),
		},
	}

	local tiles = mw.html.create('div'):addClass('cp-stats__tiles')
	for _, t in ipairs({
		{ m.site.files, 'Files', 'Photos, logos and other uploads' },
		{ m.site.edits, 'Edits', 'By people and bots' },
		{ m.site.activeUsers, 'Active accounts', 'In the last 30 days' },
		{ m.site.pages, 'Pages', 'Including files, talk pages and redirects' },
	}) do
		local tile = tiles:tag('div'):addClass('cp-stats__tile cp-stats__tile--plain')
		tile:tag('div'):addClass('cp-stats__tile-number'):wikitext(num(t[1]))
		tile:tag('div'):addClass('cp-stats__tile-label'):wikitext(t[2])
		tile:tag('div'):addClass('cp-stats__tile-detail'):wikitext(t[3])
	end

	return table.concat({
		head('Wiki growth'),
		Segmented.render(views, { label = 'Show growth' }),
		tostring(tiles),
	})
end

local function byStatus(m)
	local columns = {}
	for _, s in ipairs(STATUSES) do
		table.insert(columns, { label = s.label, one = s.word, many = s.word, strong = #columns == 0 })
	end
	table.insert(columns, { label = 'Other', one = 'other', many = 'other' })

	local rows, operating, all = {}, 0, 0
	for _, k in ipairs(KINDS) do
		local row = m.counts[k.kind]
		local cells, named = {}, 0
		for _, s in ipairs(STATUSES) do
			local n = Counts.sum(row, s.statuses)
			named = named + n
			table.insert(cells, { n = n, link = browse(k, { status = table.concat(s.statuses, ',') }, num(n)) })
		end
		table.insert(cells, { n = row.total - named })
		operating, all = operating + cells[1].n, all + row.total
		table.insert(rows, {
			name = k.label, whole = math.max(row.total, 1),
			segments = { { kind = k.kind, n = cells[1].n } }, cells = cells,
		})
	end

	local share = shareOf(operating, all, 'of the', 'attractions and parks')
	return table.concat({
		head('By status'),
		share and lede(lang:ucfirst(share) .. ' we document are operating: ' .. num(operating)
			.. ' of ' .. num(all) .. '.') or '',
		figures({ first = 'Type', columns = columns, rows = rows }),
		note('Each bar shows the part that is operating. Not operating means standing, in storage or being '
			.. 'refurbished. Other means cancelled or unknown.'),
	})
end

local function byDecade(m)
	local current = m.today.year - m.today.year % 10
	local axis = { { text = 'Before', note = tostring(FIRST_DECADE), words = 'before ' .. FIRST_DECADE } }
	for decade = FIRST_DECADE, current, 10 do
		table.insert(axis, { text = decade .. 's', note = decade == current and 'so far' or nil })
	end

	local rows, totals, dated = {}, {}, 0
	for _, k in ipairs(ATTRACTIONS) do
		local counts = {}
		for i = 1, #axis do counts[i] = 0 end
		for decade, n in pairs(m.decades[k.kind] or {}) do
			local i = decade < FIRST_DECADE and 1 or (decade - FIRST_DECADE) / 10 + 2
			if counts[i] then
				counts[i] = counts[i] + n
				dated = dated + n
				if i > 1 then totals[decade] = (totals[decade] or 0) + n end
			end
		end
		table.insert(rows, { kind = k.kind, label = k.label, counts = counts })
	end

	local top, n = peak(totals)
	local undated = m.attractions - dated
	return table.concat({
		head('By decade'),
		top and lede('More attractions opened in the ' .. top .. 's than in any other decade: ' .. num(n) .. '.') or '',
		inWords('by the decade they opened', axis, rows),
		YearInReview.chart(axis, rows, {
			class = 'cp-stats__chart',
			scroll = 'Attractions by the decade they opened',
			foot = 'Includes attractions that have closed, and counts each from when it opened where it is now. '
				.. (undated > 0 and (num(undated) .. ' have no certain opening date and are left out. ') or '')
				.. 'Each row is scaled to its own busiest decade.',
		}),
		note('[[Attractions by year|See every year]]'),
	})
end

--- The attraction columns a ranking shares.
local function typeColumns()
	local out = {}
	for _, k in ipairs(ATTRACTIONS) do
		table.insert(out, { label = k.short, one = k.one, many = k.many, kind = k.kind })
	end
	return out
end

--- A ranking row's bar and type cells. `query` filters the browser to the row.
local function typeCells(row, query)
	local segments, cells = {}, {}
	for _, k in ipairs(ATTRACTIONS) do
		local n = row.counts[k.kind] or 0
		table.insert(segments, { kind = k.kind, n = n })
		table.insert(cells, { n = n, link = browse(k, query, num(n)) })
	end
	return segments, cells
end

local function byCountry(m)
	if #m.countries == 0 then return '' end
	local columns = typeColumns()
	table.insert(columns, { label = 'Attractions', one = 'attraction', many = 'attractions', strong = true })
	table.insert(columns, { label = 'Parks', one = 'park', many = 'parks', kind = 'park' })

	local rows, held, whole = {}, 0, 0
	for i, row in ipairs(m.countries) do
		whole = whole + row.attractions
		if i <= 5 then held = held + row.attractions end
		if i <= PLACES then
			-- loc=current: the browser's country filter also takes past locations,
			-- and nothing here counts those.
			local query = { country = row.value, loc = 'current' }
			local segments, cells = typeCells(row, query)
			table.insert(cells, { n = row.attractions })
			local parks = row.counts.park or 0
			table.insert(cells, { n = parks, link = browse(KINDS[4], query, num(parks)) })
			local page = lang:ucfirst(row.value)
			table.insert(rows, {
				name = '[[' .. page .. '|' .. (COUNTRY_NAMES[page] or page) .. ']]',
				whole = m.countries[1].attractions, segments = segments, cells = cells,
			})
		end
	end

	local share = #m.countries > 5 and shareOf(held, whole, 'of', 'the attractions')
	return table.concat({
		head('By country'),
		share and lede('Five countries have ' .. share .. ' with a known country: ' .. num(held) .. ' of ' .. num(whole) .. '.') or '',
		figures({ first = 'Country', columns = columns, rows = rows }),
		note('[[Coasterpedia:Countries|See all ' .. num(#m.countries) .. ' countries]]'),
	})
end

local function byManufacturer(m)
	if #m.makers == 0 then return '' end
	local columns = typeColumns()
	table.insert(columns, { label = 'Total', one = 'in total', many = 'in total', strong = true })
	local rows = {}
	for _, row in ipairs(m.makers) do
		local segments, cells = typeCells(row, { manufacturer = row.target })
		table.insert(cells, { n = row.total })
		table.insert(rows, {
			name = '[[' .. row.target .. '|' .. row.display .. ']]',
			whole = m.makers[1].total, segments = segments, cells = cells,
		})
	end
	local top = m.makers[1]
	return table.concat({
		head('By manufacturer'),
		lede(top.display .. ' built more of the attractions we document than anyone else: ' .. num(top.total) .. '.'),
		figures({ first = 'Manufacturer', columns = columns, rows = rows }),
		note('[[:Category:Manufacturers|See every manufacturer]]'),
	})
end

--- A card per type of attraction: its most common types, then its classes.
local function byType(m)
	local cards = mw.html.create('div'):addClass('cp-stats__cards')
	local leaders = {}
	for _, k in ipairs(ATTRACTIONS) do
		local types = m.types[k.kind]
		if #types > 0 then
			local top = types[1]
			table.insert(leaders, top.value .. ' (' .. num(top.total) .. ' ' .. k.many .. ')')
			local card = cards:tag('div'):addClass('cp-stats__card')
			card:tag('div'):addClass('cp-stats__card-title'):wikitext(k.label)
			for _, row in ipairs(types) do
				local line = card:tag('div'):addClass('cp-stats__rank')
				line:tag('span'):addClass('cp-stats__rank-name'):wikitext('[[' .. row.value .. ']]')
				line:tag('span'):addClass('cp-stats__bar')
					:tag('span'):addClass('cp-stats__seg cp-stats__fill--' .. k.kind)
						:css('width', string.format('%.2f%%', 100 * row.total / top.total))
				line:tag('span'):addClass('cp-stats__num'):wikitext(browse(k, { type = row.value }, num(row.total)))
			end
			local classes = {}
			for _, row in ipairs(m.classes[k.kind] or {}) do
				table.insert(classes, num(row.total) .. '&nbsp;' .. lang:lcfirst(row.value))
			end
			if #classes > 0 then
				card:tag('div'):addClass('cp-stats__card-foot')
					:wikitext('By class: ' .. table.concat(classes, ' · '))
			end
		end
	end
	if #leaders == 0 then return '' end
	return table.concat({
		head('By type'),
		lede('The most common ' .. (#leaders == 1 and 'type is ' or 'types are ')
			.. mw.text.listToText(leaders) .. '.'),
		tostring(cards),
		note('One attraction can have several types, and some have none recorded.'),
	})
end

--- @param m table  from p.model
--- @return string
function p.render(m)
	return table.concat({
		overview(m), growth(m), byStatus(m), byDecade(m), byCountry(m), byManufacturer(m), byType(m),
	}, '\n')
end

--------------------------------------------------------------------------------
-- Entry
--------------------------------------------------------------------------------

--- {{#invoke:StatisticsPage|renderPage|year={{CURRENTYEAR}}|month={{CURRENTMONTH}}|day={{CURRENTDAY}}}}
function p.renderPage(frame)
	local args = frame.args
	local today = {
		year = tonumber(args.year) or tonumber(os.date('%Y')),
		month = tonumber(args.month) or tonumber(os.date('%m')),
	}
	-- The bar chart is Module:YearInReview's and brings its own stylesheet.
	local styles = YearInReview.chartStyles(frame) .. frame:extensionTag{ name = 'templatestyles',
		args = { src = 'Module:StatisticsPage/styles.css' } }
	-- The header has no Edit button here, so this line says what to edit.
	local source = tostring(mw.html.create('p'):addClass('cp-stats__source')
		:wikitext("Counted from the wiki's articles and files. To change a number, edit the article it counts."))
	return '<div class="cp-stats cp-module-page">' .. styles .. '\n' .. source .. '\n'
		.. p.render(p.model(today)) .. '\n</div>'
end

return p
