require("strict");
local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')

local p = {}

-- The tables the featured card draws from, and how Module:ImageGallery should
-- look for a photo of one of their pages: a park wants photos OF the park, not
-- the thousands of ride photos taken at it.
local FEATURED_TABLES = {
	{ name = 'Rides' },
	{ name = 'Roller_Coasters' },
	{ name = 'Water_Slides' },
	{ name = 'Amusement_Parks', kind = 'park' },
}

-- How many random candidates the card considers before giving up. The pool
-- exists because eligibility is no longer something SQL can express on its own:
-- an article qualifies if it has an Image= OR a photo documented in the Images
-- table, and the second half of that is a join too many to fold into the random
-- pick. Twenty is far more than enough — most articles now clear one bar or the
-- other — while costing one bounded query.
local CANDIDATE_POOL = 20

--- Map each candidate's Image= to its File page, dropping the ones that don't
--- resolve to a file or that look like a logo (a logo makes a poor 500px
--- background). One query for the whole pool.
---
--- The logo test is carried over verbatim from the join this replaced, OR and
--- all — it is deliberately not tightened here, since which files count as logos
--- is a separate question from where the featured photo comes from.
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
			limit   = CANDIDATE_POOL,
		}
	) or {}

	for _, row in ipairs(rows) do
		if row.PageTitle and row.PageTitle ~= '' and row.PageName and row.PageName ~= '' then
			resolved[row.PageTitle] = row.PageName
		end
	end
	return resolved
end

-- Generates a random article each day, for use in the featured box
function p.random_article(args)
	math.randomseed(os.date("%Y%m%d"))
	local choice = FEATURED_TABLES[math.random(1, #FEATURED_TABLES)]

	-- Candidates in a stable daily order. Unlike the query this replaced, it does
	-- not demand an Image= up front: an article with no image of its own but
	-- photos filed against it in the Images table is now just as eligible, which
	-- is the whole point — that is over half of the wiki's rides and better than
	-- a third of its coasters and parks.
	local candidates = cargo.query(
		choice.name,
		'_pageTitle=PageTitle,Name=Name,Image=Image',
		{
			where   = '_pageNamespace = 0',
			groupBy = '_pageID',
			orderBy = 'RAND(CURDATE())',
			limit   = CANDIDATE_POOL,
		}
	) or {}

	local manualImages, photoless = {}, {}
	for _, row in ipairs(candidates) do
		if row.Image and row.Image ~= '' then
			table.insert(manualImages, row.Image)
		elseif row.PageTitle and row.PageTitle ~= '' then
			table.insert(photoless, row.PageTitle)
		end
	end

	local resolved = resolveManualImages(manualImages)
	-- The same lead photo the article's own infobox promotes, so the main page
	-- and the article agree: newest shot at the current park, falling back
	-- through the subject's past locations. pcalled because the main page must
	-- not go down over a decoration — without a photo a candidate is simply
	-- passed over, exactly as it was before it had this second chance.
	local leads = {}
	local ok, found = pcall(function()
		return require('Module:ImageGallery').leadFilesFor(photoless, { kind = choice.kind })
	end)
	if ok and type(found) == 'table' then leads = found end

	local featured, file
	for _, row in ipairs(candidates) do
		local candidateFile
		if row.Image and row.Image ~= '' then
			candidateFile = resolved[row.Image]
		else
			candidateFile = leads[row.PageTitle]
		end
		if candidateFile then
			featured, file = row, candidateFile
			break
		end
	end

	-- Nothing usable in the pool: emit nothing rather than a card with a hole in
	-- it. The old code indexed the query result unguarded and fataled the whole
	-- main page whenever it came back empty.
	if not featured then return '' end

	return mw.html.create('div')
	    :attr('id', 'home-featured')
	    :addClass('home-card home-card--button home-card--col2 home-card--row3')
	    :tag('div')
	     	:addClass('home-card__background')
	     	:wikitext('[[' .. file .. '|frameless|500px|link=' .. featured.PageTitle .. ']]')
	     	:done()
     	:tag('div')
     		:addClass('home-card__foreground')
     		:tag('div')
     			:addClass('home-card__label')
     			:wikitext('Featured')
     			:done()
 			:tag('div')
 				:addClass('home-card__header')
 				:wikitext(featured.Name)
 				:done()
			:done()
		:done()
end

return p
