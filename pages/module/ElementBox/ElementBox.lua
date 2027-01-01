require('strict')

--- @module ElementBox
--- Renders the "Elements" box on roller coaster articles: the in-order list of
--- track elements a train passes through, which may legitimately repeat (a
--- coaster with three airtime hills lists three airtime hills). Composes
--- Module:CollapsibleCard for the shell; the list itself stays plain wikitext
--- bullets so editors keep writing them exactly as before.
---
--- It also stores to the Coaster_Elements Cargo table: the *distinct* set of
--- elements, which is what Module:AttractionBrowser's element filter reads, and
--- every bullet in order (Element_Rows), which is what the public API publishes.
---
--- Why its own table rather than a column attached to Roller_Coasters: Cargo
--- creates one row per #cargo_store call and #cargo_attach does not merge into
--- the declaring template's row. Attaching would therefore put a second,
--- near-empty row on every coaster page, and no single row could satisfy an
--- element predicate and an infobox predicate at the same time -- so
--- "elements: vertical loop" + "status: operating" would return nothing. A
--- separate table joined back by page title is the shape the browser already
--- uses for Roller_Coaster_Past_Locations and History.

local cargo           = mw.ext.cargo
local collapsibleCard = require('Module:CollapsibleCard')
local getArgs         = require('Module:Arguments').getArgs

local p = {}

local config = {
	cargoTable = 'Coaster_Elements',
	cargoField = 'Element',
	rowsField  = 'Element_Rows',
	-- '#' is illegal in a MediaWiki page title, so it can never appear inside a
	-- stored value and is safe as the list delimiter. A comma is not: article
	-- titles do contain commas.
	delimiter  = '#',
	title      = 'Elements',
}

--- Link namespaces that are never a coaster element, so a stray image or
--- category link inside a bullet doesn't become a filter option.
local IGNORED_PREFIXES = {
	file     = true,
	image    = true,
	category = true,
	media    = true,
}

--- The element a wikilink's inside ("Corkscrew (element)|Corkscrew") names,
--- or nil for a file, category or media link.
---
--- @param link string
--- @return string|nil
local function linkTarget(link)
	local target = link:match('^([^|]+)') or link
	target = target:gsub('#.*$', '')       -- drop section fragments
	target = target:gsub('^%s*:%s*', '')   -- drop the leading-colon link form
	target = target:match('^%s*(.-)%s*$')
	local prefix = target:match('^([^:]+):')
	if target == '' or (prefix and IGNORED_PREFIXES[prefix:lower()]) then return nil end
	return target:sub(1, 1):upper() .. target:sub(2)
end

