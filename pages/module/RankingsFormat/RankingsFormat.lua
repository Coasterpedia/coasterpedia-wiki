--[[
	Module:RankingsFormat

	How a ranking writes a figure: which unit system the page is in, and the
	markup that lets the reader change it anyway.

	SITE POLICY. Imperial on United States pages, metric everywhere else, and
	always convertible either way. This module is where that policy lives, so
	that the portal and the ranking tables cannot drift apart on it.

	A continent is not a country: North America is Canada and Mexico too, so it
	is metric by this rule. That may not be what its largely American audience
	expects, and it is a content decision rather than a technical one -- pass
	`units` explicitly to override it on any page.

	A FIGURE IN A SENTENCE GOES THROUGH A CONVERSION TEMPLATE. Gadget:UnitSelect
	binds to what {{Metres}}, {{Feet}}, {{Km/h}} and {{Mph}} emit, and what they
	emit is not uniform: {{Length}} puts number and unit in one text node,
	{{Mph}} nests the unit in its own span, and {{Feet}} opens its span inside a
	{{formatnum:}} and closes it outside. Expanding the templates inherits the
	quirks and any future fix; imitating them means guessing at a contract that
	is really three contracts.

	{{Feet}}'s {{formatnum:}} never fires, because what reaches it is markup
	rather than a bare number -- which is why the live pages have hand-typed
	commas in some rows and not others. So the number is formatted here, before
	it is handed over, whichever template takes it.

	That is `figure`, and it is for SENTENCES. `measurement` is for anything a
	stylesheet sizes -- a card, a cell, a stat -- and it writes the infobox's
	two spans instead, because a template's single text node cannot be sized in
	two parts and does not survive a unit switch. See `measurement` below.

	CONVERSION IS ALWAYS FROM THE METRIC VALUE, never from the figure the
	article entered. Module:Records returns both; the metric one is the only
	one comparable across rows, and a column that mixes feet and metres cannot
	be read down. Checked against the live pages: 162 m renders 531.5 ft, and
	Kingda Ka's 456 ft round-trips exactly.
]]

require('strict')

local checkType = require('libraryUtil').checkType

local Format = {}

--- Per system, per unit: the conversion template and what to multiply the
--- metric value by before handing it over.
local SYSTEMS = {
	metric = {
		length = { template = 'Metres', factor = 1 },
		speed  = { template = 'Km/h',   factor = 1 },
	},
	imperial = {
		length = { template = 'Feet', factor = 1 / 0.3048 },
		speed  = { template = 'Mph',  factor = 1 / 1.609344 },
	},
}

--- Units that are the same number in both systems, so they carry a suffix
--- rather than a template. An inversion count and a year get neither.
local SUFFIX = { angle = '°', gforce = ' g' }

--- The unit word `measurement` writes, per system. Short, because the infobox
--- is short and because Gadget:UnitSelect's table pairs register with register
--- -- 'm' becomes 'ft' and 'metres' becomes 'feet', so a long word here would
--- switch into a long word beside a number sized for a short one.
---
--- The templates keep the long form, and `figure` keeps the templates: a
--- sentence wants "162 metres" and a card wants "162 m".
local WORDS = {
	metric   = { length = 'm',  speed = 'km/h' },
	imperial = { length = 'ft', speed = 'mph' },
}

--- How a unit that does not convert joins its number. `tight` belongs to the
--- number and stays at its size; `word` is a separate word and recedes. The
--- distinction is Module:Infobox/common.get_scalar's, kept identical here.
local SCALAR = {
	angle  = { tight = '°' },
	gforce = { word = 'g' },
}

--- Country values that mean "this page is about the United States".
--- Roller_Coasters.Country holds 'USA'; the others are what a page author is
--- liable to type.
local US = { USA = true, ['United States'] = true, ['United States of America'] = true, US = true }

--------------------------------------------------------------------------------

--- One decimal place at most, thousands separated.
---
--- 126.49199595226 is a foot measurement that has been through a conversion;
--- printing it whole says "we do not know what we are doing". The separator is
--- safe -- the live pages already mix {{Feet|6,442}} and {{Feet|4817}} in one
--- table, so UnitSelect reads both -- and it is applied here because {{Feet}}'s
--- own {{formatnum:}} never gets a number to work on.
---
--- @param value number
--- @return string
function Format.trim(value)
	checkType('Module:RankingsFormat.trim', 1, value, 'number')
	local rounded = math.floor(value * 10 + 0.5) / 10
	if rounded == math.floor(rounded) then rounded = math.floor(rounded) end
	return mw.language.getContentLanguage():formatNum(rounded)
end

--- Which system a page writes in.
---
--- @param opts table|nil  `units` forces it; `country` is the scope's country,
---		   a string or a list. A list is only American if every member is --
---		   a two-country scope is not a United States page.
--- @return string  'metric' or 'imperial'
function Format.system(opts)
	checkType('Module:RankingsFormat.system', 1, opts, 'table', true)
	opts = opts or {}

	if SYSTEMS[opts.units] then return opts.units end

	local country = opts.country
	if type(country) == 'string' then
		return US[country] and 'imperial' or 'metric'
	end
	if type(country) == 'table' and #country > 0 then
		for _, one in ipairs(country) do
			if not US[one] then return 'metric' end
		end
		return 'imperial'
	end

	return 'metric'
