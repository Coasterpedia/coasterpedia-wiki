require("strict");
local cargo = mw.ext.cargo

local p = {}

-- The tables the featured card draws from, and how Module:LeadImage should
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

	-- Module:LeadImage: an Image= that is a file and not a logo, else the same
	-- lead photo the article's own infobox promotes, so the main page and the
	-- article agree. A candidate with neither is simply passed over.
	local lookups = {}
	for _, row in ipairs(candidates) do
		table.insert(lookups, { page = row.PageTitle, image = row.Image, kind = choice.kind })
	end
	local files = require('Module:LeadImage').forRows(lookups)

	local featured, file
	for _, row in ipairs(candidates) do
		if row.PageTitle and files[row.PageTitle] then
			featured, file = row, files[row.PageTitle]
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
	     	-- alt= carries the accessible name for the link wrapping the image;
	     	-- without it the card is an unlabelled link to the attraction.
	     	:wikitext('[[' .. file .. '|frameless|500px|alt=' .. featured.Name ..
	     		'|link=' .. featured.PageTitle .. ']]')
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
