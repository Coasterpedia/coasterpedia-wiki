require('strict')

--- @module NewAndUpcoming
--- The main page's "what's new" band: three list cards — recently opened,
--- opening soon, recently created — each a ranked top-N across the wiki's three
--- attraction tables and its park table. "Recently created" also reads the
--- manufacturer table and the three product tables.
---
--- The renderer only: the rows come from Module:Milestones and the photos from
--- Module:LeadImage, which the country page reads too (DR-004 §11).
---
--- One #invoke per card rather than one for the whole band, so each previews on
--- its own and the band can be reordered in wikitext. Nothing is shared between
--- the invokes: module state never crosses an #invoke boundary, so every card
--- re-runs its own queries.
---
--- Styles live in Template:Main page/whatsnew/styles.css, injected once by the
--- band's template — this module emits no <templatestyles>. Those rules add to
--- .home-card rather than overriding any of it, so they hold whichever order
--- TemplateStyles happens to inject the two sheets in.

local Scope = require('Module:Scope')
local Milestones = require('Module:Milestones')
local LeadImage = require('Module:LeadImage')
local cargoUtils = require('Module:CargoUtils')
local FuzzyDate = require('Module:FuzzyDate')
local getArgs = require('Module:Arguments').getArgs
local lang = mw.language.getContentLanguage()

local p = {}

-- The word each row calls itself by in the subtitle. It leads every subtitle,
-- which is what lets a park sit among the attractions and still read as one.
local KIND_WORD = { coaster = 'Coaster', ride = 'Ride', slide = 'Water slide', park = 'Park' }

-- A firm or a product says so in Scope's own label ("Water slide product"). Its
-- kind cannot: a coaster product's kind is 'coaster', the same as a coaster's.
local LABELLED_FAMILY = { company = true, product = true }

--- @param row table
--- @return string|nil
local function kindWord(row)
	if LABELLED_FAMILY[row.family] then return row.label end
	return KIND_WORD[row.kind]
end

-- Rows shown per card. The queries, the precision rules, the tie-breaks and the
-- park-day collapse are Module:Milestones'; this module only draws.
local SHOW = 10

-- Rows fetched per table. The overshoot is what makes the merge honest: Cargo
-- has no UNION, so each table is ranked separately, and only by fetching a full
-- card's worth from each is the top SHOW overall guaranteed.
local FETCH_PER_TABLE = 10

-- The two opening cards fetch deeper, because they drop rows after the merge:
-- a park that opens with fifteen slides would otherwise consume that table's
-- whole fetch and cost the card the genuinely recent slides queued behind it.
-- Thirty is comfortably past the largest single opening the wiki records.
local FETCH_WITH_SUPPRESSION = 30

-- Thumbnails are displayed in a 44px square and cropped to it by CSS, so the
-- file is requested wider than the box: a landscape photo at 120px comes back
-- around 120x68, which still has pixels to spare once cover-cropping scales it
-- down to 44. Requesting 44px instead would hand us a 44x25 strip to upscale.
local THUMB_WIDTH = 120

-- A creation date is a timestamp; it is shown to the day.
local PRECISION_DAY = '1'

--------------------------------------------------------------------------------
-- Thumbnails
--------------------------------------------------------------------------------

--- One thumbnail per row, through Module:LeadImage: an Image= on the article
--- wins, everything else takes the same lead photo the article's infobox does.
--- An Image= that resolves to nothing -- a red link, or a logo -- leaves the
--- row on the placeholder rather than costing a second round of queries.
---
--- @param rows table[]
--- @return table<string, string>  page -> File page name
local function resolveThumbnails(rows)
	local lookups = {}
	for _, row in ipairs(rows) do
		-- No photo is filed against a firm or a product, so without an Image=
		-- the cascade has nothing to find and is not asked.
		local hasImage = row.image and row.image ~= ''
		if hasImage or not LABELLED_FAMILY[row.family] then
			table.insert(lookups, { page = row.page, image = row.image, kind = row.kind })
		end
	end
	return LeadImage.forRows(lookups)
end

--------------------------------------------------------------------------------
-- Rendering
--------------------------------------------------------------------------------