--- Collect the wikilink targets in `text` into `out`, skipping ones already in
--- `seen`. Bullets carry qualifiers around the link ("31.8 foot tall
--- [[Vertical loop]]", "[[Chain lift]] hill"), so the link target -- not the
--- bullet text -- is the canonical element name. Bullets with no link
--- contribute nothing rather than storing free prose as an element.
---
--- @param text string|nil
--- @param seen table<string, boolean>
--- @param out string[]
local function collectElements(text, seen, out)
	if text == nil or text == '' then return end
	for link in text:gmatch('%[%[(.-)%]%]') do
		local target = linkTarget(link)
		if target and not seen[target] then
			seen[target] = true
			out[#out + 1] = target
		end
	end
end

--- A bullet's words as the reader sees them: links become their label, and
--- references, tags and bold/italic quotes go. Unit templates arrive already
--- expanded ("{{foot|88}}" is "88 foot" plus a span).
---
--- @param bullet string
--- @return string
local function bulletText(bullet)
	local text = mw.text.killMarkers(bullet)
	text = text:gsub('%[%[(.-)%]%]', function(link)
		if not linkTarget(link) then return '' end
		local label = link:match('|(.*)$')
		return (label and label ~= '') and label or (link:gsub('^%s*:', ''))
	end)
	text = text:gsub('<%s*[Bb][Rr][^>]*>', ' '):gsub('<[^>]*>', ''):gsub("''+", '')
	text = mw.text.decode(text)
	return mw.text.trim((text:gsub('%s+', ' ')))
end

--- Append one row per bullet in `text` to `out`, as "track<TAB>element<TAB>text".
--- Track is 0 outside a twin-track box, so the stored value never starts with a
--- tab for Cargo to trim. Element is the bullet's first link, or empty when it
--- has none; a bullet whose words strip to nothing is left out.
---
--- @param text string|nil
--- @param track integer
--- @param out string[]
local function collectRows(text, track, out)
	for line in (text or ''):gmatch('[^\n]+') do
		local bullet = line:match('^%s*%*+(.*)$')
		if bullet then
			local words = bulletText(bullet)
			if words ~= '' then
				local element
				for link in bullet:gmatch('%[%[(.-)%]%]') do
					element = linkTarget(link)
					if element then break end
				end
				out[#out + 1] = table.concat({ tostring(track), element or '', words }, '\t')
			end
		end
	end
end

--- Strip indentation from every line. getArgs trims the parameter as a whole,
--- so an indented box keeps its first bullet and turns every later line into a
--- <pre> block.
---
--- @param text string|nil
--- @return string|nil
local function unindent(text)
	if text == nil then return nil end
	return (text:gsub('\n[ \t]+', '\n'))
end

--- Count the top-level bullets in a track's wikitext. Sub-bullets ("**") share
--- their parent's row, and a leading title line ("'''Red''':") is not a row at
--- all, so neither counts.
---
--- @param text string|nil
--- @return integer
local function countRows(text)
	local count = 0
	for line in (text or ''):gmatch('[^\n]+') do
		local stars = line:match('^%s*(%*+)')
		if stars and #stars == 1 then count = count + 1 end
	end
	return count
end

--- Pad a track's wikitext with `count` empty rows so both tracks end level.
--- The two lists are independent <ul>s in adjacent grid columns, so a shorter
--- one would otherwise stop early and leave the column ragged. The filler holds
--- a non-breaking space rather than being truly empty: an empty <li> collapses
--- to its padding and wouldn't match the height of a real row.
---
--- @param text string
--- @param count integer
--- @return string
local function padRows(text, count)
	if count <= 0 then return text end
	return text .. string.rep('\n*&#160;', count)
end

--- Twin-track coasters list each track's elements side by side. Each column's
--- wikitext is newline-delimited so the parser still sees the bullets at the
--- start of a line and builds real lists.
---
--- @param track1 string
--- @param track2 string|nil
--- @return string
local function renderTracks(track1, track2)
	track2 = track2 or ''

	-- Only balance when there are genuinely two tracks; a lone track1 should
	-- render as one column, not one column plus a column of blank rows.
	if track2 ~= '' then
		local rows1, rows2 = countRows(track1), countRows(track2)
		local target = math.max(rows1, rows2)
		track1 = padRows(track1, target - rows1)
		track2 = padRows(track2, target - rows2)
	end

	local root = mw.html.create('div'):addClass('t-elementbox__tracks')
	root:tag('div'):addClass('t-elementbox__track'):wikitext('\n' .. track1 .. '\n')
	if track2 ~= '' then
		root:tag('div'):addClass('t-elementbox__track'):wikitext('\n' .. track2 .. '\n')
	end
	return tostring(root)
end

--- Emit the Cargo table declaration. Called only when the template page itself
--- is parsed, matching Module:Infobox/typed's convention.
function p.declare()
	mw.getCurrentFrame():preprocess(string.format(
		'{{#cargo_declare:_table=%s|%s=List (%s) of Page|%s=Text}}',
		config.cargoTable, config.cargoField, config.delimiter, config.rowsField
	))
end

--- Store the current article's elements twice over. Element is the distinct
--- set: a coaster is not "more corkscrew" for having two of them, and the
--- browser counts distinct pages per element. Element_Rows is every bullet the
--- box shows, in order, repeats kept, one per line.
---
--- @param args table
function p.store(args)
	local seen, elements = {}, {}
	collectElements(args[1],      seen, elements)
	collectElements(args.track1,  seen, elements)
	collectElements(args.track2,  seen, elements)

	-- A twin box shows only its tracks, so a first parameter beside them is not a row.
	local rows = {}
	if args.track1 ~= nil and args.track1 ~= '' then
		collectRows(args.track1, 1, rows)
		collectRows(args.track2, 2, rows)
	else
		collectRows(args[1], 0, rows)
	end

	if #elements == 0 and #rows == 0 then return end
	cargo.store(config.cargoTable, {
		[config.cargoField] = table.concat(elements, config.delimiter),
		[config.rowsField]  = table.concat(rows, '\n'),
	})
end

--- @param frame mw.frame
--- @return string
function p.main(frame)
	local args   = getArgs(frame)
	local track1 = unindent(args.track1)
	local isTwin = track1 ~= nil and track1 ~= ''

	local content
	if isTwin then
		content = renderTracks(track1, unindent(args.track2))
	else
		-- The leading newline matters: the content is spliced into a <div>, and
		-- without it the first "*" isn't at the start of a line and no list forms.
		content = '\n' .. (unindent(args[1]) or '') .. '\n'
	end

	local rootClass = 't-elementbox'
	if isTwin or (args.wide ~= nil and args.wide ~= '') then
		rootClass = rootClass .. ' t-elementbox--wide'
	end

	local styles = mw.getCurrentFrame():extensionTag({
		name = 'templatestyles',
		args = { src = 'Module:ElementBox/styles.css' },
	})

	local html = styles .. collapsibleCard.render({
		title   = config.title,
		content = content,
		open    = true,
		class   = rootClass,
	})

	local ns = mw.title.getCurrentTitle().namespace
	if ns == 10 then
		p.declare()
	elseif ns == 0 then
		p.store(args)
	end

	return html
end

-- Exposed for Module:ElementBox/testcases; see the note on
-- Module:AttractionBrowser's p._internal for why.
p._internal = {
	collectElements = collectElements,
	linkTarget      = linkTarget,
	bulletText      = bulletText,
	collectRows     = collectRows,
	unindent        = unindent,
	countRows       = countRows,
	padRows         = padRows,
	renderTracks    = renderTracks,
	config          = config,
}

return p
