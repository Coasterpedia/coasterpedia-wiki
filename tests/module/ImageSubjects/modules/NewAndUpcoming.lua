require('strict')

--- @module NewAndUpcoming
--- The main page's "what's new" band: three list cards — recently opened,
--- opening soon, recently added — each a ranked top-N across the wiki's three
--- attraction tables.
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

local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')
local getArgs = require('Module:Arguments').getArgs

local p = {}

-- The tables every card ranks over. Amusement_Parks is deliberately absent:
-- these cards are about attractions, and a park opening is an order of
-- magnitude rarer event that would sit oddly in the same list.
local TABLES = { 'Roller_Coasters', 'Rides', 'Water_Slides' }

-- Rows pulled per table, and rows shown once the three results are merged. The
-- overshoot is what makes the merge honest: Cargo has no UNION, so each table
-- is ranked separately, and only by fetching a full card's worth from each can
-- the top SHOW overall be guaranteed when one table supplies them all.
local FETCH_PER_TABLE = 10
local SHOW = 10

-- Thumbnails are displayed in a 44px square and cropped to it by CSS, so the
-- file is requested wider than the box: a landscape photo at 120px comes back
-- around 120x68, which still has pixels to spare once cover-cropping scales it
-- down to 44. Requesting 44px instead would hand us a 44x25 strip to upscale.
local THUMB_WIDTH = 120

-- Cargo's date precisions: 0 date+time, 1 day, 2 month, 3 year. A year-only
-- date is stored as 1 January, so any card that ranks by day has to demand
-- precision 1 or it fills up with attractions that "opened on 1 January" —
-- 1431 of the 3549 dated coasters are year-only.
--
-- Where a card selects the precision column it aliases it `Prec`: PRECISION is
-- an SQL reserved word.
local PRECISION_DAY = '1'

--------------------------------------------------------------------------------
-- Fetching
--------------------------------------------------------------------------------

--- The SELECT shared by all three cards. Table-qualified throughout so the
--- joined "recently added" query can reuse it unchanged.
---
--- No precision column here: Cargo rejects a table-qualified `Foo__precision`
--- in a SELECT list (though it accepts one in a WHERE), so the two cards that
--- need it append it unqualified — which is unambiguous, since only the joined
--- card queries more than one table and it has no precision to show.
---
--- @param tableName string
--- @param dateColumn string  the column the card ranks by
--- @param dateTable? string  which table that column lives in (defaults to tableName)
--- @return string
local function selectFields(tableName, dateColumn, dateTable)
	dateTable = dateTable or tableName
	return table.concat({
		tableName .. '._pageTitle=PageTitle',
		tableName .. '.Name=Name',
		tableName .. '.Park=Park',
		tableName .. '.Location=Location',
		tableName .. '.State=State',
		tableName .. '.Country=Country',
		tableName .. '.Image=Image',
		dateTable .. '.' .. dateColumn .. '=SortDate',
	}, ',')
end