--- The two lines of the date column: the finest unit the date actually claims,
--- and the coarser context beneath it.
---
--- The date leads the row because it is the field every row has and the one the
--- card is ordered by; the photo, which four rows in five do not have, does not.
--- So the column has to render every precision the data carries at the same
--- width, and say only what it knows:
---
---     day    19 / Aug      a firm date; the year joins the month line when it
---                          is not the current one, since a card can reach two
---                          years back and "31 Jul" alone would not say which
---     month  Dec / —       the day is unknown, so the month is promoted to the
---                          top line rather than invented as the 1st
---     year   2027 / —      likewise the year, which is most of "opening soon"
---
--- Precision 0 is a timestamp; it is treated as a day, which is what a page
--- creation date wants.
---
--- @param date string|nil   Cargo date, 'YYYY-MM-DD' or with a time
--- @param precision string|nil  Cargo's date precision
--- @return string|nil, string|nil  top line, second line
local function dateParts(date, precision)
	if not date or date == '' then return nil, nil end

	local year = lang:formatDate('Y', date)
	-- No timestamp: the year the page is being parsed in.
	local currentYear = lang:formatDate('Y')

	if precision == '3' then
		return year, nil
	end

	local month = lang:formatDate('M', date)
	if precision == '2' then
		return month, year ~= currentYear and year or nil
	end

	if year ~= currentYear then
		month = month .. ' ' .. year
	end
	return lang:formatDate('j', date), month
end

--- 'ship' is how the wiki records a park that is a cruise ship. It sits in the
--- country column but it is not a country, so it is never printed as written.
---
--- @param value string|nil
--- @return string|nil
local function countryLabel(value)
	local country = cargoUtils.cleanName(value)
	if not country then return nil end
	if country:lower() == 'ship' then return 'Cruise ship' end
	return country
end

