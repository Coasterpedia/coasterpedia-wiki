local cargo = mw.ext.cargo

local p = {}

--------------------------------------------------------------------------------
-- Dates
--------------------------------------------------------------------------------

function p.format_date(datevalue, precision)
	local lang = mw.language.getContentLanguage()
	if (precision == '1') then
		return lang:formatDate('j F Y', datevalue)
	elseif (precision == '2') then
		return lang:formatDate('F Y', datevalue)
	elseif (precision == '3') then
		return lang:formatDate('Y', datevalue)
	end
end

--------------------------------------------------------------------------------
-- Wikilink parsing
--------------------------------------------------------------------------------

local function parseWikilink(text)
	if text == nil or text == '' then return nil, nil end
	local target, display = text:match('^%[%[([^|%]]+)|(.-)%]%]$')
	if target then return target, display end
	target = text:match('^%[%[([^%]]+)%]%]$')
	if target then return target, nil end
	return nil, nil
end
p._parseWikilink = parseWikilink

local function countLinks(text)
	local count = 0
	for _ in text:gmatch('%[%[.-%]%]') do
		count = count + 1
	end
	return count
end

local function soleLinkInner(text)
	if countLinks(text) ~= 1 then return nil end
	return text:match('%[%[(.-)%]%]')
end

function p.stripLink(text)
	if text == nil then return nil end
	local target, display = parseWikilink(text)
	if display then return display end
	if target then return target end
	if countLinks(text) == 1 then
		return (text:gsub('%[%[(.-)%]%]', function(inner)
			local innerTarget, innerDisplay = inner:match('^([^|]+)|(.-)$')
			if innerDisplay then return innerDisplay end
			return inner
		end))
	end
	return text
end

--- Clean a raw Cargo string value for *display* (not link resolution): strip
--- wikilinks to their text, remove bold/italic markup and stray strip-markers,
--- trim, and return nil for an empty result. Distinct from stripLink (which
--- resolves a single wikilink to its target): this neutralises the wikitext
--- markup — e.g. a Name stored as ''unknown'' or [[X|Y]] — that would otherwise
--- be re-parsed (italics, links) when a consumer emits it inside module output.
--- Lifted from Module:AttractionBrowser's stripLinks so behaviour is identical.
--- Does not map 'unknown' to a placeholder — that stays a consumer choice.
function p.cleanName(text)
	if text == nil or text == '' then return nil end
	text = text:gsub('%[%[.-%|(.-)%]%]', '%1')
	text = text:gsub('%[%[(.-)%]%]', '%1')
	text = text:gsub("'''", ''):gsub("''", '')
	text = text:gsub("[\"'`]*%s*UNIQ%-%-%a+%-%x+%-QINU%s*[\"'`]*", '')
	text = text:match('^%s*(.-)%s*$')
	return text ~= '' and text or nil
end

function p.extractLinkTarget(text)
	if text == nil or text == '' then return nil end
	local target = parseWikilink(text)
	if target then return target end
	local inner = soleLinkInner(text)
	if inner then
		return inner:match('^([^|]+)') or inner
	end
	return nil
end

function p.extractLinkTargets(text)
	if text == nil or text == '' then return {} end
	local trimmed = text:match('^%s*(.-)%s*$')
	if trimmed == '' then return {} end
	if not trimmed:find('%[%[') then
		return { trimmed }
	end
	local targets = {}
	for link in trimmed:gmatch('%[%[(.-)%]%]') do
		local target = link:match('^([^|]+)') or link
		target = target:match('^%s*(.-)%s*$')
		if target ~= '' then table.insert(targets, target) end
	end
	if #targets == 0 then return { trimmed } end
	return targets
end