--- Run one card's query against each attraction table and merge the results.
---
--- Every query is pcalled: a card is decoration, and the main page must not go
--- down because one table's query failed. A table that errors simply
--- contributes nothing.
---
--- @param spec table  build(tableName) -> tables, fields, queryArgs
--- @return table[]  merged rows, newest/soonest first
local function gather(spec)
	local rows = {}

	for _, tableName in ipairs(TABLES) do
		local tables, fields, args = spec.build(tableName)
		local ok, result = pcall(cargo.query, tables, fields, args)
		if ok and type(result) == 'table' then
			for _, row in ipairs(result) do
				rows[#rows + 1] = row
			end
		end
	end

	-- Cargo dates come back as 'YYYY-MM-DD' (or 'YYYY-MM-DD HH:MM:SS'), so a
	-- plain string comparison is a date comparison. PageTitle breaks ties so the
	-- order is stable across parses rather than dependent on table order.
	table.sort(rows, function(a, b)
		local da, db = a.SortDate or '', b.SortDate or ''
		if da ~= db then
			if spec.ascending then return da < db end
			return da > db
		end
		-- Same date: the firmer one first. Within a table the SQL already does
		-- this; across tables only the merge can, and it matters — every
		-- year-only opening is stored as 1 January, so a genuine 1 January date
		-- would otherwise be buried among them.
		local pa, pb = a.Prec or '', b.Prec or ''
		if pa ~= pb then return pa < pb end
		return (a.PageTitle or '') < (b.PageTitle or '')
	end)

	local top = {}
	for i = 1, math.min(SHOW, #rows) do
		top[i] = rows[i]
	end
	return top
end

--------------------------------------------------------------------------------
-- Thumbnails
--------------------------------------------------------------------------------

--- Map each row's Image= to its File page, dropping the ones that don't resolve
--- to a file or that look like a logo. One query for the whole card.
---
--- This mirrors Module:MainPage's resolveManualImages, logo test and all —
--- that one is a local, so it cannot be shared without promoting it to a
--- module of its own. If a third caller ever appears, that is the moment.
---
--- @param images string[]
--- @return table<string, string>  Image= value -> File page name
local function resolveManualImages(images)
	local resolved = {}
	if #images == 0 then return resolved end

	local rows = cargo.query(
		'_pageData',
		'_pageTitle=PageTitle,_pageName=PageName',
		{
			where = '_pageTitle IN (' .. cargoUtils.quoteList(images) .. ')'
				.. ' AND _pageNamespace = 6'
				.. ' AND (_categories HOLDS NOT LIKE "%logo%" OR _pageName NOT LIKE "%logo%")',
			groupBy = '_pageTitle',
			limit   = SHOW,
		}
	) or {}

	for _, row in ipairs(rows) do
		if row.PageTitle and row.PageTitle ~= '' and row.PageName and row.PageName ~= '' then
			resolved[row.PageTitle] = row.PageName
		end
	end
	return resolved
end

--- One thumbnail per row, resolved in two batched steps.
---
--- An Image= on the article wins, because it is the photo the article itself
--- leads with. Everything else goes through Module:ImageGallery's lead cascade
--- — the same helper the featured card and the browsers use — so a thumbnail
--- here and the infobox on the article agree about which photo represents the
--- subject, rather than picking two different ones.
---
--- pcalled for the same reason the queries are: a missing photo costs a row its
--- picture, never the main page.
---
--- @param rows table[]
--- @return table<string, string>  PageTitle -> File page name
local function resolveThumbnails(rows)
	local manual, photoless = {}, {}
	for _, row in ipairs(rows) do
		if row.Image and row.Image ~= '' then
			manual[#manual + 1] = row.Image
		elseif row.PageTitle and row.PageTitle ~= '' then
			photoless[#photoless + 1] = row.PageTitle
		end
	end

	local resolved = {}
	local ok, found = pcall(resolveManualImages, manual)
	if ok and type(found) == 'table' then resolved = found end

	local leads = {}
	ok, found = pcall(function()
		return require('Module:ImageGallery').leadFilesFor(photoless)
	end)
	if ok and type(found) == 'table' then leads = found end

	local files = {}
	for _, row in ipairs(rows) do
		if row.PageTitle then
			-- An Image= that resolves to nothing — a red link, or a logo — leaves
			-- the row on the placeholder. It is deliberately not rescued by the
			-- cascade: that would mean a second round of queries to save a handful
			-- of rows whose article is telling us it has no usable lead photo.
			local file
			if row.Image and row.Image ~= '' then
				file = resolved[row.Image]
			else
				file = leads[row.PageTitle]
			end
			files[row.PageTitle] = file
		end
	end
	return files
end

--------------------------------------------------------------------------------
-- Rendering
--------------------------------------------------------------------------------

--- The line under the title: where the attraction is. Park first — it is what
--- an attraction is normally identified by — falling back to the place fields
--- for the travelling and unsited rides that have no park.
---
--- @param row table
--- @return string|nil
local function subtitleFor(row)
	local park = cargoUtils.cleanName(row.Park)
	if park then return park end

	local parts = {}
	for _, value in ipairs({ row.Location, row.State, row.Country }) do
		local cleaned = cargoUtils.cleanName(value)
		if cleaned then parts[#parts + 1] = cleaned end
	end
	if #parts == 0 then return nil end
	return table.concat(parts, ', ')
end

--- @param row table
--- @return string
local function titleFor(row)
	return cargoUtils.cleanName(row.Name) or row.PageTitle or ''
end

--- One row: a linked title with the location beneath it and the date on the
--- right. The link is the row's only anchor — the stylesheet stretches it over
--- the whole row — so nothing else here may be a link.
---
--- @param row table
--- @param dateText string|nil
--- @param file string|nil  File page name for the thumbnail, if one was found
--- @return mw.html
local function renderRow(row, dateText, file)
	local node = mw.html.create('div'):addClass('home-list__row')

	local thumb = node:tag('div'):addClass('home-list__thumb')
	if file then
		-- link= is empty on purpose. The row already carries one anchor stretched
		-- over the whole of it, so a linked image would be a second link to the
		-- same page — noise for anyone tabbing through or on a screen reader.
		-- alt= is empty for the same reason: the title beside it names the subject.
		thumb:wikitext('[[' .. file .. '|' .. THUMB_WIDTH .. 'px|link=|alt=]]')
	else
		thumb:addClass('home-list__thumb--empty')
	end

	local text = node:tag('div'):addClass('home-list__text')
	text:tag('div')
		:addClass('home-list__title')
		:wikitext('[[' .. row.PageTitle .. '|' .. titleFor(row) .. ']]')

	local subtitle = subtitleFor(row)
	if subtitle then
		text:tag('div'):addClass('home-list__subtitle'):wikitext(subtitle)
	end

	if dateText then
		node:tag('div'):addClass('home-list__meta'):wikitext(dateText)
	end

	return node
end

--- @param props table  title, rows, dateText(row), more, moreLabel, empty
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
			list:node(renderRow(row, props.dateText(row), files[row.PageTitle]))
		end
	end

	return tostring(card)
end

--------------------------------------------------------------------------------
-- Cards
--------------------------------------------------------------------------------

--- Attractions whose Opened date has passed, newest first.
---
--- Day precision only, and capped at two years back so a thin patch in the data
--- surfaces a short card rather than a list of things that opened in 2019.
function p.recently_opened(frame)
	local args = getArgs(frame)

	local rows = gather({
		build = function(tableName)
			return tableName, selectFields(tableName, 'Opened') .. ',Opened__precision=Prec', {
				where = table.concat({
					tableName .. '._pageNamespace = 0',
					tableName .. '.Opened__precision = ' .. PRECISION_DAY,
					tableName .. '.Opened <= CURDATE()',
					tableName .. '.Opened >= DATE_SUB(CURDATE(), INTERVAL 2 YEAR)',
				}, ' AND '),
				groupBy = tableName .. '._pageID',
				orderBy = tableName .. '.Opened DESC',
				limit = FETCH_PER_TABLE,
			}
		end,
	})

	return renderCard({
		title = args.title or 'Recently opened',
		rows = rows,
		more = args.more,
		moreLabel = args.morelabel,
		empty = 'No recent openings recorded.',
		dateText = function(row)
			return cargoUtils.format_date(row.SortDate, row.Prec)
		end,
	})
end

--- Attractions with a future Opening date, soonest first.
---
--- Unlike the other two cards this one keeps every precision, because almost
--- nothing here has a firm date: of the ~69 future openings on the wiki, 2 name
--- a day and 3 a month. Ranking by precision within a date puts the firm ones
--- first, and format_date renders each at the precision it actually has, so a
--- year-only entry reads "2027" rather than claiming 1 January.
function p.opening_soon(frame)
	local args = getArgs(frame)

	local rows = gather({
		ascending = true,
		build = function(tableName)
			return tableName, selectFields(tableName, 'Opening') .. ',Opening__precision=Prec', {
				where = table.concat({
					tableName .. '._pageNamespace = 0',
					tableName .. '.Opening >= CURDATE()',
				}, ' AND '),
				groupBy = tableName .. '._pageID',
				orderBy = tableName .. '.Opening ASC, ' .. tableName .. '.Opening__precision ASC',
				limit = FETCH_PER_TABLE,
			}
		end,
	})

	return renderCard({
		title = args.title or 'Opening soon',
		rows = rows,
		more = args.more,
		moreLabel = args.morelabel,
		empty = 'No announced openings.',
		dateText = function(row)
			return cargoUtils.format_date(row.SortDate, row.Prec)
		end,
	})
end

--- The newest attraction articles, by page creation date.
---
--- _pageData carries the creation timestamp; the join is on _pageID and is an
--- inner join, so there are no phantom rows to group away — the groupBy is kept
--- only for consistency with the other two cards.
function p.recently_created(frame)
	local args = getArgs(frame)

	local rows = gather({
		build = function(tableName)
			return tableName .. ',_pageData',
				selectFields(tableName, '_creationDate', '_pageData'),
				{
					join = tableName .. '._pageID = _pageData._pageID',
					where = tableName .. '._pageNamespace = 0',
					groupBy = tableName .. '._pageID',
					orderBy = '_pageData._creationDate DESC',
					limit = FETCH_PER_TABLE,
				}
		end,
	})

	return renderCard({
		title = args.title or 'Recently created',
		rows = rows,
		more = args.more,
		moreLabel = args.morelabel,
		empty = 'No new articles.',
		-- A creation date is a timestamp (precision 0), which format_date has no
		-- rendering for; these are always shown to the day.
		dateText = function(row)
			return cargoUtils.format_date(row.SortDate, PRECISION_DAY)
		end,
	})
end

return p