--- Where the row is, in the few words the column has room for.
---
--- An attraction is placed by its park and then its country — the park is what
--- an attraction is normally identified by, and the country is what says
--- whether it is anywhere near the reader. A park is placed by its country
--- alone: its own title is already the place, so repeating a town there would
--- spend the width saying nothing.
---
--- Town and state stand in for the park on the travelling and unsited rides
--- that have none, and for the country on the rare park that records no
--- country.
---
--- A manufacturer is placed by its country, as a park is. A product has no
--- place, so its maker stands there instead.
---
--- @param row table
--- @return string|nil
local function placeFor(row)
	if row.family == 'product' then
		return cargoUtils.cleanName(row.manufacturer)
	end

	local country = countryLabel(row.country)
	if row.family == 'company' then return country end

	local local_parts = {}
	for _, value in ipairs({ row.location, row.state }) do
		local cleaned = cargoUtils.cleanName(value)
		if cleaned then local_parts[#local_parts + 1] = cleaned end
	end
	local locality = #local_parts > 0 and table.concat(local_parts, ', ') or nil

	if row.kind == 'park' then
		return country or locality
	end

	local parts = {}
	local anchor = cargoUtils.cleanName(row.park) or locality
	if anchor then parts[#parts + 1] = anchor end
	if country then parts[#parts + 1] = country end
	if #parts == 0 then return nil end
	return table.concat(parts, ', ')
end

--- The line under the title: what the row is, then where it is.
---
--- The kind leads it. The card mixes parks with attractions now, and a reader
--- scanning down the titles needs the answer said rather than inferred from the
--- shape of the line — a park's subtitle differing only by having no park name
--- in it is not a difference anyone reads at this size. It is also the one part
--- of the line that is never missing, so a row with no place recorded keeps its
--- second line instead of collapsing.
---
--- @param row table
--- @return string|nil
local function subtitleFor(row)
	local parts = {}
	local word = kindWord(row)
	if word then parts[#parts + 1] = word end
	local place = placeFor(row)
	if place then parts[#parts + 1] = place end
	if #parts == 0 then return nil end
	return table.concat(parts, ' · ')
end

--- @param row table
--- @return string
local function titleFor(row)
	return cargoUtils.cleanName(row.name) or row.page or ''
end

--- One row: the date, then a linked title with the kind and the location
--- beneath it, then the photo if there is one. The link is the row's only anchor — the
--- stylesheet stretches it over the whole row — so nothing else here may be a
--- link.
---
--- The date column is emitted even for a row that somehow has no date, so that
--- every title in the card starts at the same x. The thumbnail is not: it sits
--- at the trailing edge, where its absence costs nothing but a little more room
--- for the title, so a photoless row needs no placeholder to stay in line.
---
--- @param row table
--- @param datePrimary string|nil  the date's top line
--- @param dateSecondary string|nil  the line under it, if the date carries one
--- @param file string|nil  File page name for the thumbnail, if one was found
--- @param dateAbove string|nil  a word over the top line, "Late" over "2028"
--- @return mw.html
local function renderRow(row, datePrimary, dateSecondary, file, dateAbove)
	local node = mw.html.create('div'):addClass('home-list__row')

	local date = node:tag('div'):addClass('home-list__date')
	if dateAbove then
		date:tag('div'):addClass('home-list__date-secondary'):wikitext(dateAbove)
	end
	if datePrimary then
		date:tag('div'):addClass('home-list__date-primary'):wikitext(datePrimary)
	end
	if dateSecondary then
		date:tag('div'):addClass('home-list__date-secondary'):wikitext(dateSecondary)
	end

	local text = node:tag('div'):addClass('home-list__text')
	text:tag('div')
		:addClass('home-list__title')
		:wikitext('[[' .. row.page .. '|' .. titleFor(row) .. ']]')

	local subtitle = subtitleFor(row)
	if subtitle then
		text:tag('div'):addClass('home-list__subtitle'):wikitext(subtitle)
	end

	if file then
		-- link= is empty on purpose. The row already carries one anchor stretched
		-- over the whole of it, so a linked image would be a second link to the
		-- same page — noise for anyone tabbing through or on a screen reader.
		-- alt= is empty for the same reason: the title beside it names the subject.
		node:tag('div')
			:addClass('home-list__thumb')
			:wikitext('[[' .. file .. '|' .. THUMB_WIDTH .. 'px|link=|alt=]]')
	end

	return node
end

--- @param props table  title, rows, dateFor(row), more, moreLabel, empty
--- @return string
local function renderCard(props)
	local card = mw.html.create('div'):addClass('home-card home-list-card')

	local header = card:tag('div'):addClass('home-list-card__header')
	header:tag('div'):addClass('home-card__header'):wikitext(props.title)
	if props.more and props.more ~= '' then
		header:tag('div')
			:addClass('home-list-card__more')
			:wikitext('[[' .. props.more .. '|' .. (props.moreLabel or 'View all') .. ']]')
	end

	local list = card:tag('div'):addClass('home-list')
	if #props.rows == 0 then
		-- An empty card still renders: dropping it would leave a hole in a
		-- three-column grid, which reads as a bug rather than as no news.
		list:tag('div'):addClass('home-list__empty'):wikitext(props.empty)
	else
		local files = resolveThumbnails(props.rows)
		for _, row in ipairs(props.rows) do
			local primary, secondary, above = props.dateFor(row)
			list:node(renderRow(row, primary, secondary, files[row.page], above))
		end
	end

	return tostring(card)
end

--------------------------------------------------------------------------------
-- Cards
--------------------------------------------------------------------------------

--- Parks and attractions whose Opened date has passed, newest first, with the
--- attractions that opened on their park's day collapsed into the park row.
---
--- Day precision only, and capped at two years back so a thin patch in the data
--- surfaces a short card rather than a list of things that opened in 2019.
function p.recently_opened(frame)
	local args = getArgs(frame)
	local rows = Milestones.forScope(Scope.new(), {
		event = 'opened', when = 'past', withinYears = 2, precision = 'day',
		fetch = FETCH_WITH_SUPPRESSION, limit = SHOW, collapseIntoPark = true,
		-- A card is decoration: a failed query costs rows, never the main page.
		safe = true,
	})

	return renderCard({
		title = args.title or 'Recently opened',
		rows = rows,
		more = args.more,
		moreLabel = args.morelabel,
		empty = 'No recent openings recorded.',
		dateFor = function(row)
			return dateParts(row.date, row.precision)
		end,
	})
end

--- Parks and attractions with a future Opening date, soonest first, collapsed
--- to the park the same way "recently opened" is.
---
--- Unlike the other two cards this one keeps every precision, because almost
--- nothing here has a firm date: of the ~69 future openings on the wiki, 2 name
--- a day and 3 a month. The date column renders each at the precision it
--- actually has, so a year-only entry reads "2027" rather than claiming 1 January.
function p.opening_soon(frame)
	local args = getArgs(frame)
	local rows = Milestones.forScope(Scope.new(), {
		event = 'opening', when = 'future', order = 'asc',
		fetch = FETCH_WITH_SUPPRESSION, limit = SHOW, collapseIntoPark = true, safe = true,
	})

	return renderCard({
		title = args.title or 'Opening soon',
		rows = rows,
		more = args.more,
		moreLabel = args.morelabel,
		empty = 'No announced openings.',
		dateFor = function(row)
			local _, vague = FuzzyDate.format(row.edtf)
			if vague then
				local above, year, below = FuzzyDate.stack(row.edtf)
				return year, below, above
			end
			return dateParts(row.date, row.precision)
		end,
	})
end

--- The newest park, attraction, manufacturer and product articles, by page
--- creation date.
---
--- Unlike the two opening cards, nothing collapses here: a park and its rides
--- written up on the same day is an editor's afternoon, not one event, and
--- folding the rides into the park would hide genuinely new articles. So a
--- park is one row among the rest, told apart by the "Park" its subtitle leads
--- with, and a firm or a product by "Manufacturer" or "Ride product".
function p.recently_created(frame)
	local args = getArgs(frame)
	local rows = Milestones.forScope(Scope.new(), {
		event = 'created', fetch = FETCH_PER_TABLE, limit = SHOW, safe = true,
	})

	return renderCard({
		title = args.title or 'Recently created',
		rows = rows,
		more = args.more,
		moreLabel = args.morelabel,
		empty = 'No new articles.',
		dateFor = function(row)
			return dateParts(row.date, PRECISION_DAY)
		end,
	})
end

return p