--- Split a Cargo list-field value into its members. Cargo returns a
--- `List (delimiter) of ...` field as its members joined by the field's
--- declared delimiter, so any read of one must split before the individual
--- members can be counted, matched or displayed. Members are trimmed; empty
--- members are dropped.
---
--- @param value string|nil
--- @param delimiter string|nil  The list's declared delimiter. Defaults to
---        Cargo's own default of ','.
--- @return string[]
function p.splitList(value, delimiter)
	local result = {}
	if value == nil or value == '' then return result end
	delimiter = delimiter or ','
	local pattern = '[^' .. delimiter:gsub('(%W)', '%%%1') .. ']+'
	for part in value:gmatch(pattern) do
		local trimmed = part:match('^%s*(.-)%s*$')
		if trimmed ~= '' then
			table.insert(result, trimmed)
		end
	end
	return result
end

--------------------------------------------------------------------------------
-- Search folding
--------------------------------------------------------------------------------

--- One UTF-8 character. Byte-level, so it works without mw.ustring — a lead byte
--- (ASCII, or 0xC2–0xF4) followed by its continuation bytes.
local UTF8_CHAR = '[\1-\127\194-\244][\128-\191]*'

-- Accented letter -> its base, keyed by the precomposed character in BOTH cases
-- (a byte-wise :lower() cannot touch a multibyte 'Ö', so the uppercase forms are
-- listed rather than lowercased first).
--
-- This lives here because the DATABASE folds and Lua does not. The wiki's
-- collation is accent-insensitive — `Name LIKE "%muhle%"` returns Rattenmühle —
-- so any Lua re-test of a match using a raw substring comparison is STRICTER
-- than the SQL that produced the row, and silently disagrees with it. Every
-- caller that re-checks in Lua what Cargo matched in SQL must put both sides
-- through here.
--
-- The range is Latin-1 Supplement + Latin Extended-A, which covers the European
-- ride and park names actually reachable on this wiki.
local ACCENT_BASE = {
	a = 'àáâãäåāăą' .. 'ÀÁÂÃÄÅĀĂĄ',
	c = 'çćĉċč'     .. 'ÇĆĈĊČ',
	d = 'ďđ'        .. 'ĎĐ',
	e = 'èéêëēĕėęě' .. 'ÈÉÊËĒĔĖĘĚ',
	g = 'ĝğġģ'      .. 'ĜĞĠĢ',
	h = 'ĥħ'        .. 'ĤĦ',
	i = 'ìíîïĩīĭįı' .. 'ÌÍÎÏĨĪĬĮİ',
	j = 'ĵ'         .. 'Ĵ',
	k = 'ķ'         .. 'Ķ',
	l = 'ĺļľŀł'     .. 'ĹĻĽĿŁ',
	n = 'ñńņňŉ'     .. 'ÑŃŅŇ',
	o = 'òóôõöøōŏő' .. 'ÒÓÔÕÖØŌŎŐ',
	r = 'ŕŗř'       .. 'ŔŖŘ',
	s = 'śŝşš'      .. 'ŚŜŞŠ',
	t = 'ţťŧ'       .. 'ŢŤŦ',
	u = 'ùúûüũūŭůűų' .. 'ÙÚÛÜŨŪŬŮŰŲ',
	w = 'ŵ'         .. 'Ŵ',
	y = 'ýÿŷ'       .. 'ÝŸŶ',
	z = 'źżž'       .. 'ŹŻŽ',
}
-- Letters that expand to two, rather than reducing to one base. Safe because the
-- fold is only ever used for matching, never for display or as a key.
local ACCENT_EXPAND = {
	['æ'] = 'ae', ['Æ'] = 'ae', ['œ'] = 'oe', ['Œ'] = 'oe',
	['ß'] = 'ss', ['ð'] = 'd',  ['Ð'] = 'd',  ['þ'] = 'th', ['Þ'] = 'th',
}
local FOLD_MAP = {}
for base, accents in pairs(ACCENT_BASE) do
	for ch in accents:gmatch(UTF8_CHAR) do FOLD_MAP[ch] = base end
end
for ch, expansion in pairs(ACCENT_EXPAND) do FOLD_MAP[ch] = expansion end

