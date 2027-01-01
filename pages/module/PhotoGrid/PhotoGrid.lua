--[[
	Module:PhotoGrid

	A grid of photo-led cards, each linking to a page. Parks on a country page,
	products on a manufacturer page.

	Not Module:Card, which is a different job: that one is a bordered container
	with a header row and an optional footer, for a block of prose or a
	collapsible body. This is a fixed-size tile whose subject is a photograph.

	The photo box is rendered even when there is no image. An aligned grid with
	some blanks reads better than cards of two different heights, and
	t-photo-placeholder is the primitive that holds the space.

	The layout is the product grid's, which was tuned on the manufacturer pages:
	inline cards with percentage widths, so the grid flows around a floated
	infobox a line at a time (a CSS grid container would sit beside it as one
	narrow box, all the way down), and a body with a reserved height, so every
	card in a grid is the same height whatever it holds.

	Nothing may add a line to one card and not its neighbours. That is why a
	status sits in the photo's corner rather than in the body: a retired card
	grows no taller than a current one.

	Usage:
		local grid = PhotoGrid.new()
		grid:add{ page = 'Europa-Park', title = 'Europa-Park',
				  image = 'Europa Park 2008 entrance.jpg',
				  lead = '46', meta = '15 roller coasters' }
		return grid:render( frame )
]]

require('strict')

local checkType = require('libraryUtil').checkType

local PhotoGrid = {}
PhotoGrid.__index = PhotoGrid

--- Width requested of the thumbnailer.
local THUMB_WIDTH = '400px'

--- @param opts table|nil  `{ class = '...' }` adds a modifier to the grid, for
---		   a surface that needs to change the column width.
--- @return table grid
function PhotoGrid.new(opts)
	checkType('Module:PhotoGrid.new', 1, opts, 'table', true)
	opts = opts or {}
	return setmetatable({ cards = {}, class = opts.class }, PhotoGrid)
end

--- @param card table
---		   page	   string	the page to link to (required)
---		   title   string	link text; defaults to `page`
---		   image   string	file name, with or without File:; omit for the placeholder
---		   lead	   string	a large figure above the meta line
---		   meta	   string	one line of detail beneath the title
---		   status  string	a short status word, in the photo's corner
---		   foot	   string	a last line of wikitext, e.g. a link to more
---		   muted   boolean	dims the photo; reinforcement for `status`, never alone
function PhotoGrid:add(card)
	checkType('Module:PhotoGrid.add', 1, card, 'table')
	checkType('Module:PhotoGrid.add', 1, card.page, 'string')
	table.insert(self.cards, card)
	return self
end

--- @return number	how many cards have been added.
function PhotoGrid:count()
	return #self.cards
end

local function photoBox(card)
	local box = mw.html.create('div'):addClass('cp-pgrid__photo')

	local file = card.image and card.image:gsub('^[Ff]ile:', '') or nil
	if file == nil or file == '' then
		box:addClass('cp-pgrid__photo--empty t-photo-placeholder')
	else
		-- alt is empty on purpose: the title beneath is the accessible name,
		-- and a screen reader repeating it as alt text is noise.
		box:wikitext('[[File:' .. file .. '|' .. THUMB_WIDTH
			.. '|alt=|link=' .. card.page .. ']]')
	end
	-- After the image, so it paints over it: both are positioned, and neither
	-- takes a z-index. Neutral, not a t-status hue: an outline over a
	-- photograph cannot be read, and the word carries the state.
	if card.status ~= nil and card.status ~= '' then
		box:tag('span'):addClass('cp-pgrid__status')
			:wikitext(mw.language.getContentLanguage():ucfirst(tostring(card.status)))
	end
	return box
end

--- @param frame table	needed only to pull the stylesheet in.
--- @return string	'' when nothing was added, so a caller can test the result
---			rather than counting first.
function PhotoGrid:render(frame)
	if #self.cards == 0 then return '' end

	local grid = mw.html.create('div'):addClass('cp-pgrid')
	if self.class then grid:addClass(self.class) end

	for _, card in ipairs(self.cards) do
		local root = grid:tag('div'):addClass('cp-pgrid__card')
		if card.muted then root:addClass('cp-pgrid__card--muted') end

		root:node(photoBox(card))

		local body = root:tag('div'):addClass('cp-pgrid__body')
		body:tag('div'):addClass('cp-pgrid__title')
			:wikitext('[[' .. card.page .. '|' .. (card.title or card.page) .. ']]')

		if card.lead ~= nil and card.lead ~= '' then
			body:tag('div'):addClass('cp-pgrid__lead'):wikitext(card.lead)
		end
		if card.meta ~= nil and card.meta ~= '' then
			body:tag('div'):addClass('cp-pgrid__meta'):wikitext(card.meta)
		end
		if card.foot ~= nil and card.foot ~= '' then
			body:tag('div'):addClass('cp-pgrid__foot'):wikitext(card.foot)
		end
	end

	local styles = ''
	if frame then
		styles = frame:extensionTag{ name = 'templatestyles',
			args = { src = 'Module:PhotoGrid/styles.css' } }
	end
	return styles .. tostring(grid)
end

return PhotoGrid