end

--- A figure, ready to place in a cell or a sentence.
---
--- @param frame table   for expandTemplate
--- @param value number|nil  the METRIC value, from Module:Records
--- @param unit string|nil   the measure's unit
--- @param system string|nil 'metric' (default) or 'imperial'
--- @param display string|nil  an uncertain date as written ("1971 or
---		   earlier"), printed in place of the year `value` that ordered it
--- @return string
function Format.figure(frame, value, unit, system, display)
	checkType('Module:RankingsFormat.figure', 1, frame, 'table')
	if display then return display end
	if value == nil then return '—' end

	local spec = SYSTEMS[system or 'metric'][unit]
	if spec then
		return frame:expandTemplate{
			title = spec.template,
			args = { Format.trim(value * spec.factor) },
		}
	end

	-- A year is an integer and must not be thousands separated: 1912, not 1,912.
	if unit == 'year' then return tostring(math.floor(value)) end

	return Format.trim(value) .. (SUFFIX[unit] or '')
end

--- A figure for a surface that sizes it: the number loud, the unit quiet, and
--- the pair still convertible.
---
--- The markup is Module:Infobox/common's, and it is a contract with two
--- consumers at once. A stylesheet sizes .cp-value and .cp-unit separately --
--- that is the whole point, and it is what the infobox has always done. And
--- Gadget:UnitSelect, finding those two spans, rewrites each one in place
--- rather than replacing the wrapper's innerHTML, so both the structure and
--- its styling survive a switch (unitselect.js, "Structured measurement").
---
--- The conversion templates cannot do this. What they emit is one text node,
--- so there is nothing to size down and nothing to preserve: the gadget's
--- string path throws the markup away and writes a flat "531 ft" back. A card
--- styled for a big number and a small unit would lose both on the first
--- switch. `figure` still expands them, because prose wants one text node.
---
--- The separating space lives INSIDE .cp-unit, so hiding a unit hides its
--- space with it and copied text still reads "162 m" rather than "162m".
---
--- @param value number|nil  the METRIC value, from Module:Records
--- @param unit string|nil   the measure's unit
--- @param system string|nil 'metric' (default) or 'imperial'
--- @param display string|nil  an uncertain date as written, as for figure
--- @return string
function Format.measurement(value, unit, system, display)
	if display then return '<span class="cp-value">' .. display .. '</span>' end
	if value == nil then return '—' end
	system = system or 'metric'

	local spec = SYSTEMS[system][unit]
	local scalar = SCALAR[unit]

	local number, word
	if unit == 'year' then
		-- A year is an integer and must not be thousands separated: 1912.
		number = tostring(math.floor(value))
	elseif scalar and scalar.tight then
		-- A degree sign is part of the number, not a word beside it, so it
		-- keeps the number's size rather than receding into .cp-unit.
		number = Format.trim(value) .. scalar.tight
	else
		number = Format.trim(spec and value * spec.factor or value)
		word = spec and WORDS[system][unit] or (scalar and scalar.word)
	end

	local html = '<span class="cp-value">' .. number .. '</span>'
	if word then
		html = html .. '<span class="cp-unit">&nbsp;' .. word .. '</span>'
	end

	-- Only a convertible figure is offered to the gadget, and only it needs a
	-- wrapper. An angle, a g-force and a year read the same in both systems.
	if not spec then return html end
	return string.format('<span class="convertable-length" data-unit="%s">%s</span>',
		system, html)
end

--- The lines at the foot of every ranking page and portal: where to fix a
--- figure, where to argue about a definition, and where to add what is
--- missing altogether -- a thin ranking is as likely to lack a whole coaster
--- as a figure. One wording for both renderers; each wraps it in its own
--- class for spacing.
---
--- The talk link is not checked for existence: a missing talk page is a red
--- link, and DiscussionTools offers "Start a discussion" on it.
--- @param opts table|nil  `noun` ({ one, many }) and `create`, the Article
---		   Creator page for it; "attraction" and the general one otherwise
--- @return string  wikitext, three paragraphs
function Format.feedback(opts)
	opts = opts or {}
	local one = opts.noun and opts.noun.one or 'attraction'
	local article = one:match('^[AEIOUaeiou]') and 'an' or 'a'
	local talk = mw.title.getCurrentTitle().talkPageTitle
	local link = talk and string.format('[[%s|talk page]]', talk.fullText) or 'talk page'
	local create = opts.create and string.format('[[%s|Create its article]]', opts.create)
		or 'Create its article'
	return '<p>Spotted a wrong figure? Correct it on the attraction’s page, and the ranking '
		.. 'will show the new figure.</p>'
		.. '<p>Disagree with how we rank? Leave a message on the '
		.. link .. '.</p>'
		.. string.format('<p>Missing %s %s? %s and it will appear here.</p>', article, one, create)
end

Format.SYSTEMS = SYSTEMS

return Format