--- Lower-case and strip accents, so someone who cannot type a ride's diacritics
--- still reaches it ("muhle" finds "Mühle") and someone who can still does —
--- both sides of every comparison go through here.
function p.fold(s)
	local out = {}
	for ch in tostring(s or ''):gmatch(UTF8_CHAR) do
		out[#out + 1] = FOLD_MAP[ch] or ch:lower()
	end
	return table.concat(out)
end

--------------------------------------------------------------------------------
-- Query building
--------------------------------------------------------------------------------

-- Every field on the wiki DECLARED as a Cargo list. Cargo scans the raw WHERE
-- string for the bare name of each list field belonging to a queried table, and
-- that scan does not skip string literals: a value holding one of these as a
-- standalone word -- "Carousel (Needles Landmark Attraction)" -- reads as a
-- field reference whose operator is ')', and since only the HOLDS family is
-- legal on a list field, Cargo kills the whole query rather than that clause.
--
-- Schema knowledge, kept here rather than with the schema because escapeSql is
-- the one place every literal passes through, and a literal built for one table
-- collides with any other table's list fields just as readily. Add a name when a
-- field is declared as a list; a name that is never a whole word in a title
-- costs nothing to carry. See Module:ProductSchema for the attraction tables.
local LIST_FIELD_NAMES = {
	'Attraction', 'Type',                                -- Images
	'Product', 'Product_Variant',                        -- all three attraction tables
	'Class',                                             -- Water_Slides
	'Track_Material', 'Support_Material', 'Lift_Launch', -- Roller_Coaster_Products
	'Restraints',                                        -- ...Ride_Products, Roller_Coasters, Rides
	'Containment', 'Slide_Material', 'Riders_Tube',      -- Water_Slide_Products
	'Element',                                           -- Coaster_Elements
}

-- The characters MySQL reads as an escape sequence. A backslash before any
-- other character is dropped, which is what makes the defusal invisible: the
-- server compares against the original word either way.
local MYSQL_ESCAPES = '0\'"bnrtZN\\%_'

--- Break `word` with a backslash so Cargo's scan no longer sees the field name,
--- at the earliest interior position MySQL will read as a plain character.
local function defused(word)
	for i = 2, #word do
		if not MYSQL_ESCAPES:find(word:sub(i, i), 1, true) then
			return word:sub(1, i - 1) .. '\\' .. word:sub(i)
		end
	end
	return word
end

local DEFUSED_FIELD_NAME = {}
for _, name in ipairs(LIST_FIELD_NAMES) do
	DEFUSED_FIELD_NAME[name] = defused(name)
end

--- Defuse any list field name the value spells out. One pass over the whole
--- words in the value, so a name that is only PART of a longer word is left
--- alone -- Cargo's scan wants a non-word character on both sides, so
--- "Attractions" and "Product_Variant" are two different questions, and the
--- second needs its own entry above.
local function defuseListFieldNames(str)
	return (str:gsub('%a[%a_]*', DEFUSED_FIELD_NAME))
end

function p.escapeSql(str, quoteChar)
	quoteChar = quoteChar or '"'
	str = str:gsub('\\', '\\\\')
	str = str:gsub(quoteChar, '\\' .. quoteChar)
	return defuseListFieldNames(str)
end

--- A value to match literally inside a Lua pattern: `-`, `(`, `.` and the rest
--- are magic, so ", Nordrhein-Westfalen" as a raw pattern never matches itself.
function p.escapePattern(str)
	return (tostring(str):gsub('%p', '%%%0'))
end

function p.escapeLikePattern(str, quoteChar)
	str = p.escapeSql(str, quoteChar)
	str = str:gsub('%%', '\\%%')
	str = str:gsub('_', '\\_')
	return str
end

--- Escape and single-quote each value for an `IN (...)` list, returning the
--- comma-joined literals *without* the surrounding parentheses (so callers wrap
--- it as `IN (' .. quoteList(x) .. ')'`).
---
--- The values must already be safe to interpolate: page titles or other values
--- read back from a Cargo query, or filter input the caller has already run
--- through its own sanitiser. This only *escapes* (quote / backslash) -- it does
--- not sanitise. Escaping alone is what prevents a value from breaking out of
--- the literal; sanitisation is an input-boundary concern, and doing it here
--- would silently corrupt legitimate page titles that contain characters like
--- ';' (e.g. "Wild Kitty (Frontier City; opened 2013)"), dropping those pages
--- from the results a bare-title IN-list is meant to gather.
---
--- @param values string[]
--- @return string  e.g. `'a','b','c'`; empty string for an empty list.
function p.quoteList(values)
	local parts = {}
	for _, v in ipairs(values) do
		table.insert(parts, "'" .. p.escapeSql(v, "'") .. "'")
	end
	return table.concat(parts, ',')
end

--- A WHERE clause matching `column` against a whole wikilink target -- `[[X]]`
--- or `[[X|display]]` -- for any of `titles`. Whole target, not a prefix: a
--- match on "Volare" must not collect the rows citing "Volare II".
---
--- @param column string
--- @param titles string[]
--- @param opts table|nil  `{ list = true }` when `column` is a Cargo list
---        field. Such a field is virtual: HOLDS LIKE is the only spelling of
---        this question it accepts, and LIKE against one kills the whole query
---        rather than returning nothing. COALESCE is dropped with it -- a
---        function cannot wrap a virtual field, and a row with no members has
---        no child row to match, so there is no NULL to fold away. Which
---        columns are lists is schema knowledge and lives with the schema:
---        see Module:ProductSchema for the attraction tables.
--- @return string|nil  nil for an empty title list, so callers can skip the query.
function p.buildWikilinkMatchClause(column, titles, opts)
	if not titles or #titles == 0 then return nil end
	local op = (opts and opts.list) and 'HOLDS LIKE' or 'LIKE'
	local lhs = (opts and opts.list) and column or ('COALESCE(' .. column .. ',"")')
	local parts = {}
	for _, title in ipairs(titles) do
		local safe = p.escapeLikePattern(title)
		table.insert(parts, string.format(
			'%s %s "%%[[%s]]%%" OR %s %s "%%[[%s|%%"',
			lhs, op, safe, lhs, op, safe
		))
	end
	return '(' .. table.concat(parts, ' OR ') .. ')'
end

function p.buildValueMatchClause(column, value)
	local exact = p.escapeSql(value)
	local liked = p.escapeLikePattern(value)
	return string.format(
		'(%s = "%s" OR %s LIKE "[[%s]]" OR %s LIKE "[[%s|%%")',
		column, exact, column, liked, column, liked
	)
end

--------------------------------------------------------------------------------
-- Redirect resolution
--------------------------------------------------------------------------------

function p.resolvePageTitle(pageTitle)
	local redirectQuery = cargo.query('_pageData', '_pageNameOrRedirect=PageName', {
		where = '_pageTitle = "' .. p.escapeSql(pageTitle) .. '" AND _pageNamespace = 0',
		groupBy = '_pageName'
	})
	if #redirectQuery > 0 then
		return redirectQuery[1].PageName
	end
	return pageTitle
end

--- Every title that reaches this page: its own, plus every redirect to it.
---
--- The page's own title is added here rather than trusted to the query. GROUP BY
--- runs under Cargo's case- and accent-insensitive collation, so a redirect that
--- differs from the article only by an accent ("Six Flags México" → "Six Flags
--- Mexico") shares its group, and the row that comes back may be the redirect's
--- spelling. A caller comparing titles in Lua would then never match the page
--- itself.
function p.findAllTitlesForPage(pageName)
	local rows = cargo.query('_pageData', '_pageTitle=PageTitle', {
		where = '_pageNameOrRedirect = "' .. p.escapeSql(pageName) .. '" AND _pageNamespace = 0',
		groupBy = 'PageTitle'
	})
	local titles, seen = { pageName }, { [pageName] = true }
	for _, row in ipairs(rows) do
		if row.PageTitle and row.PageTitle ~= '' and not seen[row.PageTitle] then
			seen[row.PageTitle] = true
			table.insert(titles, row.PageTitle)
		end
	end
	return titles
end

--- findAllTitlesForPage for many pages in one query.
--- @param pageNames string[]
--- @return table<string, string[]>  page -> every title reaching it, the page
---         itself always included, so a page with no _pageData row still matches.
function p.findAllTitlesForPages(pageNames)
	local out = {}
	for _, page in ipairs(pageNames) do out[page] = { page } end
	if #pageNames == 0 then return out end

	local rows = cargo.query('_pageData', '_pageTitle=PageTitle,_pageNameOrRedirect=Target', {
		where = '_pageNameOrRedirect IN (' .. p.quoteList(pageNames) .. ') AND _pageNamespace = 0',
		groupBy = '_pageTitle',
		limit = 5000,
	})
	for _, row in ipairs(rows) do
		-- The IN is collation-blind; only an exact target is an answer.
		local titles = out[row.Target]
		if titles and row.PageTitle and row.PageTitle ~= row.Target then
			table.insert(titles, row.PageTitle)
		end
	end
	return out
end

--- resolvePageTitle for many titles in one query.
--- @param titles string[]
--- @return table<string, string>  title -> the page it resolves to. A title with
---         no _pageData row maps to itself, as resolvePageTitle returns its input.
function p.resolvePageTitles(titles)
	local out, wanted = {}, {}
	for _, title in ipairs(titles) do
		if title and title ~= '' and out[title] == nil then
			out[title] = title
			table.insert(wanted, title)
		end
	end
	if #wanted == 0 then return out end

	local rows = cargo.query('_pageData', '_pageTitle=Title,_pageNameOrRedirect=PageName', {
		where = '_pageTitle IN (' .. p.quoteList(wanted) .. ') AND _pageNamespace = 0',
		groupBy = '_pageTitle',
		limit = 5000,
	})
	for _, row in ipairs(rows or {}) do
		-- The IN is collation-blind; only an exact title is an answer.
		if row.Title and out[row.Title] and row.PageName and row.PageName ~= '' then
			out[row.Title] = row.PageName
		end
	end
	return out
end

--- Wrap a value in a wikilink, unless the editor already linked it.
---
--- An unguarded `'[[' .. v .. ']]'` on a value like `Funhouse / [[Mirror Maze]]`
--- nests one link inside another, which MediaWiki renders as literal brackets.
--- The type and category params invite a link -- they display as one -- without
--- any template documentation saying so, so both forms turn up in the wild.
---
--- @param value string|nil
--- @return string|nil
function p.linkValue(value)
	if value == nil then return nil end
	if value:find('[[', 1, true) then return value end
	return '[[' .. value .. ']]'
end

--- The plain text of an editor-supplied value, for building a category name.
---
--- A category title cannot contain a wikilink: `[[Category:[[Bowl]] slides]]`
--- is not a category at all, it is literal text dumped into the article. Any
--- param interpolated into a category name goes through here first. Unlike
--- cleanParameter this keeps the whole string -- "Funhouse / [[Mirror Maze]]"
--- is one category, not two -- and resolves no titles.
---
--- @param value string|nil
--- @return string|nil  nil when the value is absent or empty after unlinking
function p.categoryText(value)
	if value == nil then return nil end
	local text = value:gsub('%[%[([^|%]]*)|([^%]]*)%]%]', '%2')
	                  :gsub('%[%[([^%]]*)%]%]', '%1')
	text = text:match('^%s*(.-)%s*$')
	if text == '' then return nil end
	return text
end

function p.cleanParameter(parameter)
	local target = p.extractLinkTarget(parameter)
	if target == nil then return nil end
	return p.resolvePageTitle(target)
end

return p
