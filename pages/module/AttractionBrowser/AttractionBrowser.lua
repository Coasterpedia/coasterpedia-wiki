require("strict")
local p = {}

local cargo = mw.ext.cargo
local getArgs = require('Module:Arguments').getArgs
local cargoUtils = require('Module:CargoUtils')
local statusModule = require('Module:Status')
local Travelling = require('Module:Travelling')
local productSchema = require('Module:ProductSchema')
local Scope = require('Module:Scope')
local FuzzyDate = require('Module:FuzzyDate')

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

local function wrapJson(data)
	return '<div class="ab-data" style="display:none">' .. mw.text.jsonEncode(data) .. '</div>'
end

-- Cargo silently caps a single query at $wgCargoMaxQueryLimit, so asking for
-- more rows than the cap returns the cap and nothing says so. Every query whose
-- result is one row *per page* -- rather than one row per facet value -- grows
-- with the wiki and will cross that line: Rides is already 13,425 rows, and the
-- coaster category gather is at 3,879 of the 5,000 it used to ask for.
-- A truncated gather reads as a wrong facet count, never as an error, so page
-- instead of guessing a ceiling.
-- What buildWhere produces with nothing selected. Naming it lets a caller ask
-- "is anything actually filtering?" without rebuilding the clause.
local BASE_WHERE = '_pageNamespace = 0'
local PAGE_SIZE = 2500
-- 100,000 rows. A runaway guard for a `where` that somehow matches everything,
-- not a real ceiling -- the largest table on the wiki is an eighth of it.
local MAX_PAGES = 40

--- Run a query in pages, accumulating every row.
---
--- `orderBy` is required and must be a TOTAL order: OFFSET without one lets the
--- database return rows in a different order per page, which duplicates some
--- rows and drops others. Where the natural sort isn't unique, name a tiebreak
--- column after it -- the grouped columns always suffice.
---
--- @param tables string
--- @param fields string
--- @param args table   `where` / `groupBy` / `having` / `join`; limit+offset are ours
--- @param orderBy string
--- @return table[]
local function queryPaged(tables, fields, args, orderBy)
	local out, offset = {}, 0
	for _ = 1, MAX_PAGES do
		local page = cargo.query(tables, fields, {
			where   = args.where,
			groupBy = args.groupBy,
			having  = args.having,
			join    = args.join,
			orderBy = orderBy,
			limit   = PAGE_SIZE,
			offset  = offset,
		})
		for _, row in ipairs(page) do
			table.insert(out, row)
		end
		if #page < PAGE_SIZE then break end
		offset = offset + PAGE_SIZE
	end
	return out
end

--- Every page with at least one past location, as page IDs: the Moved
--- filter's answer, read once per #invoke. A join would ask it in one query,
--- but every column this module names bare would then be ambiguous against
--- the stint table's own Country, Park and Opened. So the set comes first and
--- the filter is an IN list, as the country filter's past titles already are.
--- Keyed by _pageID, not title: names compare case- and accent-blind, and
--- SpinOsaurus is not Spinosaurus.
local movedIdCache
local function movedPageIds()
	if not movedIdCache then
		movedIdCache = {}
		for _, row in ipairs(queryPaged('Roller_Coaster_Past_Locations', '_pageID=ID',
			{ where = BASE_WHERE, groupBy = '_pageID' }, '_pageID')) do
			local id = tonumber(row.ID)
			if id then table.insert(movedIdCache, string.format('%d', id)) end
		end
	end
	return movedIdCache
end

--- The Moved filter as a WHERE arm: 'yes' has a past location, 'no' has none.
--- Anything else is no filter. A table without past locations (parks) cannot
--- have moved, so 'yes' matches nothing there and 'no' everything.
local function movedClause(value, cfg)
	if value ~= 'yes' and value ~= 'no' then return nil end
	local ids = cfg.pastLocations and movedPageIds() or {}
	if #ids == 0 then return value == 'yes' and '1=0' or nil end
	local list = table.concat(ids, ',')
	return value == 'yes' and ('_pageID IN (' .. list .. ')') or ('_pageID NOT IN (' .. list .. ')')
end

--- The Photo filter as a WHERE arm: 'yes' is a row the list shows a photo for,
--- 'no' one it shows the placeholder for. Anything else is no filter.
---
--- A photo is the row's own image column, else a documented photo, the same
--- two places resolveRowImage looks. The documented half is an ID list of
--- pages whose column is empty, from Module:ImageGallery, which owns the
--- Images joins. A table with no image column has no photos, so 'yes' matches
--- nothing there and 'no' everything.
local function photoClause(value, cfg)
	if value ~= 'yes' and value ~= 'no' then return nil end
	local col = cfg.image and cfg.image ~= false and cfg.image.column
	if not col then return value == 'yes' and '1=0' or nil end

	local ids = {}
	local ok, imageGallery = pcall(require, 'Module:ImageGallery')
	if ok and imageGallery and imageGallery.photographedPageIds then
		local ok2, got = pcall(imageGallery.photographedPageIds,
			cfg.mainTable, col, cfg.image.subject)
		if ok2 and type(got) == 'table' then ids = got end
	end

	local own  = '(' .. col .. ' IS NOT NULL AND ' .. col .. ' != "")'
	local none = '(' .. col .. ' IS NULL OR ' .. col .. ' = "")'
	if #ids == 0 then return value == 'yes' and own or none end
	local list = table.concat(ids, ',')
	if value == 'yes' then
		return '(' .. own .. ' OR _pageID IN (' .. list .. '))'
	end
	return '(' .. none .. ' AND _pageID NOT IN (' .. list .. '))'
end

--- Coasters and rides have one variant slot for the whole page, so a variant
--- belongs to a product only when the page names exactly one product and one
--- variant. The public API applies the same rule. These are the pages that
--- break it, as a title set: two or more variants, or a variant beside two or
--- more products. Their variant reads as Unknown. A list field can't be counted
--- in a WHERE, so the member counts come from the list's helper table.
local unpairedCache = {}
local function unpairedVariantTitles(mainTable, productColumn, variantColumn)
	local key = mainTable .. '|' .. productColumn .. '|' .. variantColumn
	if unpairedCache[key] then return unpairedCache[key] end
	local titles = {}
	local function collect(listColumn, extra)
		local ids = {}
		for _, row in ipairs(queryPaged(mainTable .. '__' .. listColumn, '_rowID=Row',
			{ groupBy = '_rowID', having = 'COUNT(*) > 1' }, '_rowID')) do
			local id = tonumber(row.Row)
			if id then table.insert(ids, string.format('%d', id)) end
		end
		for first = 1, #ids, 200 do
			local chunk = {}
			for i = first, math.min(first + 199, #ids) do table.insert(chunk, ids[i]) end
			for _, row in ipairs(queryPaged(mainTable, '_pageTitle', {
				where = '_ID IN (' .. table.concat(chunk, ',') .. ') AND ' .. BASE_WHERE .. (extra or ''),
				groupBy = '_pageTitle',
			}, '_pageTitle')) do
				titles[row._pageTitle] = true
			end
		end
	end
	collect(productColumn, ' AND ' .. variantColumn .. ' HOLDS LIKE "%"')
	collect(variantColumn)
	unpairedCache[key] = titles
	return titles
end

--- The variant level reads the attraction's own columns when there is no
--- component table to pair them. nil when it doesn't.
local function unpairedFor(f, mainTable)
	if not (f.scopedToProduct and f.productList and not f.table) then return nil end
	return unpairedVariantTitles(mainTable, f.pairColumn, f.columns[1])
end

--- Sanitise a user-supplied filter value before interpolating into SQL.
---
--- `keepSemicolons` is for free-text search only, and exists for the same reason
--- the note below quoteList does: a disambiguated title carries one — "Dodgems
--- (Billy Irvin; opened 2008)" — and now that _pageTitle is a search column,
--- stripping it means pasting the exact title of the page you want matches
--- nothing. What keeps the value inside its literal is the quote/backslash
--- escaping at the query boundary, not this; the separator strip is defence in
--- depth, and a semicolon cannot act as one without first breaking out.
local function sanitiseInput(str, keepSemicolons)
	if str == nil then return '' end
	str = str:gsub('[%c]', '')
	str = str:gsub('%-%-+', ''):gsub('/%*', ''):gsub('%*/', '')
	if not keepSemicolons then
		str = str:gsub(';', '')
	end
	if #str > 200 then str = str:sub(1, 200) end
	return str
end

--- Split a comma-separated arg string into a trimmed, sanitised array.
local function splitArg(str)
	local result = {}
	if str == nil or str == '' then return result end
	for part in str:gmatch('[^,]+') do
		local trimmed = part:match('^%s*(.-)%s*$')
		if trimmed ~= '' then
			table.insert(result, sanitiseInput(trimmed))
		end
	end
	return result
end

--- Sanitise then escape a value for use inside a double-quoted SQL
--- string literal. Delegates the actual quote/backslash escaping to
--- Module:CargoUtils.escapeSql, which is shared with other
--- Cargo-querying modules; sanitiseInput's stripping above (control
--- characters, comment markers, semicolons, length cap) remains specific
--- to this module's free-text filter input from the public-facing UI.
local function escapeSql(str)
	return cargoUtils.escapeSql(sanitiseInput(str))
end

-- IN (...) lists of page titles or already-sanitised filter values are built
-- with Module:CargoUtils.quoteList, which escapes without sanitising. An earlier
-- local escapeSqlSingle folded sanitiseInput into that step, which stripped
-- semicolons from legitimate disambiguated titles ("... (Frontier City; opened
-- 2013)") so they no longer matched _pageTitle. Sanitisation now happens only at
-- the input boundary (splitArg); escaping happens only at the query boundary.

--- Sanitise then escape a value for safe use as the literal portion of a
--- SQL LIKE pattern (i.e. inside the part that will sit between %
--- wildcards, such as `LIKE "%value%"`). Delegates the wildcard escaping
--- (in addition to the same quote/backslash escaping escapeSql does) to
--- Module:CargoUtils.escapeLikePattern, so a value containing a literal %
--- or _ (e.g. a ride named "100% Wooden", or "Go_Kart Track") is matched
--- as itself rather than having that character silently reinterpreted as
--- a wildcard. Use this instead of escapeSql for any value going inside a
--- LIKE pattern; escapeSql remains correct for exact-match clauses and
--- IN (...) lists, where there's no pattern-matching to protect.
---
--- `keepSemicolons` is passed only by the free-text `q` callers (see
--- sanitiseInput). The list-filter callers leave it off: their values arrive via
--- splitArg, which has already stripped semicolons, and each of them pairs this
--- with escapeSql on the same value — so keeping one and not the other would let
--- the exact and LIKE halves of a clause disagree.
local function escapeLikePattern(str, keepSemicolons)
	return cargoUtils.escapeLikePattern(sanitiseInput(str, keepSemicolons))
end

--- Lower-case and strip accents, for every Lua-side re-test of a free-text hit.
---
--- The database folds and Lua does not. The wiki's collation is
--- accent-insensitive, so `Name LIKE "%muhle%"` returns Rattenmühle — and a
--- re-test here using a plain :lower() substring comparison is STRICTER than the
--- SQL that produced the row. That disagreement is not cosmetic: the re-test
--- below decides whether a row matched on its CURRENT facts or only on a past
--- location, so a row the fold would have matched was reported as a relocation,
--- earning an operating attraction that has never moved a "Relocated" tag and an
--- empty "Formerly:" line. Shared with Module:ImageSubjects, whose search hit the
--- same wall, so the two cannot drift apart on what matches.
local fold = cargoUtils.fold

--- Length in CHARACTERS, not bytes: counts UTF-8 lead bytes (everything that is
--- not a 0x80–0xBF continuation byte), so "ö" is one, not two.
local function charLen(str)
	local _, n = tostring(str or ''):gsub('[^\128-\191]', '')
	return n
end

--- Whether a free-text query is matched as a SUBSTRING (`%q%`) or exactly.
---
--- A single character is matched exactly. `%a%` is an unindexable scan of every
--- searched column plus the past-locations table, and it cannot narrow 13,000
--- rides to anything a person can read — but dropping one-character queries
--- outright would put a page out of reach, because attractions really are named
--- that: "X (Särkänniemi)" is a ride called X. Exact matching serves that page
--- with an indexable comparison instead, so the query that costs the most is the
--- one that stops being a scan.
local function isSubstringQuery(q)
	return charLen(q) >= 2
end

--- Strip wikitext links and markup, returning plain text.
local function stripLinks(str)
	if str == nil or str == '' then return nil end
	str = str:gsub('%[%[.-%|(.-)%]%]', '%1')
	str = str:gsub('%[%[(.-)%]%]', '%1')
	str = str:gsub("'''", ''):gsub("''", '')
	str = str:gsub("[\"'`]*%s*UNIQ%-%-%a+%-%x+%-QINU%s*[\"'`]*", '')
	str = str:match('^%s*(.-)%s*$')
	return str ~= '' and str or nil
end

--- Uppercase the first letter of a string, leaving the rest unchanged.
local function ucfirst(str)
	if not str or str == '' then return str end
	return str:sub(1,1):upper() .. str:sub(2)
end

--- Normalise a raw name field: strip markup, default nil/blank/unknown to 'Unknown'.
local function normaliseName(raw)
	local s = stripLinks(raw)
	if s == nil or s == '' or s:lower() == 'unknown' then
		return 'Unknown'
	end
	return s
end

-- Pre-compiled patterns for normaliseOptionValue
local PAT_WIKILINK_OPEN    = '%[%['
local PAT_WIKILINK_EXTRACT = '%[%[(.-)%]%]'
local PAT_PAREN            = '%b()'
local PAT_LINK_BARE        = '%[%[(.-)%]%]'
local PAT_BOLD             = "'''"
local PAT_ITALIC           = "''"
local PAT_HTML_TAG         = '<[^>]+>'
local PAT_TRIM             = '^%s*(.-)%s*$'

--- Normalise a single raw Cargo value for use as a list filter option.
---
--- `keepTarget` suppresses the disambiguator strip, so `[[AquaTube (Polin
--- product)|AquaTube]]` yields the page rather than the display name. A product
--- facet needs that: two manufacturers ship an AquaTube, and the stripped form
--- silently merges them into one option that then matches both. Everything else
--- wants the short form, which is why this is opt-in.
local function normaliseOptionValue(raw, keepTarget)
	if not raw or raw == '' then return {} end
	raw = raw:gsub("[\"'`]*%s*UNIQ%-%-%a+%-%x+%-QINU%s*[\"'`]*", '')
	raw = raw:gsub('[%c]', '')
	raw = raw:match(PAT_TRIM)
	if not raw or raw == '' then return {} end

	if not raw:find('[[', 1, true) and not raw:find('(', 1, true) then
		local trimmed = raw:match(PAT_TRIM)
		return trimmed ~= '' and { trimmed } or {}
	end

	local parts = {}
	local linkCount = 0
	for _ in raw:gmatch(PAT_WIKILINK_OPEN) do linkCount = linkCount + 1 end

	-- One link is normally left whole and cleaned up below, which is fine until
	-- the cell carries text OUTSIDE the link: "[[Disk'O (Zamperla product)|Disk'O]]
	-- Coaster" cleans up to "Disk'O (Zamperla product) Coaster", a product page
	-- that does not exist. A caller asking for targets wants the target, however
	-- many links there are, so it takes the extracting path from one link up.
	if linkCount >= 2 or (keepTarget and linkCount == 1) then
		for link in raw:gmatch(PAT_WIKILINK_EXTRACT) do
			local target = link:match('^(.-)%|') or link
			target = target:match('[^:]+$') or target
			target = target:match(PAT_TRIM)
			if target ~= '' then table.insert(parts, target) end
		end
	else
		table.insert(parts, raw)
	end

	local result = {}
	for _, part in ipairs(parts) do
		if not keepTarget then part = part:gsub(PAT_PAREN, '') end
		part = part:gsub('%[%[(.-)%|.-%]%]', '%1')
		part = part:gsub(PAT_LINK_BARE, '%1')
		part = part:match('[^:]+$') or part
		part = part:gsub(PAT_BOLD, ''):gsub(PAT_ITALIC, '')
		part = part:gsub(PAT_HTML_TAG, '')
		part = part:match(PAT_TRIM)
		if part ~= '' then table.insert(result, part) end
	end
	return result
end

-- ---------------------------------------------------------------------------
-- Redirects
-- ---------------------------------------------------------------------------
-- Cargo stores the link each article typed, so a product or company cited
-- through a redirect -- [[Galaxi (model)]] for [[Galaxi (product)]] -- stood as
-- an option of its own, and ticking the real page missed those rows. Options
-- fold every link onto the page it resolves to (resolveLinks); the WHERE widens
-- each value to every title reaching it (withRedirects). Both halves have to
-- give the same answer, or an option's count disagrees with its results.

-- Link key -> canonical title, or false once known not to be a redirect.
-- Module state is per-parse, so this is per request.
local canonByKey = {}

--- A link target as a page title: MediaWiki ignores first-letter case and
--- treats underscores as spaces, and resolvePageTitles compares exactly.
local function linkKey(target)
	target = target:gsub('_', ' '):match(PAT_TRIM):gsub('^:%s*', '')
	return ucfirst(target)
end

--- Resolve, in batches, every link target cited in `raws` not already known.
--- Call it on a gather's rows before running resolveLinks over them. A column
--- holding no links costs nothing.
local function learnLinks(raws)
	local wanted, seen = {}, {}
	for _, raw in ipairs(raws) do
		if raw and raw ~= '' then
			for target in raw:gmatch('%[%[([^%]|]*)') do
				local key = linkKey(target)
				if key ~= '' and canonByKey[key] == nil and not seen[key] then
					seen[key] = true
					table.insert(wanted, key)
				end
			end
		end
	end
	-- 500 a query keeps the IN list sane; Rides cites ~700 product pages.
	for i = 1, #wanted, 500 do
		local batch = {}
		for j = i, math.min(i + 499, #wanted) do table.insert(batch, wanted[j]) end
		local resolved = cargoUtils.resolvePageTitles(batch)
		for _, key in ipairs(batch) do
			local canon = resolved[key]
			canonByKey[key] = (canon and canon ~= key) and canon or false
		end
	end
end

--- `raw` with every link pointed at the page it resolves to. The display text
--- after a pipe is kept, so only the option's value moves.
local function resolveLinks(raw)
	if not raw or not raw:find('[[', 1, true) then return raw end
	return (raw:gsub('%[%[([^%]|]*)', function(target)
		local canon = canonByKey[linkKey(target)]
		if canon then return '[[' .. canon end
	end))
end

--- Whether a list filter's values are link targets that redirects can reach.
--- A list field's members, a variant name and a yes/no are not.
local function resolvesLinks(f)
	return not (f.listField or f.verbatimValues or f.boolean or f.nullMeansValue)
end

local redirectCache = {}

--- `values` plus every redirect title reaching one of them, lower-cased as the
--- values themselves arrive from the URL.
---
--- cargoUtils.findAllTitlesForPages is this question for an exact title, but
--- neither half of that holds here: the gadget lower-cases values, and a short
--- facet (Manufacturer, Owner) strips the disambiguator, so "vekoma" has to
--- find the redirects to "Vekoma (company)" as well. Hence the LIKE, and the
--- same strip in Lua that normaliseOptionValue applies to an option.
---
--- @param values string[]
--- @param short boolean  values are paren-stripped; false for a product's full title
--- @return string[]
local function withRedirects(values, short)
	local wanted = {}
	for _, v in ipairs(values) do
		if v ~= '' and v:lower() ~= 'unknown' then table.insert(wanted, v:lower()) end
	end
	if #wanted == 0 then return values end

	local cacheKey = (short and 's' or 'x') .. '|' .. table.concat(wanted, '\1')
	local extra = redirectCache[cacheKey]
	if not extra then
		local parts, want = {}, {}
		for _, v in ipairs(wanted) do
			want[v] = true
			table.insert(parts, '_pageNameOrRedirect = "' .. cargoUtils.escapeSql(v) .. '"')
			if short then
				table.insert(parts, '_pageNameOrRedirect LIKE "'
					.. cargoUtils.escapeLikePattern(v) .. ' (%"')
			end
		end
		local rows = cargo.query('_pageData', '_pageTitle=Title,_pageNameOrRedirect=Target', {
			where = '_pageNamespace = 0 AND (' .. table.concat(parts, ' OR ') .. ')',
			limit = 5000,
		})
		extra = {}
		local seen = {}
		for _, v in ipairs(wanted) do seen[v] = true end
		for _, row in ipairs(rows or {}) do
			local title, target = row.Title, row.Target
			if title and target and title ~= target then
				local reached = target
				if short then reached = target:gsub(PAT_PAREN, ''):match(PAT_TRIM) end
				-- Only an exact answer counts: the = and LIKE are collation-blind.
				local t = title:lower()
				if want[reached:lower()] and not seen[t] then
					seen[t] = true
					table.insert(extra, t)
				end
			end
		end
		redirectCache[cacheKey] = extra
	end
	if #extra == 0 then return values end
	local out = {}
	for _, v in ipairs(values) do table.insert(out, v) end
	for _, t in ipairs(extra) do table.insert(out, t) end
	return out
end

--- Accumulate normalised option values into a count map.
local function accumulateOption(raw, count, map, labels, order, booleanField, keepTarget, targets, shortLabel)
	local values = normaliseOptionValue(raw, keepTarget)
	for _, v in ipairs(values) do
		local display = v
		if booleanField then
			if v == '1' then display = 'Yes'
			elseif v == '0' then display = 'No'
			end
		end
		if display:lower() == 'unknown' then display = 'Unknown' end
		if shortLabel then
			-- Value keeps the page, label drops the disambiguator: the option
			-- reads "AquaTube" but matches only Polin's. Two products whose short
			-- names collide are separated again by resolveLabelCollisions.
			-- Only a product does this. A variant's parenthetical is part of its
			-- NAME -- "Mega Disk'O (24)" is what the ride is -- so dropping it
			-- built an option value that could never match the row it came from.
			local short = display:gsub('%s*%b()%s*$', '')
			if short ~= '' then display = short end
		end
		display = ucfirst(display)
		local key = v:lower()
		if not map[key] then
			map[key] = 0
			labels[key] = display
			-- The key is lower-cased for matching, so the label fallback needs
			-- the title as the wiki spells it kept alongside it.
			if targets then targets[key] = v end
			table.insert(order, key)
		end
		map[key] = map[key] + count
	end
end

--- Who makes each product page, from the class's product table.
---
--- The manufacturer is what tells two same-named products apart: six makers
--- ship a "Family Coaster". It rides on the option as `hint`, a second line the
--- gadget prints under the name, so every product reads the same way whether or
--- not its name collides -- the old rule put "(SBF Visa Group product)" on some
--- rows and nothing on the rest, and "(product)" or "(model)" on others still,
--- because the disambiguator is whatever the page title happens to say.
---
--- @param productTable string|nil  the class's <X>_Products table
--- @return table  lower-cased page title -> "Vekoma", or "A, B" for several
local function productMakers(productTable)
	local makers = {}
	if not productTable then return makers end
	local rows = queryPaged(productTable, '_pageName=Page,Manufacturer',
		{ where = BASE_WHERE }, '_pageName')
	for _, row in ipairs(rows) do
		local names = {}
		for _, n in ipairs(normaliseOptionValue(row.Manufacturer)) do
			table.insert(names, ucfirst(n))
		end
		if row.Page and #names > 0 then
			makers[row.Page:lower()] = table.concat(names, ', ')
		end
	end
	return makers
end

local function shortProductName(target)
	local short = target:gsub('%s*%b()%s*$', '')
	return short ~= '' and short or target
end

--- Name + maker pairs more than one product option lays claim to.
---
--- A product is labelled by its short name with its maker beside it, which
--- separates nearly every collision. What it cannot separate is two options
--- with no product row behind them -- `[[Little Dipper (model)]]` and plain
--- "Little Dipper" text -- or one maker's two pages. Those fall back to the
--- full title, which is unique by construction.
---
--- The set is computed from the UNFILTERED vocabulary, never from the options
--- currently on screen. Decided per-facet it changed as other filters moved:
--- Disk'O read as "Disk'O (Zamperla product)" until you ticked Zamperla, which
--- dropped the generic page from the facet and shortened the label back. A
--- product must be called the same thing whatever else is selected.
---
--- @param targets table  lower-cased value -> title as the wiki spells it
--- @param makers table|nil  from productMakers
--- @return table  set of "short name\0maker" keys that need the full title
local function ambiguousShortNames(targets, makers)
	local claimedBy, ambiguous = {}, {}
	for value, target in pairs(targets) do
		local key = shortProductName(target):lower() .. '\0' .. ((makers or {})[value] or '')
		if claimedBy[key] and claimedBy[key] ~= value then
			ambiguous[key] = true
		else
			claimedBy[key] = value
		end
	end
	return ambiguous
end

--- Label and order the variant level's three special buckets (§4.4, §4.5).
---
--- A blank `product_variant` is not a missing answer, it is one of two answers,
--- and only the product's catalogue can say which: with no named variants
--- declared, blank means the product ships one configuration and this is it --
--- *Base*. With variants declared, blank means nobody recorded which one --
--- *Unknown*. The stored value is the empty string either way; only the label
--- moves, and only the label, so the arg value every branch already matches on
--- stays 'Unknown'.
---
--- `Custom` is derived and never stored as a variant row (§4.5) -- it is a value
--- matching no catalogue entry, which is legitimate. It sorts after the real
--- configurations rather than among them.
---
--- Order: catalogued and recorded variants by count, then Custom, then the
--- blank. Counting the blank into the ordinary sort would put it first on almost
--- every product -- 90 of Disk'O's 91 -- burying the actual answers under the
--- absence of one.
---
--- @param items table[]  sorted options; not mutated, a new order is returned
--- @param variantTable string|nil  the class's <X>_Product_Variants table
--- @param product string|nil  the single selected product page
--- @return table[]
local function applyVariantBuckets(items, variantTable, product)
	local declaresVariants = false
	if variantTable and product and product ~= '' then
		-- Every product has a synthesised row whose Variant_Name is unset, so
		-- "declares variants" has to ask for named ones specifically.
		local rows = cargo.query(variantTable, 'COUNT(*)=N', {
			where = 'Parent_Product = "' .. escapeSql(product) .. '"'
			     .. ' AND Variant_Name IS NOT NULL AND Variant_Name != ""'
		})
		declaresVariants = (tonumber((rows[1] or {}).N) or 0) > 0
	end

	local named, custom, blank = {}, nil, nil
	for _, m in ipairs(items) do
		local key = (m.value or ''):lower()
		if key == 'unknown' then
			m.label = declaresVariants and 'Unknown' or 'Base'
			blank = m
		elseif key == 'custom' then
			custom = m
		else
			table.insert(named, m)
		end
	end

	local out = named
	if custom then table.insert(out, custom) end
	if blank  then table.insert(out, blank)  end
	return out
end

--- Label each product option: short name plus maker, or full title where even
--- that pair is ambiguous.
---
--- @param items table[]  { value, label, count }; mutated in place, gains `hint`
--- @param targets table  lower-cased value -> title as the wiki spells it
--- @param ambiguous table  from ambiguousShortNames, over the whole vocabulary
--- @param makers table|nil  from productMakers
--- @return table[]
local function applyProductLabels(items, targets, ambiguous, makers)
	for _, m in ipairs(items) do
		local target = (targets or {})[m.value] or m.value
		local short  = shortProductName(target)
		local maker  = (makers or {})[m.value]
		local key    = short:lower() .. '\0' .. (maker or '')
		m.label = ucfirst((ambiguous or {})[key] and target or short)
		m.hint  = maker
	end
	return items
end

--- Build a sorted options array from a map/labels/order set.
local function buildOptionsFromMap(map, labels, order)
	local result = {}
	for _, key in ipairs(order) do
		table.insert(result, { value = key, label = labels[key], count = map[key] })
	end
	return result
end

--- Sort a list options array: descending count, then ascending label (case-insensitive).
local function sortOptions(items)
	table.sort(items, function(a, b)
		if a.count ~= b.count then return a.count > b.count end
		return (a.label or ''):lower() < (b.label or ''):lower()
	end)
	return items
end

--- Wrap exported functions in pcall, returning a JSON error div on failure.
local function pcallWrapped(fn, frame)
	local ok, result = pcall(fn, getArgs(frame))
	if not ok then
		return '<div class="ab-data" style="display:none">' .. mw.text.jsonEncode({ error = tostring(result) }) .. '</div>'
	end
	return result
end

--- Resolve the display name for the attraction_location subtitle strategy.
---
--- The rule is Module:Travelling's, shared with the country page: a park-less
--- attraction names its showman in brackets -- "Travelling (Billy Irvin)" -- so a
--- hit on the owner can explain itself on screen. Kept as a named local
--- because the testcases reach it through the internal table.
local function resolveAttractionLocation(park, owner, location, country)
	return Travelling.label(park, owner, location, country)
end

-- ---------------------------------------------------------------------------
-- Config loading
-- ---------------------------------------------------------------------------

--- Expand a `product` block into the three list filters it presents.
---
--- Manufacturer -> Product -> Variant is one control in the sidebar, but each
--- level is an ordinary list filter underneath: same arg keys as the three
--- separate filters it replaces (`manufacturer`, `product`, `product_variant`),
--- so existing links keep working, and every generic consumer reaches them
--- through filtersOfType.
---
--- The cascade is soft at the top and hard at the bottom. Manufacturer only
--- narrows Product -- the facet counts do that already, and "I know the product
--- but not who built it" is a real way in. Variant is hidden until exactly one
--- product is selected, because variant names are product-scoped: "No. 1",
--- "48" and "Medium" are the live top values, and across products they mean
--- nothing.
---
--- `componentTable` picks the backend. With one, product and variant read a
--- child table holding one row per component, which is both exact and paired.
--- Without one they read the attraction's own Product column, which slash-joins
--- several products into one cell and cannot pair them with their variants.
local function expandProductFilter(f, mainTable)
	if f.subFilters then return end
	local productColumn = f.productColumn or 'Product'
	local variantColumn = f.variantColumn or 'Product_Variant'
	-- Without a component table, product and variant are the attraction's own
	-- columns: Cargo lists of wikitext. A list takes only the HOLDS family and
	-- cannot be grouped on, so both levels have to know.
	local productList = (not f.componentTable and productSchema.productIsList(mainTable or '')) or nil

	f.subFilters = {
		{
			type    = 'list',
			label   = f.manufacturerLabel or 'Manufacturer',
			columns = { f.manufacturerColumn or 'Manufacturer' },
			argKey  = 'manufacturer',
			-- `manufacturerPill` on the block puts the maker on the row as a
			-- chip, after the others. The product stays off the row.
			pill            = f.manufacturerPill or false,
			pillLast        = true,
			pillSkipUnknown = true,
		},
		{
			type          = 'list',
			label         = f.productLabel or 'Product',
			columns       = { productColumn },
			table         = f.componentTable,
			argKey        = 'product',
			pill          = false,
			productValues = true,
			productList   = productList,
			-- Where each product's maker is read from, for the line under its name.
			productTable  = f.productTable,
			-- The block's own `collapsed` shuts this level only: the maker stays
			-- open, and picking one is what shortens this list enough to read.
			collapsed     = f.collapsed,
		},
		{
			type            = 'list',
			label           = f.variantLabel or 'Variant',
			columns         = { variantColumn },
			table           = f.componentTable,
			argKey          = 'product_variant',
			pill            = false,
			scopedToProduct = true,
			productList     = productList,
			-- Verbatim, unlike the product level: a variant's parenthetical is
			-- part of its name ("Mega Disk'O (24)", "Disk'O Coaster (24, long)"),
			-- not a disambiguator. Stripping it produced an option that matched
			-- none of the rows it was counted from -- pick it and get nothing.
			verbatimValues  = true,
			-- The catalogue of named variants for the selected product. It answers
			-- one question the attraction rows cannot: whether a blank means the
			-- base configuration or an unrecorded one (§4.4).
			variantTable    = f.variantTable,
			-- A blank is a real answer here, not an absence, so the aux gather
			-- keeps its empty rows instead of guarding them away.
			emptyBucket     = true,
			-- With a component table both predicates can land on one row, which
			-- is the whole reason the child table earns its place: a slide
			-- running a TORNADO 45 and a TornadoWAVE 60 must not answer to
			-- product=TORNADO + variant=60.
			pairWith        = f.componentTable and 'product' or nil,
			pairColumn      = productColumn,
		},
	}
end

local function parseConfig(args)
	local name = args.config_name
	if not name or name == '' then
		error('AttractionBrowser: no config_name provided')
	end
	local subName = name:sub(1,1):upper() .. name:sub(2)
	local submodule = 'Module:AttractionBrowser/' .. subName
	local ok, cfg = pcall(require, submodule)
	if not ok then
		error('AttractionBrowser: could not load config "' .. name .. '" from ' .. submodule .. ': ' .. tostring(cfg))
	end
	if type(cfg) ~= 'table' then
		error('AttractionBrowser: ' .. submodule .. ' must return a table, got ' .. type(cfg))
	end
	-- Expansion is idempotent and also happens lazily in filtersOfType, so a
	-- config reached any other way still behaves; doing it here keeps getConfig's
	-- payload complete for the gadget.
	for _, f in ipairs(cfg.filters or {}) do
		if f.type == 'product' then expandProductFilter(f, cfg.mainTable) end
	end
	-- A travelling control on a table Module:Travelling cannot ask would only
	-- ever match nothing, so the gadget never sees it.
	if not Travelling.supports(cfg.mainTable or '') then
		for i = #(cfg.filters or {}), 1, -1 do
			if cfg.filters[i].type == 'travelling' then table.remove(cfg.filters, i) end
		end
	end
	-- Likewise a Moved control on a table with no past locations.
	if not cfg.pastLocations then
		for i = #(cfg.filters or {}), 1, -1 do
			if cfg.filters[i].type == 'moved' then table.remove(cfg.filters, i) end
		end
	end
	-- And a Photo control on a table with no image column.
	if not (cfg.image and cfg.image ~= false and cfg.image.column) then
		for i = #(cfg.filters or {}), 1, -1 do
			if cfg.filters[i].type == 'photo' then table.remove(cfg.filters, i) end
		end
	end
	return cfg
end

function p.getConfig(frame)
	local args = getArgs(frame)
	local name = args.config_name or args[1]
	if not name or name == '' then
		return wrapJson({ error = 'AttractionBrowser: getConfig requires config_name' })
	end
	local ok, cfg = pcall(parseConfig, { config_name = name })
	if not ok then
		return wrapJson({ error = tostring(cfg) })
	end
	return wrapJson({ config = cfg })
end

-- ---------------------------------------------------------------------------
-- Config-driven helpers
-- ---------------------------------------------------------------------------

--- Normalise historyType to an array (accepts string or array in config).
local function historyTypes(f)
	if not f.historyType then return {} end
	if type(f.historyType) == 'table' then return f.historyType end
	return { f.historyType }
end

--- Return the history sub-filter mode for a list filter ('both', 'current', 'formerly').
local function historyFilterMode(args, f)
	local key = (f.argKey or (f.columns and f.columns[1] and f.columns[1]:lower()) or '') .. '_history'
	local val = args[key]
	if val == 'current' or val == 'formerly' then return val end
	return 'both'
end

--- Build a SQL clause for formerStatuses.
local function buildFormerStatusClause(cfg_filter, statusCol)
	local fs = cfg_filter.formerStatuses
	if not fs or #fs == 0 then return nil end
	statusCol = statusCol or 'Status'
	local parts = {}
	for _, s in ipairs(fs) do
		table.insert(parts, cargoUtils.buildValueMatchClause(statusCol, s:lower()))
	end
	return '(' .. table.concat(parts, ' OR ') .. ')'
end

--- Match one normalised option value against one column that may hold a plain
--- string or a wikilink.
---
--- The option value is the link *target* with its disambiguator stripped, so
--- matching only `[[v]]` and `[[v|` misses every disambiguated target — the
--- shape Product fields use throughout — and a facet reads "PIPEline (52)" yet
--- returns nothing when clicked. The `[[v (` alternative reconnects the option
--- to its rows; the space before the paren keeps "PIPEline" from matching
--- "PIPEline Junior".
---
--- COALESCE keeps the clause safe when a caller wraps it in NOT.
---
--- `isList`: the column is a Cargo list of wikitext (a rebuilt table's Product
--- and Product_Variant). Only the HOLDS family is legal there, so no function
--- may wrap it; the comparison runs per member, under the table's
--- case-insensitive collation.
local function buildValueAlternatives(col, value, exactTarget, isList)
	local exact = escapeSql(value)
	local liked = escapeLikePattern(value)
	if isList then
		if exactTarget then
			return string.format('(%s HOLDS LIKE "%%[[%s]]%%" OR %s HOLDS LIKE "%%[[%s|%%")',
				col, liked, col, liked)
		end
		return string.format(
			'(%s HOLDS "%s" OR %s HOLDS LIKE "%%[[%s]]%%" OR %s HOLDS LIKE "%%[[%s|%%" OR %s HOLDS LIKE "%%[[%s (%%")',
			col, exact, col, liked, col, liked, col, liked)
	end
	local lower = 'LOWER(COALESCE(' .. col .. ',""))'
	if exactTarget then
		-- The value is a full page title, disambiguator and all, so only the two
		-- link forms can carry it. The bare-name alternatives are what the third
		-- pattern below exists to reconnect, and they are also what lets a short
		-- product name absorb a longer one starting with it; a target cannot.
		-- The %...% wrapping stays: a parent Product cell may slash-join several.
		return string.format(
			'(%s LIKE "%%[[%s]]%%" OR %s LIKE "%%[[%s|%%")',
			lower, liked, lower, liked
		)
	end
	return string.format(
		'(COALESCE(%s,"") = "%s" OR %s LIKE "%%[[%s]]%%" OR %s LIKE "%%[[%s|%%" OR %s LIKE "%%[[%s (%%")',
		col, exact, lower, liked, lower, liked, lower, liked
	)
end

--- Build a wikilink-aware column match clause for a set of values across one or more columns.
--- Uses COALESCE to handle NULL columns safely in NOT expressions.
local function buildColMatchClause(columns, values)
	if #columns == 0 or #values == 0 then return nil end
	local colParts = {}
	for _, v in ipairs(values) do
		local cParts = {}
		for _, col in ipairs(columns) do
			table.insert(cParts, buildValueAlternatives(col, v))
		end
		table.insert(colParts, '(' .. table.concat(cParts, ' OR ') .. ')')
	end
	return '(' .. table.concat(colParts, ' OR ') .. ')'
end

--- Query the history table for page titles matching the given values and history types.
--- Returns an array of page title strings, or an empty array if none found.
local function buildHistoryInList(values, htypes, histTable)
	if #values == 0 or #htypes == 0 or not histTable then return {} end
	local histParts  = {}
	local htypeParts = {}
	for _, v in ipairs(values) do
		local exact = escapeSql(v)
		local liked = escapeLikePattern(v)
		table.insert(histParts, string.format(
			'(Name = "%s" OR LOWER(Name) LIKE "%%[[%s]]%%" OR LOWER(Name) LIKE "%%[[%s|%%" OR LOWER(Name) LIKE "%%|%s]]%%")',
			exact, liked, liked, liked
		))
	end
	for _, ht in ipairs(htypes) do
		table.insert(htypeParts, '"' .. escapeSql(ht) .. '"')
	end
	local rows = queryPaged(histTable, '_pageTitle', {
		where   = 'Type IN (' .. table.concat(htypeParts, ',') .. ')' ..
		          ' AND Position > 1' ..
		          ' AND (' .. table.concat(histParts, ' OR ') .. ')' ..
		          ' AND _pageNamespace = 0',
		groupBy = '_pageTitle',
	}, '_pageTitle')
	local titles = {}
	for _, row in ipairs(rows) do
		table.insert(titles, row._pageTitle)
	end
	return titles
end

-- Auxiliary-table lookups are re-run every time buildWhere is rebuilt, and
-- p._options rebuilds it once per filter. Memoise per request; the module state
-- is per-parse, so this can't leak across pages.
local auxTitleCache = {}

-- Same reasoning for the redirect lookup below: two _pageData reads per distinct
-- query, not per buildWhere call.
local aliasCache = {}

-- Enough for any real query; a two-letter search matching hundreds of redirects
-- would otherwise put hundreds of titles into every WHERE.
local ALIAS_LIMIT = 50

--- What the redirects matching a free-text query point at, split by what the
--- target is:
---
---   titles — articles, matched on _pageTitle. A former or alternative title
---            reaches the article this way: a redirect has no row in any
---            attraction table and the searched columns hold only the current name.
---   names  — disambiguation pages, matched as though the page's name had been
---            typed. "€uro" finds the redirect [[€uro Coaster]], whose target
---            [[Euro Coaster]] lists everything named Euro Coaster, so the search
---            runs "Euro Coaster" too. Its _pageTitle would match no attraction.
---
--- Redirect titles are matched on the same exact-or-substring rule as names. The
--- query itself is checked as a disambiguation title as well, so typing
--- "Nemesis (disambiguation)" searches "Nemesis".
---
--- Used by BOTH the WHERE and the per-row re-check, and it must give the same
--- answer in each — a row admitted here matches nothing literally typed, so a
--- re-check ignorant of the alias would call it a past-location hit and tag the
--- article "Relocated".
---
--- @return table|nil  { titles = string[], titleSet = set, names = string[] },
---         nil when nothing matched
local function searchAliases(q)
	if not q or q == '' then return nil end
	local hit = aliasCache[q]
	if hit ~= nil then return hit or nil end

	local titleClause = isSubstringQuery(q)
		and ('_pageTitle LIKE "%' .. escapeLikePattern(q, true) .. '%"')
		or  ('_pageTitle = "' .. escapeSql(q) .. '"')
	local redirects = cargo.query('_pageData', '_pageNameOrRedirect=Target', {
		where   = '_pageNamespace = 0 AND _isRedirect = 1 AND ' .. titleClause,
		groupBy = '_pageNameOrRedirect',
		limit   = ALIAS_LIMIT,
	})
	local targets, seen = {}, {}
	for _, row in ipairs(redirects or {}) do
		local t = row.Target
		if t and t ~= '' and not seen[t] then
			seen[t] = true
			table.insert(targets, t)
		end
	end
	local candidates = {}
	for _, t in ipairs(targets) do table.insert(candidates, t) end
	if not seen[q] then table.insert(candidates, q) end

	-- _categories is a list field, and Cargo loses a table alias on one, so this
	-- is a second read rather than a self-join.
	local disambig = {}
	for _, row in ipairs(cargo.query('_pageData', '_pageTitle=Title', {
		where = '_pageNamespace = 0 AND _pageTitle IN (' .. cargoUtils.quoteList(candidates) .. ')'
		        .. ' AND _categories HOLDS "Disambiguations"',
		limit = ALIAS_LIMIT + 1,
	}) or {}) do
		if row.Title then disambig[row.Title] = true end
	end

	local out = { titles = {}, titleSet = {}, names = {} }
	local named = { [fold(q)] = true }
	for _, t in ipairs(candidates) do
		if disambig[t] then
			-- The page is generated from its own title, less the qualifier.
			local name = t:gsub('%s*%([Dd]isambiguation%)$', '')
			if not named[fold(name)] then
				named[fold(name)] = true
				table.insert(out.names, name)
			end
		elseif t ~= q then
			out.titleSet[t] = true
			table.insert(out.titles, t)
		end
	end
	hit = (#out.titles > 0 or #out.names > 0) and out or false
	aliasCache[q] = hit
	return hit or nil
end

--- `col` tested against one search term, on the exact-or-substring rule.
--- `negate` writes the NULL-safe miss: see buildCurrentMissExpr.
local function termClause(col, term, negate)
	if isSubstringQuery(term) then
		local like = '"%' .. escapeLikePattern(term, true) .. '%"'
		if negate then return '(' .. col .. ' IS NULL OR ' .. col .. ' NOT LIKE ' .. like .. ')' end
		return col .. ' LIKE ' .. like
	end
	local exact = '"' .. escapeSql(term) .. '"'
	if negate then return '(' .. col .. ' IS NULL OR ' .. col .. ' != ' .. exact .. ')' end
	return col .. ' = ' .. exact
end

--- Page titles from an auxiliary Cargo table whose column holds any of
--- `values`. A list filter carrying a `table` key lives outside the config's
--- mainTable -- one row per page, joined back by title -- so it can't be a
--- column predicate on the main query. Resolving it to a title set first is the
--- same two-step shape already used for past locations and park history, and it
--- avoids the LEFT OUTER JOIN phantom-row behaviour a real join would bring.
---
--- @param f table   List filter definition with `table` set.
--- @param values string[]
--- @return string[]
local function fetchAuxTitles(f, values, pairedClause)
	if #values == 0 then return {} end
	local col      = f.columns[1]
	local cacheKey = f.table .. '|' .. col .. '|' .. table.concat(values, '\1')
	                 .. '|' .. (pairedClause or '')
	if auxTitleCache[cacheKey] then return auxTitleCache[cacheKey] end

	local parts = {}
	for _, v in ipairs(values) do
		if f.emptyBucket and v:lower() == 'unknown' then
			-- The bucket the option list offers for a blank. Matched as the
			-- absence it is, never as a row spelled "unknown".
			table.insert(parts, '(' .. col .. ' IS NULL OR ' .. col .. ' = "")')
		elseif f.listField then
			-- HOLDS is the only operator Cargo accepts against a list field; '='
			-- is rejected outright.
			table.insert(parts, string.format('%s HOLDS "%s"', col, escapeSql(v)))
		else
			table.insert(parts, cargoUtils.buildValueMatchClause(col, v))
		end
	end

	local where = '(' .. table.concat(parts, ' OR ') .. ') AND _pageNamespace = 0'
	if pairedClause then
		-- ANDed inside the aux row, not at page level: two separate title sets
		-- intersected would ask whether the page has the product *somewhere* and
		-- the variant *somewhere*, which is a different -- and wrong -- question.
		where = where .. ' AND ' .. pairedClause
	end

	local rows = queryPaged(f.table, '_pageTitle', {
		where   = where,
		groupBy = '_pageTitle',
	}, '_pageTitle')
	local titles = {}
	for _, row in ipairs(rows) do
		table.insert(titles, row._pageTitle)
	end
	auxTitleCache[cacheKey] = titles
	return titles
end

--- Build the option list for an auxiliary-table list filter.
---
--- Counts are distinct *pages*, accumulated through a per-value page set rather
--- than by adding row counts. That is what makes duplicates harmless: a coaster
--- whose element list names the same element twice, or whose aux table holds
--- more than one row for the page, still counts once towards that option.
---
--- @param f table          List filter definition with `table` set.
--- @param mainTable string
--- @param whereClause string  The main-table WHERE with this filter's own arg removed.
--- @return table[]
local function auxListOptions(f, mainTable, whereClause, scopeClause)
	local col = f.columns[1]

	-- Restrict counts to the pages the *other* active filters allow -- and,
	-- crucially, to pages that exist in the main table at all. The aux table can
	-- hold rows for pages that have an ElementBox but no coaster infobox (a page
	-- whose infobox stores to a different table), and those pages can never
	-- appear in results, which query the main table. Counting them here is what
	-- made a facet read "Elevator (1)" yet return nothing when clicked. So this
	-- lookup runs unconditionally, not just when another filter is active: the
	-- main-table page set is itself the intersection the count needs.
	local allowed = {}
	local pageRows = queryPaged(mainTable, '_pageTitle', {
		where = whereClause, groupBy = '_pageTitle',
	}, '_pageTitle')
	for _, row in ipairs(pageRows) do
		allowed[row._pageTitle] = true
	end

	-- A Cargo list field is virtual: it only accepts the HOLDS family of
	-- operators, so it can't be guarded with IS NOT NULL / != "" and can't be
	-- grouped on. Select it and drop empties in Lua below instead. One row per
	-- page makes grouping by title alone sufficient.
	local valueWhere   = BASE_WHERE
	local valueGroupBy = '_pageTitle'
	if not f.listField then
		if not f.emptyBucket then
			valueWhere = valueWhere .. ' AND ' .. col .. ' IS NOT NULL AND ' .. col .. ' != ""'
		end
		valueGroupBy = '_pageTitle,' .. col
	end
	-- A scoped filter reads only part of the table: the variant level offers the
	-- variants of the ONE selected product, so the scope lands on the aux row
	-- rather than on the page, for the same reason its match does.
	if scopeClause then
		valueWhere = valueWhere .. ' AND ' .. scopeClause
	end

	local rows = queryPaged(f.table, '_pageTitle,' .. col .. '=AuxVal', {
		where   = valueWhere,
		groupBy = valueGroupBy,
	}, valueGroupBy)

	local map, labels, order, pagesByKey, targets = {}, {}, {}, {}, {}
	-- The vocabulary for labelling comes from every row, not just the allowed
	-- ones: this gather is unfiltered (the filtering happens in Lua below), so
	-- recording targets before the allowed test costs nothing and gives product
	-- labels the fixed input ambiguousShortNames needs.
	local blankPages = {}
	if resolvesLinks(f) then
		local raws = {}
		for _, row in ipairs(rows) do table.insert(raws, row.AuxVal) end
		learnLinks(raws)
		for _, row in ipairs(rows) do row.AuxVal = resolveLinks(row.AuxVal) end
	end
	for _, row in ipairs(rows) do
		if f.productValues then
			for _, v in ipairs(normaliseOptionValue(row.AuxVal, true)) do
				v = v:match('^%s*(.-)%s*$')
				if v ~= '' then targets[v:lower()] = v end
			end
		end
		if f.emptyBucket and allowed[row._pageTitle]
			and (row.AuxVal == nil or row.AuxVal == '') then
			blankPages[row._pageTitle] = true
		end
		if allowed[row._pageTitle] then
			local entries = f.listField
				and cargoUtils.splitList(row.AuxVal, f.listDelimiter)
				or { row.AuxVal }
			for _, entry in ipairs(entries) do
				-- A list field's members are canonical values (page titles),
				-- not free wikitext, so they are used verbatim as the option
				-- value. Running them through normaliseOptionValue would strip
				-- the parenthetical disambiguator and turn "Helix (element)"
				-- into a "helix" that HOLDS could never match. Only the display
				-- label drops the disambiguator.
				-- A product value is a wikilink whose target is the option: same
				-- treatment as a list member, reached a different way.
				local values = f.listField and { entry }
					or normaliseOptionValue(entry, f.productValues or f.verbatimValues)
				for _, v in ipairs(values) do
					v = v:match('^%s*(.-)%s*$')
					if v ~= '' then
						local key = v:lower()
						if not map[key] then
							local label = (f.listField or f.productValues)
								and (v:gsub('%s*%b()%s*$', '')) or v
							if label == '' then label = v end
							map[key]        = 0
							labels[key]     = ucfirst(label)
							targets[key]    = v
							pagesByKey[key] = {}
							table.insert(order, key)
						end
						pagesByKey[key][row._pageTitle] = true
					end
				end
			end
		end
	end

	for _, key in ipairs(order) do
		local count = 0
		for _ in pairs(pagesByKey[key]) do count = count + 1 end
		map[key] = count
	end

	local items = buildOptionsFromMap(map, labels, order)
	if f.productValues then
		local makers = productMakers(f.productTable)
		applyProductLabels(items, targets, ambiguousShortNames(targets, makers), makers)
	end
	sortOptions(items)
	if f.emptyBucket then
		local blankCount = 0
		for _ in pairs(blankPages) do blankCount = blankCount + 1 end
		if blankCount > 0 then
			-- 'Unknown' is the arg value every branch already understands; only
			-- the label moves, in applyVariantBuckets.
			table.insert(items, { value = 'Unknown', label = 'Unknown', count = blankCount })
		end
	end
	return items
end

--- Return all filter definitions of a given type.
---
--- A `product` block (§B) is three list filters presented as one control, so its
--- sub-filters are yielded here too: every consumer that walks the list filters
--- -- the where builder, the option counts, the SELECT list -- then treats them
--- as the ordinary list filters they are, and only the rendering knows they
--- belong together.
local function filtersOfType(cfg, filterType)
	local result = {}
	for _, f in ipairs(cfg.filters or {}) do
		if f.type == 'product' then expandProductFilter(f, cfg.mainTable) end
		if f.type == filterType then
			table.insert(result, f)
		end
		if filterType == 'list' and f.subFilters then
			for _, sub in ipairs(f.subFilters) do
				if sub.type == 'list' then table.insert(result, sub) end
			end
		end
	end
	return result
end

--- Derive the URL/arg key for a list filter.
local function listArgKey(f)
	return f.argKey or f.columns[1]:lower()
end

--- Derive the URL/arg key for a range filter.
local function rangeArgKey(f)
	return f.column:lower()
end

--- The column expression a range filter is bounded, bucketed and sorted on.
---
--- metricColumn, not column, wherever a number is compared: the display column
--- holds whatever unit the article was written in, the metric one is the only
--- comparable value. A date field is asked for its year -- the filter offers
--- years, not days.
local function rangeBoundExpr(f)
	local col = f.metricColumn or f.column
	return (f.fieldType == 'date') and ('YEAR(' .. col .. ')') or col
end

--- A date filter's years for each row, as Module:Scope reads them: `lo` the
--- earliest year the date can be, `hi` the latest, and the `guard` a row must
--- pass. A range takes a row only when the date certainly falls inside it, so
--- "1990s" is inside 1985-1999 and "c. 1995" and "1989 or earlier" are not.
--- nil for a number filter.
local function rangeYears(f, tableName)
	if f.fieldType ~= 'date' then return nil end
	return Scope.dateYears(tableName, f.metricColumn or f.column)
end

-- Widest a histogram is allowed to get. The sidebar draws one bar per bucket in
-- a column ~200px wide, so past about this many the bars stop being readable
-- before the data stops being interesting. MIN is not a floor on the bar count
-- -- a field spanning six years gets six bars -- only the point below which a
-- fractional bucket width is worth reaching for.
local MAX_HIST_BUCKETS = 32
local MIN_HIST_BUCKETS = 8

--- The narrowest "nice" width -- 1, 2 or 5 times a power of ten, from 10^exp up
--- -- that divides [min, max] into no more than MAX_HIST_BUCKETS buckets.
local function fitHistogramWidth(minVal, maxVal, lowestExp)
	for exp = lowestExp, 12 do
		for _, mult in ipairs({ 1, 2, 5 }) do
			local w = mult * (10 ^ exp)
			if (math.floor(maxVal / w) - math.floor(minVal / w) + 1) <= MAX_HIST_BUCKETS then
				return w
			end
		end
	end
	return nil
end

--- Choose a bucket width for a histogram over [min, max].
---
--- Nice widths, because buckets are cut at multiples of the width, so their
--- edges are round numbers a reader can name ("50-60 m") rather than the
--- arbitrary slices span/N would give. Narrowest that fits, because the bars ARE
--- the shape of the distribution and fewer of them is less shape.
---
--- Whole numbers first, always. Narrowest-that-fits alone put inversions -- 0
--- to 14, which is 15 perfectly good bars at width 1 -- into half-inversion
--- buckets, every other one empty by construction. `integral`, measured off the
--- column, refuses a fractional width outright; for a column not measured, a
--- width below 1 is still only reached for when whole numbers leave fewer bars
--- than MIN_HIST_BUCKETS, which is the signal that the values really are
--- fractional.
---
--- @param minVal number
--- @param maxVal number
--- @param integral boolean|nil
--- @return number|nil width, nil when there is no span to divide
local function histogramWidth(minVal, maxVal, integral)
	if not minVal or not maxVal or maxVal <= minVal then return nil end
	local w = fitHistogramWidth(minVal, maxVal, 0)
	if w and not integral then
		local bars = math.floor(maxVal / w) - math.floor(minVal / w) + 1
		if bars < MIN_HIST_BUCKETS then
			w = fitHistogramWidth(minVal, maxVal, -3) or w
		end
	end
	return w
end

--- Format a number for interpolation into SQL, without Lua's trailing ".0".
local function sqlNum(n)
	return string.format('%.10g', n)
end

--- Bucket edges for a `scale = 'log'` histogram: 1, 2 and 5 times each power of
--- ten, so the edges are still numbers a reader can name, with the column's own
--- bounds as the outer two.
---
--- Cargo refuses LOG10(), so there is no bucket index to compute in SQL; the
--- edges are cut here and each bucket is counted as a range.
---
--- Everything below a thousandth of the maximum shares the first bucket: zero
--- has no logarithm, and at a ten-thousandth a 0-200 m column grew 5 cm
--- buckets. Under two decades a log axis shows nothing a linear one does not,
--- so nil, and the filter falls back to linear buckets.
---
--- @return number[]|nil  ascending; first is minVal, last is maxVal
local function logHistogramEdges(minVal, maxVal)
	if not minVal or not maxVal or maxVal <= 0 or maxVal <= minVal then return nil end
	local lo = math.max(minVal, maxVal / 1e3)
	if maxVal / lo < 100 then return nil end

	local edges = { minVal }
	-- math.log takes no base in Lua 5.1.
	local exp = math.floor(math.log(lo) / math.log(10))
	while 10 ^ exp < maxVal do
		for _, mult in ipairs({ 1, 2, 5 }) do
			-- Through sqlNum, so 10^-1 arrives as 0.1 rather than its float noise.
			local e = tonumber(sqlNum(mult * 10 ^ exp))
			if e > lo and e < maxVal then table.insert(edges, e) end
		end
		exp = exp + 1
	end
	table.insert(edges, maxVal)

	if #edges - 1 > MAX_HIST_BUCKETS then return nil end
	return edges
end

--- Build the SELECT field string for the main query from config.
local function buildSelectFields(cfg)
	local fields = { '_pageTitle', 'Name', 'Country', 'State', 'Status' }

	if cfg.sortKeyField and cfg.sortKeyField ~= '' then
		table.insert(fields, cfg.sortKeyField)
	end

	if cfg.image and cfg.image ~= false and cfg.image.column then
		table.insert(fields, cfg.image.column)
	end

	if cfg.subtitle and cfg.subtitle[1] then
		for _, col in ipairs(cfg.subtitle) do
			if col ~= 'Country' and col ~= 'State' and col ~= 'Name' then
				table.insert(fields, col)
			end
		end
	end

	if cfg.subtitle and cfg.subtitle.strategy == 'attraction_location' then
		local s = cfg.subtitle
		local parkField, ownerField, locationField
		if s.parkField == nil     then parkField     = 'Park'     else parkField     = s.parkField     end
		if s.ownerField == nil    then ownerField    = 'Owner'    else ownerField    = s.ownerField    end
		if s.locationField == nil then locationField = 'Location' else locationField = s.locationField end
		if parkField     then table.insert(fields, parkField)     end
		if ownerField    then table.insert(fields, ownerField)    end
		if locationField then table.insert(fields, locationField) end
	end

	if cfg.storedUnit and type(cfg.storedUnit) == 'table' and cfg.storedUnit.column then
		table.insert(fields, cfg.storedUnit.column)
	end

	-- Every column the free-text search matches in SQL is also re-checked per row
	-- back in p._query, to tell a hit on the attraction AS IT STANDS from one on a
	-- past spell (the "Relocated" tag and the "Formerly:" line both hang off that).
	-- A search column missing from the SELECT reads as nil there, so a row that
	-- matched on it would be reported as a former-location match — selecting them
	-- here keeps the config's `columns` list self-sufficient.
	for _, f in ipairs(filtersOfType(cfg, 'search')) do
		for _, col in ipairs(f.columns or {}) do
			table.insert(fields, col)
		end
	end

	for _, f in ipairs(filtersOfType(cfg, 'list')) do
		-- Auxiliary-table filters have no column on the main table to select.
		if f.pill and not f.table then
			for _, col in ipairs(f.columns or {}) do
				table.insert(fields, col)
			end
		end
	end

	for _, f in ipairs(filtersOfType(cfg, 'range')) do
		if f.fieldType == 'date' then
			table.insert(fields, 'YEAR(' .. f.column .. ')=' .. f.column .. 'Year')
			-- The date as written, for the uncertain ones with no year.
			if Scope.dateBounds(cfg.mainTable or '', f.column) then
				table.insert(fields, f.column .. '_EDTF')
			end
		else
			table.insert(fields, f.column)
		end
		if f.metricColumn then
			table.insert(fields, f.metricColumn)
		end
	end

	local seen = {}
	local deduped = {}
	for _, v in ipairs(fields) do
		if not seen[v] then
			seen[v] = true
			table.insert(deduped, v)
		end
	end

	return table.concat(deduped, ',')
end

--- Build the sort map: sort key → SQL ORDER BY expression.
local function buildSortMap(cfg)
	local sortKeyField = cfg.sortKeyField or 'Name'
	local map = { name = sortKeyField .. ', Name' }
	for _, f in ipairs(filtersOfType(cfg, 'range')) do
		if f.sort then
			map[rangeArgKey(f)] = f.metricColumn or f.column
		end
	end
	return map
end

--- The scope a free-text search runs at: does a hit on what the attraction USED
--- to be count as a hit?
---
--- 'both' (the default) is the behaviour the search has always had. 'current'
--- drops the past-spell and past-name title sets, so nothing that has moved on
--- or been renamed comes back. 'formerly' keeps only the rows that could not
--- have been found any other way.
local function searchScope(args)
	local v = args and args.q_scope
	if v == 'current' or v == 'formerly' then return v end
	return 'both'
end

--- The columns a free-text query is tested against on the main table, i.e. what
--- the attraction is called and where it stands NOW.
---
--- Name and Park alone were not enough for a travelling attraction: two rides
--- can share a name and a showman, with only the title's qualifier telling them
--- apart. And a ride under the newer convention keeps its showman in Owner
--- with Park empty, so his name found the rides he used to run but not the ones
--- he runs today. Both are now searchable.
local function searchColumns(cfg)
	for _, f in ipairs((cfg and cfg.filters) or {}) do
		if f.type == 'search' then return f.columns or { 'Name', 'Park' } end
	end
	return { 'Name', 'Park' }
end

--- The predicate that says the query matches the row AS IT IS: the search
--- columns, against the query and any disambiguation name searchAliases found,
--- plus the articles matching redirects point at.
---
--- One expression, three callers — the WHERE that admits current hits, the
--- ORDER BY that ranks them above the ones only a past spell explains, and (via
--- buildCurrentMissExpr) the WHERE that keeps only those past-only hits. They
--- have to ask the same question or the ranking sorts by something other than
--- what the row was admitted for.
local function buildCurrentMatchExpr(q, cfg)
	if not q or q == '' then return nil end
	local aliases = searchAliases(q)
	local terms   = { q }
	for _, name in ipairs(aliases and aliases.names or {}) do table.insert(terms, name) end
	local parts   = {}
	for _, term in ipairs(terms) do
		for _, col in ipairs(searchColumns(cfg)) do
			table.insert(parts, termClause(col, term))
		end
	end
	if aliases and #aliases.titles > 0 then
		table.insert(parts, '_pageTitle IN (' .. cargoUtils.quoteList(aliases.titles) .. ')')
	end
	return '(' .. table.concat(parts, ' OR ') .. ')'
end

--- The negation of buildCurrentMatchExpr, written out rather than wrapped in
--- NOT: `NOT (Name LIKE ...)` is NULL, not true, on a row whose Name is NULL,
--- so a bare NOT would silently drop exactly the sparse rows a past-only search
--- exists to surface. Each column carries its own IS NULL arm instead.
local function buildCurrentMissExpr(q, cfg)
	if not q or q == '' then return nil end
	local aliases = searchAliases(q)
	local terms   = { q }
	for _, name in ipairs(aliases and aliases.names or {}) do table.insert(terms, name) end
	local parts   = {}
	for _, term in ipairs(terms) do
		for _, col in ipairs(searchColumns(cfg)) do
			table.insert(parts, termClause(col, term, true))
		end
	end
	if aliases and #aliases.titles > 0 then
		table.insert(parts, '_pageTitle NOT IN (' .. cargoUtils.quoteList(aliases.titles) .. ')')
	end
	return '(' .. table.concat(parts, ' AND ') .. ')'
end

--- The leading ORDER BY terms that rank a free-text hit by how well it answers
--- what was typed, best first. Returns nil when there is nothing to rank by.
---
--- A '%q%' match is a substring match, so the alphabet alone buries the obvious
--- answer: 60 rides contain "twist", and A–Z puts the ones actually called Twist
--- on the third page.
---
--- Ranked in SQL, not Lua, because the browser pages in SQL — reordering a page
--- of 25 rows the database already chose would only shuffle an arbitrary slice.
--- MySQL yields 1/0 for a comparison, so `DESC` puts matches first, and the same
--- accent-insensitive collation as the WHERE makes ranking agree with matching.
---
--- Name and _pageTitle only: ranking on Park or Owner too would let a busy
--- park's name outrank the attraction actually asked for.
---
--- Above all four sits "does this still match at all". A search reaches past
--- names and past locations, and those hits tied with the rest on every term
--- here, so the alphabet decided the top of the page: "flamingo land" opened on
--- four rides that had LEFT Flamingo Land, ahead of the fourteen standing in it.
--- A row admitted only through a past spell answers "used to be", which is never
--- the better answer to "what is this called and where is it".
local function buildRelevanceOrder(q, cfg)
	if not q or q == '' then return nil end
	local exact  = escapeSql(q)
	local prefix = escapeLikePattern(q, true) .. '%'
	local terms  = {}
	local currentExpr = cfg and buildCurrentMatchExpr(q, cfg) or nil
	if currentExpr then
		table.insert(terms, currentExpr .. ' DESC')  -- still true of the ride today
	end
	table.insert(terms, '(_pageTitle = "' .. exact .. '") DESC')   -- the exact page asked for
	table.insert(terms, '(Name = "' .. exact .. '") DESC')         -- the exact name asked for
	table.insert(terms, '(Name LIKE "' .. prefix .. '") DESC')     -- name starts with it
	table.insert(terms, '(_pageTitle LIKE "' .. prefix .. '") DESC') -- title starts with it
	return table.concat(terms, ', ')
end

--- Resolve the unit suffix for a range field given the row's stored unit.
local function getUnitSuffix(f, storedUnits)
	local us = f.unitSuffix
	if not us then return nil end
	if type(us) == 'string' then return us end
	if storedUnits == 'imperial' then return us.imperial end
	return us.metric
end

--- Determine the stored unit for a row from the config and the row data.
local function getStoredUnits(cfg, row)
	if not cfg.storedUnit then return 'metric' end
	if type(cfg.storedUnit) == 'string' then return cfg.storedUnit end
	local col = cfg.storedUnit.column
	local val = row[col]
	if val == cfg.storedUnit.imperialValue then return 'imperial' end
	return 'metric'
end

-- ---------------------------------------------------------------------------
-- Past location / history queries
-- ---------------------------------------------------------------------------

--- Page titles whose PAST spells match the free-text query.
---
--- Owner is matched alongside Name and Park because a spell records its
--- showman there, and for a travelling ride that is often the ONLY thing on the
--- row: a stint with a Park empty and an Owner set is unreachable by any
--- park query, so "who ran this ride, and when" was searchable for the parks it
--- stood at and nowhere else. formatPastLocation names the owner so a hit
--- reached this way says why.
local function fetchPastLocationMatches(q, cfg)
	if not q or q == '' then return nil end
	if not cfg.pastLocations then return nil end
	local where
	if isSubstringQuery(q) then
		local safe = escapeLikePattern(q, true)
		where = string.format(
			'(Name LIKE "%%%s%%" OR Park LIKE "%%%s%%" OR Owner LIKE "%%%s%%")' ..
			' AND _pageNamespace = 0',
			safe, safe, safe
		)
	else
		-- Exact, for the same reason buildWhere is: this is the widest read the
		-- search issues, and a one-character `%a%` against it is pure cost.
		local exact = escapeSql(q)
		where = string.format(
			'(Name = "%s" OR Park = "%s" OR Owner = "%s") AND _pageNamespace = 0',
			exact, exact, exact
		)
	end
	local rows = queryPaged(
		'Roller_Coaster_Past_Locations',
		'_pageTitle',
		{
			where   = where,
			groupBy = '_pageTitle',
		},
		'_pageTitle'
	)
	if #rows == 0 then return nil end
	local titles = {}
	for _, row in ipairs(rows) do
		table.insert(titles, row._pageTitle)
	end
	return cargoUtils.quoteList(titles)
end

local function fetchPastLocations(pageTitles)
	if #pageTitles == 0 then return {} end
	local fields = '_pageTitle,Name,Park,Owner,State,Country,YEAR(Opened)=Opened,YEAR(Closed)=Closed,Ordering'
	-- The dates as written, so "1989 or earlier" still gives the spell its years.
	local bounded = Scope.dateBounds('Roller_Coaster_Past_Locations', 'Opened')
	if bounded then fields = fields .. ',Opened_EDTF,Closed_EDTF' end
	local rows = queryPaged(
		'Roller_Coaster_Past_Locations',
		fields,
		{
			where   = '_pageTitle IN (' .. cargoUtils.quoteList(pageTitles) .. ') AND _pageNamespace = 0',
			groupBy = '_pageTitle,Ordering',
		},
		'Ordering ASC, _pageTitle'
	)
	local byTitle = {}
	for _, row in ipairs(rows) do
		local pt = row._pageTitle
		if not byTitle[pt] then byTitle[pt] = {} end
		table.insert(byTitle[pt], {
			-- Pairs with History.LocationOrdering on the same page.
			ordering = tonumber(row.Ordering),
			name     = row.Name     ~= '' and row.Name     or nil,
			park     = row.Park     ~= '' and row.Park     or nil,
			owner    = row.Owner    ~= '' and row.Owner    or nil,
			state    = row.State    ~= '' and row.State    or nil,
			country = row.Country ~= '' and row.Country or nil,
			opened  = row.Opened  ~= '' and row.Opened  or nil,
			closed  = row.Closed  ~= '' and row.Closed  or nil,
			openedEdtf = row.Opened_EDTF ~= '' and row.Opened_EDTF or nil,
			closedEdtf = row.Closed_EDTF ~= '' and row.Closed_EDTF or nil,
		})
	end
	return byTitle
end

--- Former spells (names, owners, operators) for a set of pages.
---
--- `Position > 1` is what makes them *former*: Position 1 is the current spell,
--- the one already on the main table. See Module:Infobox/common.getHistoryData.
---
--- `byLocation` is set for the attraction browsers, where a History row belongs
--- to one of the page's locations: LocationOrdering 0 is the current park,
--- 1..N match Roller_Coaster_Past_Locations.Ordering. It does three things —
--- reads the column, adds it to the groupBy (without it two locations' spells
--- collapse into one on a shared Type+Position), and scopes the read to rows
--- that carry it, which is also the discriminator that keeps park rows out.
local function fetchParkHistory(pageTitles, tableName, byLocation)
	if #pageTitles == 0 then return {} end
	tableName = tableName or 'History'
	local fields  = '_pageTitle,Type,Name,YEAR(Start)=Start,YEAR(End)=End,Position'
	local groupBy = '_pageTitle,Type,Position'
	local where   = '_pageTitle IN (' .. cargoUtils.quoteList(pageTitles) .. ') AND _pageNamespace = 0 AND Position > 1'
	if byLocation then
		fields  = fields  .. ',LocationOrdering'
		groupBy = groupBy .. ',LocationOrdering'
		where   = where   .. ' AND LocationOrdering >= 0'
	end
	local rows = queryPaged(
		tableName,
		fields,
		{ where = where, groupBy = groupBy },
		'Position ASC, _pageTitle, Type'
	)
	local byTitle = {}
	for _, row in ipairs(rows) do
		local pt = row._pageTitle
		if not byTitle[pt] then byTitle[pt] = {} end
		table.insert(byTitle[pt], {
			historyType = row.Type,
			name        = row.Name   ~= '' and row.Name   or nil,
			start       = row.Start  ~= '' and row.Start  or nil,
			finish      = row['End'] ~= '' and row['End'] or nil,
			-- nil on a park page, where the column is meaningless.
			locationOrdering = byLocation and tonumber(row.LocationOrdering) or nil,
		})
	end
	return byTitle
end

--- The page titles in a result set that have no Image= of their own — the rows
--- whose thumbnail has to come from the Images table, if it comes at all.
local function missingImageTitles(rows, cfg)
	local missing = {}
	if not (cfg.image and cfg.image ~= false and cfg.image.column) then return missing end
	for _, row in ipairs(rows) do
		local imgVal = row[cfg.image.column]
		if (imgVal == nil or imgVal == '') and row._pageTitle and row._pageTitle ~= '' then
			table.insert(missing, row._pageTitle)
		end
	end
	return missing
end

--- The thumbnail for one result row, in precedence order: the article's own
--- Image=, then the lead photo documented in the Images table, then the
--- placeholder. Returns the image and whether it is that placeholder — the
--- gadget styles a real photo and a stand-in differently, so a derived photo
--- must not be mistaken for one.
local function resolveRowImage(row, cfg, leadByTitle)
	if not (cfg.image and cfg.image ~= false and cfg.image.column) then return nil, false end

	local imgVal = row[cfg.image.column]
	if imgVal and imgVal ~= '' then return imgVal, false end

	local lead = (leadByTitle or {})[row._pageTitle]
	if lead and lead ~= '' then return lead, false end

	if cfg.image.fallback then return cfg.image.fallback, true end
	return nil, false
end

--- Documented photos for the rows that carry no Image= of their own, keyed by
--- page title.
---
--- The article's own image always wins; this only fills the gap, which is the
--- common case. Module:ImageGallery owns the choice of WHICH photo, so a row
--- thumbnail, the article's infobox and the main page's featured card cannot
--- disagree about the lead photo of a ride.
---
--- One batched call for the whole page of results. Wrapped in pcall like the
--- enrichers: a thumbnail is decoration, and a Cargo failure must not take the
--- browser down with it.
local function fetchLeadImages(rows, cfg)
	local missing = missingImageTitles(rows, cfg)
	if #missing == 0 then return {} end

	local ok, imageGallery = pcall(require, 'Module:ImageGallery')
	if not ok then return {} end
	-- 'park' asks for photos OF the park rather than photos filed under it.
	local ok2, leads = pcall(imageGallery.leadFilesFor, missing,
		{ kind = cfg.image.subject or 'attraction' })
	if not ok2 or type(leads) ~= 'table' then return {} end
	return leads
end

--- What a photo added from this row's empty card depicts, in the shape the
--- image wizard's in-place dialog takes: { page, label, subject }. The same
--- subject Module:ImageGallery's gap chips build, filed at the place
--- Module:Travelling says the attraction is now.
---
--- nil when the table is not one the wizard knows, or when the row was read
--- without its location fields (only the attraction_location subtitle reads
--- them), since a subject without its park would file the photo as unplaced.
local function uploadFor(row, cfg, name)
	local page = row._pageTitle
	if not page or page == '' then return nil end
	if cfg.image and cfg.image.subject == 'park' then
		return { page = page, label = name,
			subject = { type = 'park', park = { page = page, name = name } } }
	end

	local ok, imageGallery = pcall(require, 'Module:ImageGallery')
	local kind = ok and imageGallery.uploadKindFor and imageGallery.uploadKindFor(cfg.mainTable)
	local s = cfg.subtitle
	if not kind or not s or s.strategy ~= 'attraction_location' then return nil end

	local parkField, ownerField, locationField = s.parkField, s.ownerField, s.locationField
	if parkField == nil then parkField = 'Park' end
	if ownerField == nil then ownerField = 'Owner' end
	if locationField == nil then locationField = 'Location' end
	local park, operator = Travelling.spell(
		parkField and row[parkField] or nil,
		ownerField and row[ownerField] or nil,
		locationField and row[locationField] or nil)
	return {
		page    = page,
		label   = name,
		subject = {
			type     = kind,
			rides    = { { page = page, name = name } },
			park     = park and { page = park, name = park } or nil,
			-- "No park" is the answer for a travelling or standalone ride, not a gap.
			parkNone = park == nil,
			operator = operator,
		},
	}
end

local defunctStatuses = { defunct = true, unknown = true, cancelled = true }
local function isDefunctStatus(status)
	if not status or status == '' then return true end
	return defunctStatuses[status:lower()] == true
end

--- A past location's years, " (1989 or earlier – 1997)", from the dates as
--- written where the stint has them. Nothing without a start, as for a spell.
local function formatStintRange(loc)
	local from = loc.openedEdtf or (loc.opened and tostring(loc.opened))
	if not (from and FuzzyDate.format(from, { year = true })) then return '' end
	local to = loc.closedEdtf or (loc.closed and tostring(loc.closed))
	return ' (' .. FuzzyDate.span(from, to) .. ')'
end

local function formatDateRange(startYear, endYear)
	if startYear and endYear then
		return ' (' .. startYear .. '–' .. endYear .. ')'
	elseif startYear then
		return ' (' .. startYear .. '–' .. ')'
	end
	return ''
end

--- One past spell as a single phrase: where it stood, who ran it, and when.
---
--- The showman is named whenever the spell records one. A spell with no Park at
--- all used to render as its bare country ("UK (2010–2012)"), which says almost
--- nothing, and a spell that has both is now reachable by an owner search, so
--- it has to show what it matched on.
--- `names` is the chain of names the attraction carried at this location,
--- oldest first, already filtered down to those worth saying. It is appended
--- rather than woven in so the sentence reads the same with or without it, and
--- so a spell with no park ("Bob Smith, UK") still parses: "…, UK, as Wild
--- Izzy". Dates are left off the names — the spell's own range already bounds
--- them, and three date ranges in one clause is unreadable.
local function formatPastLocation(loc, names)
	local parts = {}
	local park     = loc.park     and stripLinks(loc.park)     or nil
	local owner    = loc.owner    and stripLinks(loc.owner)    or nil
	if park and owner then
		table.insert(parts, park .. ' with ' .. owner)
	elseif park or owner then
		table.insert(parts, park or owner)
	end
	if loc.state then table.insert(parts, loc.state)             end
	if loc.country then table.insert(parts, loc.country)         end
	local label = table.concat(parts, ', ')
	local out   = label .. formatStintRange(loc)
	if names and #names > 0 then
		out = out .. ' as ' .. table.concat(names, ', then ')
	end
	return out
end

local function formatHistoryEntry(entry)
	local typeLabel = ({ name = 'named', owner = 'owned by', operator = 'operated by' })[entry.historyType]
		or entry.historyType
	local name = stripLinks(entry.name) or '?'
	return typeLabel .. ' ' .. name .. formatDateRange(entry.start, entry.finish)
end

local function fetchCountryData(countries, locationFilter, cfg)
	if #countries == 0 then return nil, {}, nil end

	-- countries is splitArg output, so it is already sanitised; quoteList only
	-- escapes.
	local inList = cargoUtils.quoteList(countries)

	if not cfg.pastLocations then
		return 'Country IN (' .. inList .. ')', {}, inList
	end

	local pastRows = queryPaged(
		'Roller_Coaster_Past_Locations',
		'_pageTitle',
		{
			where   = 'Country IN (' .. inList .. ') AND _pageNamespace = 0',
			groupBy = '_pageTitle',
		},
		'_pageTitle'
	)

	local pastTitleSet = {}
	local pastTitles = {}
	for _, row in ipairs(pastRows) do
		pastTitleSet[row._pageTitle] = true
		table.insert(pastTitles, row._pageTitle)
	end
	local pastList = #pastTitles > 0 and cargoUtils.quoteList(pastTitles) or nil

	locationFilter = locationFilter or 'both'
	local countryClause
	if locationFilter == 'current' then
		countryClause = 'Country IN (' .. inList .. ')'
	elseif locationFilter == 'formerly' then
		countryClause = pastList
			and '(_pageTitle IN (' .. pastList .. ') AND Country NOT IN (' .. inList .. '))'
			or '1=0'
	else
		countryClause = pastList
			and '(Country IN (' .. inList .. ') OR _pageTitle IN (' .. pastList .. '))'
			or 'Country IN (' .. inList .. ')'
	end

	return countryClause, pastTitleSet, inList
end

-- ---------------------------------------------------------------------------
-- WHERE clause builder
-- ---------------------------------------------------------------------------

local function buildWhere(args, cfg, pastTitleList, countryClause)
	local clauses = { BASE_WHERE }

	local statusFilter = nil
	for _, f in ipairs(cfg.filters or {}) do
		if f.type == 'status' then statusFilter = f; break end
	end
	local statusCol = statusFilter and (statusFilter.column or 'Status') or 'Status'
	local statuses = splitArg(args.status)
	if #statuses > 0 then
		local parts = {}
		for _, s in ipairs(statuses) do
			table.insert(parts, cargoUtils.buildValueMatchClause(statusCol, s:lower()))
		end
		table.insert(clauses, '(' .. table.concat(parts, ' OR ') .. ')')
	end

	if countryClause then
		table.insert(clauses, countryClause)
	end

	local stateFilter = splitArg(args.state)
	if #stateFilter > 0 then
		local parts = {}
		for _, s in ipairs(stateFilter) do
			table.insert(parts, 'State = "' .. escapeSql(s) .. '"')
		end
		table.insert(clauses, '(' .. table.concat(parts, ' OR ') .. ')')
	end

	-- Module:Travelling's rule rather than a column. Set by the `travelling`
	-- filter's tick or a country page's "all travelling rides" link, which works
	-- whether or not the config shows the control. A table that cannot express
	-- the rule matches nothing rather than everything.
	if args.travelling and args.travelling ~= '' and args.travelling ~= '0' then
		table.insert(clauses, Travelling.clause(cfg.mainTable) or '1=0')
	end

	-- Has it ever stood anywhere else. From the Moved control, or a year page's
	-- "new" / "moved" links, whether or not the config shows the control.
	local moved = movedClause(args.moved, cfg)
	if moved then table.insert(clauses, moved) end

	-- Whether the list shows a photo for it. From the Photo control, whether
	-- or not the config shows it.
	local photo = photoClause(args.photo, cfg)
	if photo then table.insert(clauses, photo) end

	for _, f in ipairs(filtersOfType(cfg, 'list')) do
		local argKey = listArgKey(f)
		local values = splitArg(args[argKey])
		-- An option counts the rows citing its page through a redirect too
		-- (resolveLinks), so selecting it has to match them.
		if #values > 0 and resolvesLinks(f) then
			values = withRedirects(values, not f.productValues)
		end
		if #values > 0 then
			if f.table then
				local pairedClause = nil
				if f.pairWith then
					-- The pairing product is a full title, like the product level.
					local pairValues = withRedirects(splitArg(args[f.pairWith]), false)
					if #pairValues > 0 then
						local pairParts = {}
						for _, pv in ipairs(pairValues) do
							table.insert(pairParts,
								cargoUtils.buildValueMatchClause(f.pairColumn, pv))
						end
						pairedClause = '(' .. table.concat(pairParts, ' OR ') .. ')'
					end
				end
				local titles = fetchAuxTitles(f, values, pairedClause)
				if #titles == 0 then
					table.insert(clauses, '1=0')
				else
					table.insert(clauses, '_pageTitle IN (' .. cargoUtils.quoteList(titles) .. ')')
				end
			elseif f.listField then
				-- A main-table Cargo list field is virtual: HOLDS and its three
				-- siblings are the only operators it accepts, so none of the
				-- wikilink alternatives buildValueAlternatives builds -- nor the
				-- IS NULL / = "" pair the plain branch uses for Unknown -- can be
				-- spoken here. Its members are canonical values, so HOLDS matches
				-- them exactly and no alternatives are wanted.
				--
				-- "holds nothing at all" is expressible after all:
				-- `HOLDS NOT LIKE "%"` partitions the table against
				-- `HOLDS LIKE "%"` exactly (verified live on Images.Attraction,
				-- 2026-08-20: 23,138 + 3,667 = 26,805 rows). That keeps the
				-- Unknown bucket inline, with no page-set subtraction.
				local col   = f.columns[1]
				local parts = {}
				for _, v in ipairs(values) do
					-- Case-insensitive because the gadget lower-cases list values
					-- when it reads them back out of the URL, so a shared link
					-- carries "unknown" where the click carried "Unknown".
					if v:lower() == 'unknown' then
						table.insert(parts, col .. ' HOLDS NOT LIKE "%"')
					else
						table.insert(parts, string.format('%s HOLDS "%s"', col, escapeSql(v)))
					end
				end
				table.insert(clauses, '(' .. table.concat(parts, ' OR ') .. ')')
			elseif f.nullMeansValue then
				local nullVal = tostring(f.nullMeansValue)
				local col     = f.columns[1]
				local parts   = {}
				local hasNull = false
				for _, v in ipairs(values) do
					if tostring(v) == nullVal then
						hasNull = true
					else
						local exact = escapeSql(v)
						local liked = escapeLikePattern(v)
						table.insert(parts, string.format(
							'(%s = "%s" OR %s LIKE "%%[[%s]]%%" OR %s LIKE "%%[[%s|%%" OR %s LIKE "%%|%s]]%%")',
							col, exact, col, liked, col, liked, col, liked
						))
					end
				end
				if hasNull then
					table.insert(parts,
						'(' .. col .. ' IS NULL OR ' .. col .. ' = "" OR ' .. col .. ' = "' .. escapeSql(nullVal) .. '")'
					)
				end
				table.insert(clauses, '(' .. table.concat(parts, ' OR ') .. ')')
			elseif #f.columns > 1 then
				local hmode              = historyFilterMode(args, f)
				local htypes             = historyTypes(f)
				local combined           = {}
				local formerStatusClause = buildFormerStatusClause(f)
				local notFormerStatus    = formerStatusClause and ('NOT ' .. formerStatusClause) or nil
				local colMatchClause     = buildColMatchClause(f.columns, values)

				if hmode == 'both' or hmode == 'current' then
					local colClause = colMatchClause or ''
					if colMatchClause and notFormerStatus then
						colClause = colMatchClause .. ' AND ' .. notFormerStatus
					end
					if colClause ~= '' then
						table.insert(combined, colClause)
					end
				end

				if (hmode == 'both' or hmode == 'formerly') and formerStatusClause and colMatchClause then
					table.insert(combined, colMatchClause .. ' AND ' .. formerStatusClause)
				end

				if (hmode == 'both' or hmode == 'formerly') and #htypes > 0 and cfg.historyTable then
					local histTitles = buildHistoryInList(values, htypes, cfg.historyTable)
					if #histTitles > 0 then
						local histInClause = '_pageTitle IN (' .. cargoUtils.quoteList(histTitles) .. ')'
						if colMatchClause and formerStatusClause then
							histInClause = histInClause .. ' AND (NOT (' .. colMatchClause .. ') OR ' .. formerStatusClause .. ')'
						end
						table.insert(combined, histInClause)
					end
				end

				if #combined > 0 then
					table.insert(clauses, '(' .. table.concat(combined, ' OR ') .. ')')
				elseif hmode == 'formerly' then
					table.insert(clauses, '1=0')
				end
			else
				local col                = f.columns[1]
				local parts              = {}
				local formerStatusClause = buildFormerStatusClause(f)
				local notFormerStatus    = formerStatusClause and ('NOT ' .. formerStatusClause) or nil
				local unpairedList
				local unpaired = unpairedFor(f, cfg.mainTable)
				if unpaired and next(unpaired) ~= nil then
					local list = {}
					for t in pairs(unpaired) do table.insert(list, t) end
					table.sort(list)
					unpairedList = cargoUtils.quoteList(list)
				end
				for _, v in ipairs(values) do
					-- Case-insensitive: the gadget lower-cases list values when it
					-- reads them back out of the URL, so a shared link carries
					-- "unknown" where the click that built it carried "Unknown".
					-- Matched case-sensitively, the bucket silently returned
					-- nothing for every shared link that used it.
					if v:lower() == 'unknown' and unpairedList then
						-- A variant that can't be paired is Unknown too.
						table.insert(parts, '(' .. col .. ' HOLDS NOT LIKE "%" OR _pageTitle IN ('
							.. unpairedList .. '))')
					elseif v:lower() == 'unknown' and f.productList then
						-- "holds nothing", as the listField branch spells it.
						table.insert(parts, col .. ' HOLDS NOT LIKE "%"')
					elseif unpairedList then
						table.insert(parts, '(' .. buildValueAlternatives(col, v, f.productValues, f.productList)
							.. ' AND _pageTitle NOT IN (' .. unpairedList .. '))')
					elseif v:lower() == 'unknown' then
						table.insert(parts,
							'(' .. col .. ' IS NULL OR ' .. col .. ' = ""' ..
							' OR LOWER(' .. col .. ') = "unknown"' ..
							' OR ' .. col .. ' LIKE "%\'\' unknown\'\' %"' ..
							')'
						)
					else
						table.insert(parts, buildValueAlternatives(col, v, f.productValues, f.productList))
					end
				end
				local htypes = historyTypes(f)
				local hmode  = historyFilterMode(args, f)
				if hmode == 'formerly' then parts = {} end
				if hmode ~= 'formerly' and notFormerStatus and #parts > 0 then
					parts = { '(' .. table.concat(parts, ' OR ') .. ') AND ' .. notFormerStatus }
				end
				if (hmode == 'both' or hmode == 'formerly') and formerStatusClause then
					local fsParts = {}
					for _, v in ipairs(values) do
						if v:lower() ~= 'unknown' then
							table.insert(fsParts, buildValueAlternatives(col, v, f.productValues, f.productList))
						end
					end
					if #fsParts > 0 then
						table.insert(parts, '(' .. table.concat(fsParts, ' OR ') .. ') AND ' .. formerStatusClause)
					end
				end
				if (hmode == 'both' or hmode == 'formerly') and #htypes > 0 and cfg.historyTable then
					local histTitles = buildHistoryInList(values, htypes, cfg.historyTable)
					if #histTitles > 0 then
						local histInClause = '_pageTitle IN (' .. cargoUtils.quoteList(histTitles) .. ')'
						local colMatchForExcl = buildColMatchClause({col}, (function()
							local nv = {}
							for _, v in ipairs(values) do
								if v:lower() ~= 'unknown' then table.insert(nv, v) end
							end
							return nv
						end)())
						if colMatchForExcl and formerStatusClause then
							histInClause = histInClause .. ' AND (NOT (' .. colMatchForExcl .. ') OR ' .. formerStatusClause .. ')'
						end
						table.insert(parts, histInClause)
					end
				end
				if #parts > 0 then
					table.insert(clauses, '(' .. table.concat(parts, ' OR ') .. ')')
				elseif hmode == 'formerly' then
					table.insert(clauses, '1=0')
				end
			end
		end
	end

	for _, f in ipairs(filtersOfType(cfg, 'range')) do
		local argKey   = rangeArgKey(f)
		local whereCol = f.metricColumn or f.column
		local years    = rangeYears(f, cfg.mainTable or '')
		local minVal  = tonumber(args[argKey .. '_min'])
		local maxVal  = tonumber(args[argKey .. '_max'])
		if years then
			if minVal ~= nil or maxVal ~= nil then table.insert(clauses, years.guard) end
			if minVal ~= nil then table.insert(clauses, years.lo .. ' >= ' .. minVal) end
			if maxVal ~= nil then table.insert(clauses, years.hi .. ' <= ' .. maxVal) end
		else
			if minVal ~= nil then table.insert(clauses, whereCol .. ' >= ' .. minVal) end
			if maxVal ~= nil then table.insert(clauses, whereCol .. ' <= ' .. maxVal) end
		end
	end

	local q = args.q
	if q and q ~= '' then
		-- Does a hit on what the attraction used to be count? 'current' never
		-- consults a title set, so the history read below is skipped outright
		-- rather than gathered and thrown away.
		local scope = searchScope(args)
		local nameClause = buildCurrentMatchExpr(q, cfg)
		local titleSets = {}
		if scope ~= 'current' then
			local searchFilter = nil
			for _, f in ipairs(cfg.filters or {}) do
				if f.type == 'search' then searchFilter = f; break end
			end
			if pastTitleList then table.insert(titleSets, pastTitleList) end
			if searchFilter and searchFilter.historyType and cfg.historyTable then
				local safe   = escapeLikePattern(q, true)
				local htypes = type(searchFilter.historyType) == 'table'
					and searchFilter.historyType or { searchFilter.historyType }
				local htParts = {}
				for _, ht in ipairs(htypes) do
					table.insert(htParts, '"' .. escapeSql(ht) .. '"')
				end
				local nameTest = isSubstringQuery(q)
					and ('Name LIKE "%' .. safe .. '%"')
					or  ('Name = "' .. escapeSql(q) .. '"')
				-- History is shared by parks and attractions and holds no column
				-- saying which. LocationOrdering is the discriminator: attraction
				-- rows always carry it, park rows never do. The main-table AND would
				-- drop the wrong kind anyway, so this is about not dragging every
				-- park named "Adventure" back from Cargo to throw it away.
				-- `Position > 1` is what makes this a search of FORMER names, and it
				-- is what buildHistoryInList has always done. Without it the read
				-- also matches every subject's current name — one row per page — so a
				-- two-letter query against a History holding an attraction row for
				-- the whole wiki resolves tens of thousands of titles and feeds them
				-- back as an IN list, to say what `Name LIKE` on the main table said
				-- already. A hit here could not be explained on the row either: the
				-- Formerly line reads the same Position > 1.
				local histWhere = 'Type IN (' .. table.concat(htParts, ',') .. ')' ..
					' AND Position > 1 AND ' .. nameTest .. ' AND _pageNamespace = 0'
				if cfg.historyByLocation then
					histWhere = histWhere .. ' AND LocationOrdering >= 0'
				end
				local histRows = queryPaged(cfg.historyTable, '_pageTitle', {
					where   = histWhere,
					groupBy = '_pageTitle',
				}, '_pageTitle')
				if #histRows > 0 then
					local histTitles = {}
					for _, row in ipairs(histRows) do
						table.insert(histTitles, row._pageTitle)
					end
					table.insert(titleSets, cargoUtils.quoteList(histTitles))
				end
			end
		end
		if scope == 'formerly' then
			-- Only what a past spell explains. The current-match arm is subtracted
			-- rather than left alongside, on the same reasoning as the country
			-- filter's 'formerly': a ride still standing where it is being searched
			-- for is not one that used to be there.
			nameClause = #titleSets > 0
				and ('(_pageTitle IN (' .. table.concat(titleSets, ',') .. ') AND '
					.. buildCurrentMissExpr(q, cfg) .. ')')
				or '1=0'
		elseif #titleSets > 0 then
			nameClause = '(' .. nameClause .. ' OR _pageTitle IN (' .. table.concat(titleSets, ',') .. '))'
		end
		table.insert(clauses, nameClause)
	end

	return table.concat(clauses, ' AND ')
end

-- ---------------------------------------------------------------------------
-- p.query — paginated results
-- ---------------------------------------------------------------------------

function p.query(frame)
	return pcallWrapped(p._query, frame)
end

function p._query(args)
	local cfg       = parseConfig(args)
	local mainTable = cfg.mainTable
	local limit     = math.min(tonumber(args.limit or 25), 100)
	local offset    = math.max(tonumber(args.offset or 0), 0)
	local sortField = args.sort or 'name'
	local sortDir   = (args.dir == 'desc') and 'DESC' or 'ASC'

	local sortMap      = buildSortMap(cfg)
	-- Date sorts, by arg key, so the order can take an uncertain date's bounds.
	local dateSortFields = {}
	for _, f in ipairs(filtersOfType(cfg, 'range')) do
		if f.sort and f.fieldType == 'date' then dateSortFields[rangeArgKey(f)] = f.column end
	end
	local sortKeyField = cfg.sortKeyField or 'Name'

	local q = args.q
	-- nil unless there is something to rank by, so 'relevance' left selected after
	-- the box is cleared falls through to the name sort rather than ordering every
	-- row by four comparisons against an empty string.
	local relevanceOrder = buildRelevanceOrder(q, cfg)

	local orderBy
	if sortField == 'relevance' and relevanceOrder then
		-- Direction is ignored: "least relevant first" is not a thing anyone wants,
		-- and the alphabet breaks ties among the equally-relevant.
		local nameExpr = 'IF(Name IS NULL OR Name = \'\' OR LOWER(REPLACE(REPLACE(Name, "\'\'", \'\'), "\'", \'\')) = \'unknown\', \'Unknown\', COALESCE(' .. sortKeyField .. ', Name))'
		orderBy = relevanceOrder .. ', ' .. nameExpr .. ' ASC, _pageTitle ASC'
	elseif sortField == 'name' or not sortMap[sortField] then
		local nameExpr = 'IF(Name IS NULL OR Name = \'\' OR LOWER(REPLACE(REPLACE(Name, "\'\'", \'\'), "\'", \'\')) = \'unknown\', \'Unknown\', COALESCE(' .. sortKeyField .. ', Name))'
		orderBy = nameExpr .. ' ' .. sortDir .. ', _pageTitle ASC'
	elseif sortField == 'opened' then
		-- An uncertain date sorts by the bound that never overstates it, and
		-- an approximate one sorts last (Scope.dateOrder).
		if sortDir == 'DESC' then
			local key = 'MAX(' .. Scope.dateOrder(mainTable or '', 'Opened', 'desc') .. ')'
			orderBy = 'IF(' .. key .. ' IS NULL, 1, 0) ASC, ' .. key .. ' DESC, _pageTitle ASC'
		else
			local key = 'MIN(' .. Scope.dateOrder(mainTable or '', 'Opened', 'asc') .. ')'
			orderBy = 'IF(' .. key .. ' IS NULL, 1, 0) ASC, ' .. key .. ' ASC, _pageTitle ASC'
		end
	else
		local col       = sortMap[sortField]
		local dateField = dateSortFields[sortField]
		if dateField then
			col = Scope.dateOrder(mainTable or '', dateField, sortDir == 'DESC' and 'desc' or 'asc')
		end
		local nameExpr2 = 'COALESCE(' .. sortKeyField .. ', Name)'
		orderBy = 'IF(' .. col .. ' IS NULL, 1, 0) ASC, ' .. col .. ' ' .. sortDir .. ', ' .. nameExpr2 .. ' ASC, _pageTitle ASC'
	end

	local countries     = splitArg(args.country)
	local countryClause = fetchCountryData(countries, args.location_filter or 'both', cfg)
	-- A 'current' search never looks at a past spell, so the widest read the
	-- search issues is not issued at all.
	local namePastTitleList = (searchScope(args) ~= 'current')
		and fetchPastLocationMatches(q, cfg) or nil
	local where = buildWhere(args, cfg, namePastTitleList, countryClause)

	local countResult = cargo.query(mainTable, 'COUNT(DISTINCT _pageID)=Total', { where = where })
	local total = tonumber((countResult[1] or {}).Total or 0)
	-- The unfiltered total, when asked: the browser's first load wants the whole
	-- "N of M" line at once, and options (which also carries it) is the slower
	-- call. Same count options makes; one more cheap COUNT on the first page only.
	local grandTotal = nil
	if args.grand_total and args.grand_total ~= '' then
		grandTotal = (where == BASE_WHERE) and total or tonumber(((cargo.query(mainTable,
			'COUNT(DISTINCT _pageID)=Total', { where = BASE_WHERE })[1]) or {}).Total or 0)
	end

	local rows = cargo.query(
		mainTable,
		buildSelectFields(cfg),
		{ where = where, orderBy = orderBy, groupBy = '_pageID', limit = limit, offset = offset }
	)

	local pageTitles = {}
	for _, row in ipairs(rows) do table.insert(pageTitles, row._pageTitle) end

	local pastByTitle    = cfg.pastLocations and fetchPastLocations(pageTitles) or {}
	local historyByTitle = cfg.historyTable
		and fetchParkHistory(pageTitles, cfg.historyTable, cfg.historyByLocation) or {}
	local leadByTitle    = fetchLeadImages(rows, cfg)
	-- A duelling coaster's figures are each its largest track's; the row shows
	-- the range from the other (Module:CoasterTracks). Coasters only.
	local tracksByTitle  = cfg.mainTable == 'Roller_Coasters'
		and require('Module:CoasterTracks').forPages(pageTitles) or {}

	local rangeFilters = filtersOfType(cfg, 'range')
	local listFilters  = filtersOfType(cfg, 'list')
	local searchFilter = (function()
		for _, f in ipairs(cfg.filters or {}) do if f.type == 'search' then return f end end
	end)()
	local searchFields = searchFilter and searchFilter.columns or { 'Name', 'Park' }
	-- Memoised, so this is the lookup buildWhere already did, not a second one.
	local searchAlias  = searchAliases(q)
	local states       = splitArg(args.state)
	local openedField  = cfg.openedField or 'Opened'

	-- Folded, like the free-text re-check: the WHERE matched country and state
	-- case-insensitively, so ?country=ship returns the Ship rows, and a plain ==
	-- here then tagged every one of them "Relocated".
	local function foldedSet(list)
		local set = {}
		for _, v in ipairs(list) do set[fold(v)] = true end
		return set
	end
	local countrySet, stateSet = foldedSet(countries), foldedSet(states)
	local function inSet(set, v) return v ~= nil and set[fold(v)] == true end

	local activeHistoryFilters = {}
	for _, f in ipairs(listFilters) do
		local htypes = historyTypes(f)
		if #htypes > 0 then
			local values = splitArg(args[listArgKey(f)])
			if #values > 0 then
				for _, ht in ipairs(htypes) do
					activeHistoryFilters[ht] = values
				end
			end
		end
	end
	-- The history types the free-text box reaches, as a set: a hit on one of
	-- these is a hit on a past NAME, which the row reports differently from a hit
	-- on a past place.
	local searchHistoryTypeSet = {}
	if searchFilter and searchFilter.historyType then
		for _, ht in ipairs(historyTypes(searchFilter)) do
			searchHistoryTypeSet[ht] = true
		end
	end
	if next(searchHistoryTypeSet) and (args.q or '') ~= '' then
		for ht in pairs(searchHistoryTypeSet) do
			if not activeHistoryFilters[ht] then
				activeHistoryFilters[ht] = { args.q }
			end
		end
	end
	local hasHistoryFilters = next(activeHistoryFilters) ~= nil

	local results = {}
	for _, row in ipairs(rows) do
		local storedUnits = getStoredUnits(cfg, row)

		local stats = {}
		for _, f in ipairs(rangeFilters) do
			if f.stat and f.stat ~= false then
				local displayCol = (f.fieldType == 'date') and (f.column .. 'Year') or f.column
				local rawVal     = row[displayCol]
				local numVal     = (f.fieldType == 'date') and rawVal or tonumber(rawVal)
				if numVal ~= nil and numVal ~= '' then
					-- The shortest track's figure, in the article's units as the
					-- value is, when the tracks differ. The value is the largest.
					local low = f.fieldType ~= 'date' and require('Module:CoasterTracks')
						.lowest(tracksByTitle[row._pageTitle], f.column) or nil
					table.insert(stats, {
						key         = rangeArgKey(f),
						value       = numVal,
						low         = (low and low < numVal) and low or nil,
						unit        = getUnitSuffix(f, storedUnits),
						storedUnit  = storedUnits,
						convertable = (type(f.unitSuffix) == 'table'),
						stat        = f.stat,
						statLabel   = f.statLabel,
					})
				end
			end
		end

		-- Two passes: `pillLast` filters (the manufacturer) go after the rest,
		-- because they can be missing and the row's other chips must not move.
		local pills = {}
		for pass = 1, 2 do
		for _, f in ipairs(listFilters) do
			-- Auxiliary-table values aren't in `row` (they're not on the main
			-- table), so those filters can't contribute pills.
			if f.pill and not f.table and (f.pillLast and 2 or 1) == pass then
				local seen   = {}
				local hasVal = false
				for _, col in ipairs(f.columns or {}) do
					local v = row[col]
					if v and v ~= '' then
						-- A list field arrives as its raw joined form ("Body#Tube"),
						-- which normaliseOptionValue would hand back whole and render
						-- as a single nonsense pill. Split first; the members are
						-- canonical, so they skip normalisation as they do everywhere
						-- else a list field is read.
						local normed = f.listField
							and cargoUtils.splitList(v, f.listDelimiter)
							or normaliseOptionValue(v)
						for _, nv in ipairs(normed) do
							if f.boolean then
								if nv == '1' then nv = 'Yes'
								elseif nv == '0' then nv = 'No'
								end
							end
							nv = ucfirst(nv)
							if f.pillSkipUnknown and normaliseName(nv) == 'Unknown' then
								seen[nv] = true
							end
							if not seen[nv] then
								seen[nv] = true
								hasVal = true
								table.insert(pills, {
									label = nv,
									slug  = nv:lower():gsub('%s+', '-'),
								})
							end
						end
					end
				end
				if not hasVal and f.nullMeansValue and f.pillShowNull then
					local nullVal = tostring(f.nullMeansValue)
					local nv
					if f.boolean then
						nv = (nullVal == '0') and 'No' or 'Yes'
					else
						nv = ucfirst(nullVal)
					end
					if not seen[nv] then
						table.insert(pills, {
							label = nv,
							slug  = nv:lower():gsub('%s+', '-'),
						})
					end
				end
			end
		end
		end

		local subtitle = nil
		if cfg.subtitle then
			if cfg.subtitle.strategy == 'attraction_location' then
				local s = cfg.subtitle
				local parkField, ownerField, locationField
				if s.parkField == nil     then parkField     = 'Park'     else parkField     = s.parkField     end
				if s.ownerField == nil    then ownerField    = 'Owner'    else ownerField    = s.ownerField    end
				if s.locationField == nil then locationField = 'Location' else locationField = s.locationField end
				local displayName = resolveAttractionLocation(
					parkField     and row[parkField]     or nil,
					ownerField    and row[ownerField]    or nil,
					locationField and row[locationField] or nil,
					row.Country
				)
				local country = (row.Country and row.Country:lower() == 'ship') and 'Onboard ship' or row.Country
				local state   = (row.State and row.State ~= '') and row.State or nil
				local parts = {}
				if displayName then table.insert(parts, displayName) end
				if state       then table.insert(parts, state)       end
				if country     then table.insert(parts, country)     end
				subtitle = { strategy = 'attraction_location', text = table.concat(parts, ', ') }
			else
				local parts = {}
				for _, col in ipairs(cfg.subtitle) do
					local v = row[col]
					if v and v ~= '' then
						v = stripLinks(v) or v
						v = v:sub(1,1):upper() .. v:sub(2)
						table.insert(parts, v)
					end
				end
				subtitle = { simple = table.concat(parts, ', ') }
			end
		end

		local image, imagePlaceholder = resolveRowImage(row, cfg, leadByTitle)

		local openedYear = nil
		for _, f in ipairs(rangeFilters) do
			if f.fieldType == 'date' and f.column == openedField then
				local v = row[f.column .. 'Year']
				openedYear = (v and v ~= '') and v or nil
				-- "1989 or earlier": no year of its own, but still a date.
				local edtf = row[f.column .. '_EDTF']
				if not openedYear and edtf and edtf ~= '' then
					openedYear = FuzzyDate.format(edtf, { year = true })
				end
				break
			end
		end

		local listFiltersActive = false
		for _, f in ipairs(listFilters) do
			if splitArg(args[listArgKey(f)])[1] then listFiltersActive = true; break end
		end
		local filtersActive = (#countries > 0 or (q and q ~= '') or listFiltersActive)

		local currentMatchesCountry = true
		local currentMatchesState   = true
		local currentMatchesSearch  = true

		if #countries > 0 then
			currentMatchesCountry = inSet(countrySet, row.Country)
		end

		if #states > 0 then
			currentMatchesState = inSet(stateSet, row.State)
		end

		-- Did this row match on where it IS, or only on where it was? Folded on both
		-- sides so the answer agrees with the SQL that returned the row; and matched
		-- exactly or as a substring on the same rule buildWhere used, so a
		-- one-character query does not report every row as a relocation.
		if q and q ~= '' then
			currentMatchesSearch = false
			-- Reached through a redirect: nothing the contributor typed appears in
			-- any column, so only the resolved title can vouch for the row.
			if searchAlias and searchAlias.titleSet[row._pageTitle] then
				currentMatchesSearch = true
			else
				local terms = { q }
				for _, name in ipairs(searchAlias and searchAlias.names or {}) do
					table.insert(terms, name)
				end
				for _, term in ipairs(terms) do
					local lq       = fold(term)
					local wantPart = isSubstringQuery(term)
					for _, col in ipairs(searchFields) do
						local val = fold(stripLinks(row[col]) or '')
						local hit
						if wantPart then
							hit = val:find(lq, 1, true) ~= nil
						else
							hit = (val == lq)
						end
						if hit then
							currentMatchesSearch = true; break
						end
					end
					if currentMatchesSearch then break end
				end
			end
		end

		local currentMatchesHistory = true
		if hasHistoryFilters then
			currentMatchesHistory = false
			for histType, values in pairs(activeHistoryFilters) do
				for _, f in ipairs(listFilters) do
					local fhtypes  = historyTypes(f)
					local fmatches = false
					for _, ht in ipairs(fhtypes) do if ht == histType then fmatches = true; break end end
					if fmatches then
						for _, col in ipairs(f.columns) do
							local rowVal = stripLinks(row[col]) or ''
							for _, v in ipairs(values) do
								if rowVal:lower() == v:lower() then
									currentMatchesHistory = true; break
								end
							end
							if currentMatchesHistory then break end
						end
						break
					end
				end
				if currentMatchesHistory then break end
			end
		end

		-- Which former thing did the query land on? "Relocated" and "Renamed" are
		-- different answers and one row can earn both — a coaster that left a park
		-- under a name it no longer carries — so the attribution is collected while
		-- the Formerly line is built rather than inferred from "did not match the
		-- current row", which called a park found by its old name relocated.
		local matchedPastPlace = false
		local matchedPastName  = false

		local formerly = nil
		if filtersActive then
			local parts = {}

			-- Folded, and exact-or-substring on the same rule as the WHERE, so
			-- which spells are shown agrees with which pages were returned.
			local qHits = nil
			if q and q ~= '' then
				local lq       = fold(q)
				local wantPart = isSubstringQuery(q)
				qHits = function(v)
					if v == nil then return false end
					local val = fold(stripLinks(v) or '')
					if wantPart then return val:find(lq, 1, true) ~= nil end
					return val == lq
				end
			end

			-- History rows split by the location they belong to. LocationOrdering 0
			-- (and nil, which is every park row) is the current location and reads
			-- out on its own; 1..N hang off the past location with that Ordering and
			-- are read out as part of it.
			local currentHistory, historyByOrdering = {}, {}
			for _, entry in ipairs(historyByTitle[row._pageTitle] or {}) do
				local ord = entry.locationOrdering
				if ord and ord > 0 then
					historyByOrdering[ord] = historyByOrdering[ord] or {}
					table.insert(historyByOrdering[ord], entry)
				else
					table.insert(currentHistory, entry)
				end
			end

			--- Should this spell be named on the row, and did the free text find it?
			--- With no filter touching its type, every former spell is shown — that
			--- is what a country-only search has always done.
			local function historyEntryIncluded(entry)
				if not hasHistoryFilters then return true, false end
				local byQuery = (searchHistoryTypeSet[entry.historyType] and qHits
					and qHits(entry.name)) or false
				if byQuery then return true, true end
				local filterValues = activeHistoryFilters[entry.historyType]
				if not filterValues then return false, false end
				for _, normName in ipairs(normaliseOptionValue(entry.name or '')) do
					for _, v in ipairs(filterValues) do
						if normName:lower() == v:lower() then return true, false end
					end
				end
				return false, false
			end

			-- Former names at the CURRENT location first: they are the most recent
			-- thing this attraction stopped being called.
			for _, entry in ipairs(currentHistory) do
				local include, byQuery = historyEntryIncluded(entry)
				if include then
					if byQuery then matchedPastName = true end
					table.insert(parts, formatHistoryEntry(entry))
				end
			end

			local currentName = fold(stripLinks(row.Name) or '')
			if cfg.pastLocations then
				for _, loc in ipairs(pastByTitle[row._pageTitle] or {}) do
					-- The names carried at this location, oldest first. Its History
					-- rows run newest-first and stop short of the last one (Position 1
					-- is the name it left with, which `Position > 1` excluded), so
					-- reversing them and appending Past_Locations.Name rebuilds the
					-- chain in the order it happened.
					local locNames = {}
					local seenName = {}
					local function addName(v)
						local clean = v and stripLinks(v) or nil
						if not clean or clean == '' then return end
						local key = fold(clean)
						-- "…, as Sand Serpent" on Sand Serpent says nothing.
						if key == currentName or seenName[key] then return end
						seenName[key] = true
						table.insert(locNames, clean)
					end
					local locHistory = historyByOrdering[loc.ordering or -1] or {}
					for i = #locHistory, 1, -1 do
						if locHistory[i].historyType == 'name' then addName(locHistory[i].name) end
					end
					addName(loc.name)

					local include = true
					if #countries > 0 and not inSet(countrySet, loc.country) then
						include = false
					end
					if include and #states > 0 and not inSet(stateSet, loc.state) then
						include = false
					end
					local nameHit = false
					if include and qHits then
						local placeHit = qHits(loc.park) or qHits(loc.owner)
						-- loc.name is tested even when it equals the current name and
						-- so will not be printed: it is still why the row came back.
						if qHits(loc.name) then nameHit = true end
						for _, n in ipairs(locNames) do
							if qHits(n) then nameHit = true; break end
						end
						if not (placeHit or nameHit) then include = false end
					end
					if include then
						-- A past spell found by the name it carried there is both
						-- relocated and renamed; the two tags say different halves of it.
						matchedPastPlace = true
						if nameHit then matchedPastName = true end
						table.insert(parts, formatPastLocation(loc, locNames))
					end
				end
			end

			if #parts > 0 then
				formerly = 'Formerly: ' .. table.concat(parts, '; ')
			end
		end

		local searchMissed  = (q and q ~= '') and not currentMatchesSearch
		local countryMissed = (#countries > 0)
			and not (currentMatchesCountry and currentMatchesState)

		-- `not matchedPastName` is the fallback, not a condition: a row returned
		-- through a title set this pass could not reproduce keeps the old
		-- catch-all answer rather than silently losing its tag.
		local isFormerlyMatch = (countryMissed
			or (searchMissed and (matchedPastPlace or not matchedPastName))) or false
		local isRenamedMatch  = (searchMissed and matchedPastName) or false

		local statusRaw   = row.Status or ''
		local statusLower = statusRaw:lower()
		local statusSlug  = statusLower:gsub('%s+', '-')

		local name = normaliseName(row.Name)
		table.insert(results, {
			pageTitle        = row._pageTitle,
			name             = name,
			image            = image,
			imagePlaceholder = imagePlaceholder,
			-- Only where there is a gap to fill: the photo card's "Add a photo".
			upload           = imagePlaceholder
				and uploadFor(row, cfg, name or row._pageTitle) or nil,
			subtitle         = subtitle,
			statusLabel      = statusRaw ~= '' and ucfirst(statusLower) or 'Unknown',
			statusSlug       = statusSlug ~= '' and statusSlug or 'unknown',
			-- Lifecycle group for .t-status--; Module:Status owns the map so the
			-- gadget never restates which statuses are green, orange or red.
			statusGroup      = statusModule.group(statusRaw),
			isDefunct        = isDefunctStatus(statusRaw),
			pills            = pills,
			stats            = stats,
			opened           = openedYear,
			formerly         = formerly,
			isFormerlyMatch  = isFormerlyMatch,
			isRenamedMatch   = isRenamedMatch,
		})
	end

	for _, enricherName in ipairs(cfg.enrichers or {}) do
		local ok, enricher = pcall(require, enricherName)
		if ok and enricher and type(enricher.enrich) == 'function' then
			local ok2, enriched = pcall(enricher.enrich, results, pageTitles)
			if ok2 then results = enriched end
		end
	end

	return wrapJson({ total = total, grandTotal = grandTotal, results = results })
end

-- ---------------------------------------------------------------------------
-- p.options — filter option lists with faceted counts
-- ---------------------------------------------------------------------------

function p.options(frame)
	return pcallWrapped(p._options, frame)
end

function p._options(args)
	args = args or {}
	local cfg       = parseConfig(args)
	local mainTable = cfg.mainTable

	local namePastList  = fetchPastLocationMatches(args.q, cfg)
	local countryClause = (function()
		local countries = splitArg(args.country)
		if #countries == 0 then return nil end
		return (fetchCountryData(countries, args.location_filter or 'both', cfg))
	end)()

	local cachedFullWhere = buildWhere(args, cfg, namePastList, countryClause)
	local function fullWhere() return cachedFullWhere end

	local whereWithoutCache = {}
	--- The full where clause with one filter's own arguments taken back out, so
	--- a facet counts what it would offer rather than what it has already kept.
	---
	--- Takes a list of arg keys as readily as one, because a range filter is not
	--- a single argument: it arrives as `<key>_min` and `<key>_max`, and removing
	--- the bare key removes nothing at all.
	local function whereWithout(skipArgKeys)
		local keys     = (type(skipArgKeys) == 'table') and skipArgKeys or { skipArgKeys }
		local cacheKey = table.concat(keys, '\0')
		if whereWithoutCache[cacheKey] then return whereWithoutCache[cacheKey] end
		local saved, any = {}, false
		for _, k in ipairs(keys) do
			if args[k] and args[k] ~= '' then
				saved[k] = args[k]
				args[k]  = nil
				any      = true
			end
		end
		if not any then
			whereWithoutCache[cacheKey] = cachedFullWhere
			return cachedFullWhere
		end
		local skipCountry = false
		for _, k in ipairs(keys) do
			if k == 'country' then skipCountry = true end
		end
		local w = buildWhere(args, cfg, namePastList,
			(not skipCountry) and countryClause or nil)
		for k, v in pairs(saved) do args[k] = v end
		whereWithoutCache[cacheKey] = w
		return w
	end

	--- The where clause a range filter's own bounds and histogram are measured
	--- against: everything else, but not itself.
	local function rangeWhere(f)
		local key = rangeArgKey(f)
		return whereWithout({ key .. '_min', key .. '_max' })
	end

	-- Status counts
	local statusFilter = nil
	for _, f in ipairs(filtersOfType(cfg, 'status')) do statusFilter = f; break end
	local statusCol = statusFilter and (statusFilter.column or 'Status') or 'Status'

	local statusRows = cargo.query(mainTable, statusCol .. ',COUNT(DISTINCT _pageID)=Count', {
		where   = whereWithout('status') .. ' AND ' .. statusCol .. ' IS NOT NULL AND ' .. statusCol .. ' != ""',
		groupBy = statusCol, orderBy = 'Count DESC', limit = 5000
	})
	local statusMap, statusOrder = {}, {}
	for _, row in ipairs(statusRows) do
		local raw  = row[statusCol] or ''
		local norm = (stripLinks(raw) or raw):match('^%s*(.-)%s*$'):lower()
		if norm ~= '' then
			if not statusMap[norm] then
				statusMap[norm] = 0
				table.insert(statusOrder, norm)
			end
			statusMap[norm] = statusMap[norm] + (tonumber(row.Count) or 0)
		end
	end
	table.sort(statusOrder, function(a, b)
		if statusMap[a] ~= statusMap[b] then return statusMap[a] > statusMap[b] end
		return a < b
	end)
	local statuses = {}
	for _, norm in ipairs(statusOrder) do
		table.insert(statuses, { value = norm, label = ucfirst(norm), count = statusMap[norm] })
	end

	-- Country counts
	local nonCountryWhere = whereWithout('country')
	local countryRows = cargo.query(mainTable, 'Country,COUNT(DISTINCT _pageID)=Count', {
		where   = nonCountryWhere .. ' AND Country IS NOT NULL AND Country != ""',
		groupBy = 'Country', orderBy = 'Count DESC', limit = 200
	})
	local countryCountMap = {}
	for _, row in ipairs(countryRows) do
		countryCountMap[row.Country] = tonumber(row.Count) or 0
	end

	if cfg.pastLocations then
		local filteredPageIDs = {}
		if nonCountryWhere ~= '_pageNamespace = 0' then
			local pidRows = queryPaged(mainTable, '_pageID', {
				where = nonCountryWhere, groupBy = '_pageID',
			}, '_pageID')
			for _, row in ipairs(pidRows) do
				table.insert(filteredPageIDs, tostring(row._pageID))
			end
		end
		local formerWhere =
			'Roller_Coaster_Past_Locations._pageNamespace = 0' ..
			' AND Roller_Coaster_Past_Locations.Country IS NOT NULL' ..
			' AND Roller_Coaster_Past_Locations.Country != ""' ..
			' AND RC.Country != Roller_Coaster_Past_Locations.Country'
		if #filteredPageIDs > 0 then
			formerWhere = formerWhere ..
				' AND Roller_Coaster_Past_Locations._pageID IN (' .. table.concat(filteredPageIDs, ',') .. ')'
		end
		local formerRows = cargo.query(
			'Roller_Coaster_Past_Locations,' .. mainTable .. '=RC',
			'Roller_Coaster_Past_Locations.Country=Country,COUNT(DISTINCT Roller_Coaster_Past_Locations._pageID)=Count',
			{
				where   = formerWhere,
				join    = 'RC._pageID = Roller_Coaster_Past_Locations._pageID',
				groupBy = 'Roller_Coaster_Past_Locations.Country',
				limit   = 200
			}
		)
		for _, row in ipairs(formerRows) do
			if row.Country and row.Country ~= '' then
				countryCountMap[row.Country] = (countryCountMap[row.Country] or 0) + (tonumber(row.Count) or 0)
			end
		end
	end

	local countries = {}
	for country, count in pairs(countryCountMap) do
		table.insert(countries, { value = country, label = ucfirst(country), count = count })
	end
	sortOptions(countries)

	-- State counts
	local stateOptions = nil
	local usaSelected  = false
	for _, c in ipairs(splitArg(args.country)) do
		if c == 'USA' then usaSelected = true; break end
	end
	if usaSelected then
		local stateRows = cargo.query(mainTable, 'State,COUNT(DISTINCT _pageID)=Count', {
			where   = whereWithout('state') .. ' AND State IS NOT NULL AND State != "" AND Country = "USA"',
			groupBy = 'State', orderBy = 'Count DESC', limit = 60
		})
		stateOptions = {}
		for _, row in ipairs(stateRows) do
			if row.State and row.State ~= '' then
				table.insert(stateOptions, {
					value = row.State, label = row.State, count = tonumber(row.Count) or 0
				})
			end
		end
	end

	-- Location filter counts
	local locationCounts = nil
	local countryArgs    = splitArg(args.country)
	if #countryArgs > 0 and cfg.pastLocations then
		local function countForLocation(locFilter)
			local clause = fetchCountryData(countryArgs, locFilter, cfg)
			local r = cargo.query(mainTable, 'COUNT(DISTINCT _pageID)=Total',
				{ where = buildWhere(args, cfg, nil, clause) })
			return tonumber((r[1] or {}).Total or 0)
		end
		locationCounts = {
			both     = countForLocation('both'),
			current  = countForLocation('current'),
			formerly = countForLocation('formerly'),
		}
	end

	-- Search scope counts — how many of the hits are the attraction as it is,
	-- and how many are only explained by a name or a place it has left. Only
	-- with a query: without one the search reaches nothing past and the control
	-- has nothing to offer.
	--
	-- `both` is the sum, not a third read: 'formerly' subtracts the rows that
	-- still match, so the two scopes partition the result set exactly.
	local searchScopeCounts = nil
	if (args.q or '') ~= '' then
		local function countForScope(scope)
			local saved  = args.q_scope
			args.q_scope = scope
			local w      = buildWhere(args, cfg, namePastList, countryClause)
			args.q_scope = saved
			local r = cargo.query(mainTable, 'COUNT(DISTINCT _pageID)=Total', { where = w })
			return tonumber((r[1] or {}).Total or 0)
		end
		local current  = countForScope('current')
		local formerly = countForScope('formerly')
		searchScopeCounts = {
			both     = current + formerly,
			current  = current,
			formerly = formerly,
		}
	end

	-- List filter option counts
	local listOptions = {}
	for _, f in ipairs(filtersOfType(cfg, 'list')) do
		local argKey = listArgKey(f)

		if f.scopedToProduct and #splitArg(args.product) ~= 1 then
			-- Hidden rather than empty at the source: variant names are
			-- product-scoped, so a list gathered across products -- or across
			-- none -- is a list of strings nobody can read. The gadget hides the
			-- level when its options are empty.
			listOptions[argKey] = {}

		elseif f.table then
			local scopeClause = nil
			if f.scopedToProduct and f.pairColumn then
				local scopeParts = {}
				for _, t in ipairs(withRedirects({ splitArg(args.product)[1] }, false)) do
					table.insert(scopeParts, cargoUtils.buildValueMatchClause(f.pairColumn, t))
				end
				scopeClause = '(' .. table.concat(scopeParts, ' OR ') .. ')'
			end
			local items = auxListOptions(
				f, mainTable, whereWithout(argKey), scopeClause)
			if f.scopedToProduct then
				items = applyVariantBuckets(items, f.variantTable, splitArg(args.product)[1])
			end
			listOptions[argKey] = items

		elseif f.listField then
			-- Same virtual-field constraint as buildWhere: the column can be
			-- SELECTed but not grouped on and not guarded, so the grouping moves
			-- to _pageTitle -- one row per page on the main table makes that
			-- lossless -- and the members are split back out in Lua. Counting
			-- distinct pages rather than rows is what stops a page listing the
			-- same value twice from counting twice.
			local col  = f.columns[1]
			local rows = queryPaged(mainTable, '_pageTitle,' .. col .. '=ListVal', {
				where = whereWithout(argKey), groupBy = '_pageTitle',
			}, '_pageTitle')
			local map, labels, order, pagesByKey = {}, {}, {}, {}
			local nullCount = 0
			for _, row in ipairs(rows) do
				local entries = cargoUtils.splitList(row.ListVal, f.listDelimiter)
				if #entries == 0 then
					nullCount = nullCount + 1
				end
				for _, v in ipairs(entries) do
					-- Canonical list members, used verbatim as the option value
					-- exactly as the auxiliary-table path does: running them
					-- through normaliseOptionValue would strip a parenthetical
					-- that HOLDS then could never match.
					local key = v:lower()
					if not map[key] then
						map[key]        = 0
						labels[key]     = ucfirst(v)
						pagesByKey[key] = {}
						table.insert(order, key)
					end
					pagesByKey[key][row._pageTitle] = true
				end
			end
			for _, key in ipairs(order) do
				local count = 0
				for _ in pairs(pagesByKey[key]) do count = count + 1 end
				map[key] = count
			end
			local items = buildOptionsFromMap(map, labels, order)
			if nullCount > 0 and not f.hideUnknown then
				-- A member spelled "Unknown" would otherwise stand beside the
				-- empty-list bucket as a second option the UI cannot tell apart.
				local merged = false
				for _, m in ipairs(items) do
					if m.value:lower() == 'unknown' then
						m.count = m.count + nullCount
						merged  = true
						break
					end
				end
				if not merged then
					table.insert(items, { value = 'Unknown', label = 'Unknown', count = nullCount })
				end
			end
			sortOptions(items)
			listOptions[argKey] = items

		elseif f.nullMeansValue then
			local col     = f.columns[1]
			local nullVal = tostring(f.nullMeansValue)
			local classRows = cargo.query(mainTable, col .. ',COUNT(DISTINCT _pageID)=Count', {
				where = whereWithout(argKey), groupBy = col, orderBy = 'Count DESC', limit = 5000
			})
			local map, labels, order = {}, {}, {}
			local nullCount = 0
			for _, row in ipairs(classRows) do
				local count = tonumber(row.Count) or 0
				local val   = row[col]
				if val == nil or val == '' or tostring(val) == nullVal then
					nullCount = nullCount + count
				else
					accumulateOption(val, count, map, labels, order, f.boolean)
				end
			end
			local nullKey   = nullVal
			local nullLabel = f.boolean
				and (nullVal == '0' and 'No' or 'Yes')
				or ucfirst(nullVal)
			if map[nullKey] then
				map[nullKey] = map[nullKey] + nullCount
			else
				map[nullKey] = nullCount
				labels[nullKey] = nullLabel
				table.insert(order, nullKey)
			end
			local items = buildOptionsFromMap(map, labels, order)
			sortOptions(items)
			listOptions[argKey] = items

		elseif #f.columns > 1 then
			local hmode              = historyFilterMode(args, f)
			local htypes             = historyTypes(f)
			local formerStatusClause = buildFormerStatusClause(f)
			local notFormerStatus    = formerStatusClause and ('NOT ' .. formerStatusClause) or nil
			local pagesByKey         = {}
			local map, labels, order = {}, {}, {}

			if hmode == 'both' or hmode == 'current' then
				local colWhere = whereWithout(argKey)
				if notFormerStatus then colWhere = colWhere .. ' AND ' .. notFormerStatus end
				for _, col in ipairs(f.columns) do
					local catRows = queryPaged(mainTable, '_pageTitle,' .. col .. '=CatVal', {
						where   = colWhere .. ' AND ' .. col .. ' IS NOT NULL AND ' .. col .. ' != ""',
						groupBy = '_pageTitle,' .. col,
					}, '_pageTitle,' .. col)
					local catVals = {}
					for _, row in ipairs(catRows) do table.insert(catVals, row.CatVal) end
					learnLinks(catVals)
					for _, row in ipairs(catRows) do
						if row.CatVal and row.CatVal ~= '' then
							local values = normaliseOptionValue(resolveLinks(row.CatVal))
							for _, v in ipairs(values) do
								local display = f.boolean and (v == '1' and 'Yes' or v == '0' and 'No' or v) or v
								display = ucfirst(display)
								local key = v:lower()
								if not map[key] then
									map[key] = 0
									labels[key] = display
									table.insert(order, key)
									pagesByKey[key] = {}
								end
								pagesByKey[key][row._pageTitle] = true
							end
						end
					end
				end
			end

			if (hmode == 'both' or hmode == 'formerly') and formerStatusClause then
				local colWhere = whereWithout(argKey) .. ' AND ' .. formerStatusClause
				for _, col in ipairs(f.columns) do
					local catRows = queryPaged(mainTable, '_pageTitle,' .. col .. '=CatVal', {
						where   = colWhere .. ' AND ' .. col .. ' IS NOT NULL AND ' .. col .. ' != ""',
						groupBy = '_pageTitle,' .. col,
					}, '_pageTitle,' .. col)
					local catVals = {}
					for _, row in ipairs(catRows) do table.insert(catVals, row.CatVal) end
					learnLinks(catVals)
					for _, row in ipairs(catRows) do
						if row.CatVal and row.CatVal ~= '' then
							local values = normaliseOptionValue(resolveLinks(row.CatVal))
							for _, v in ipairs(values) do
								local key = v:lower()
								if not map[key] then
									map[key] = 0
									labels[key] = ucfirst(v)
									table.insert(order, key)
									pagesByKey[key] = {}
								end
								pagesByKey[key][row._pageTitle] = true
							end
						end
					end
				end
			end

			if (hmode == 'both' or hmode == 'formerly') and #htypes > 0 and cfg.historyTable then
				local histTable = cfg.historyTable
				local typeParts = {}
				for _, ht in ipairs(htypes) do
					table.insert(typeParts, '"' .. escapeSql(ht) .. '"')
				end
				local histRows = queryPaged(histTable, '_pageTitle,Name', {
					where   = 'Type IN (' .. table.concat(typeParts, ',') ..
					          ') AND Name IS NOT NULL AND Name != "" AND Position > 1 AND _pageNamespace = 0',
					groupBy = '_pageTitle,Name',
				}, '_pageTitle,Name')
				local currentlyOwned = {}
				local names = {}
				for _, row in ipairs(histRows) do table.insert(names, row.Name) end
				learnLinks(names)
				for _, row in ipairs(histRows) do
					if row.Name and row.Name ~= '' and not currentlyOwned[row._pageTitle] then
						local values = normaliseOptionValue(resolveLinks(row.Name))
						for _, v in ipairs(values) do
							local key = v:lower()
							if not map[key] then
								map[key] = 0
								labels[key] = ucfirst(v)
								table.insert(order, key)
								pagesByKey[key] = {}
							end
							pagesByKey[key][row._pageTitle] = true
						end
					end
				end
			end

			for _, key in ipairs(order) do
				local count = 0
				for _ in pairs(pagesByKey[key]) do count = count + 1 end
				map[key] = count
			end
			local items = buildOptionsFromMap(map, labels, order)
			sortOptions(items)
			listOptions[argKey] = items

		else
			local col  = f.columns[1]
			local vocabRows = nil
			-- 201 is the general cap: an ordinary facet's vocabulary is short, and
			-- the tail beyond the 200 commonest values is noise. A product facet
			-- is not that shape -- Rides holds 2,009 distinct Product cells over
			-- 619 products, because pipe text and spacing vary -- so the cap threw
			-- away most of the wiki's products, and the group's search box only
			-- searches what was loaded. Gather them all and let the splitting in
			-- accumulateOption collapse the cells back down to products.
			-- whereWithout, not fullWhere: a facet's own selection must not narrow
			-- its own options, or the alternatives disappear the moment you pick
			-- one and the only way to change your mind is Clear. Every other list
			-- branch already counts this way; this one did not, which is exactly
			-- where sideways browsing between products died.
			local optWhere = whereWithout(argKey)
			local rows
			if f.productList then
				-- A list cannot be grouped on. Read each page's members and rejoin
				-- them as the slash-joined cell they replace, so accumulateOption
				-- splits and labels them exactly as before: one row per page,
				-- counting one.
				local unpaired = unpairedFor(f, mainTable) or {}
				local function listCells(where)
					local out = {}
					for _, row in ipairs(queryPaged(mainTable, '_pageTitle,' .. col .. '=ListVal', {
						where = where, groupBy = '_pageTitle',
					}, '_pageTitle')) do
						local members = cargoUtils.splitList(row.ListVal, '#')
						if unpaired[row._pageTitle] then members = {} end
						table.insert(out, { [col] = table.concat(members, ' / '), Count = 1 })
					end
					return out
				end
				rows = listCells(optWhere)
				if f.productValues and optWhere ~= BASE_WHERE then
					vocabRows = listCells(BASE_WHERE)
				end
			elseif f.productValues or f.verbatimValues then
				rows = queryPaged(mainTable, col .. ',COUNT(DISTINCT _pageID)=Count', {
					where   = optWhere,
					groupBy = col,
				}, col)
				-- Labels are decided over the whole vocabulary, not the filtered
				-- facet, so a product keeps its name whatever else is selected.
				-- With nothing else filtering, this gather already IS the whole
				-- vocabulary, which is the common case and costs nothing extra.
				if f.productValues and optWhere ~= BASE_WHERE then
					vocabRows = queryPaged(mainTable, col, {
						where = BASE_WHERE, groupBy = col,
					}, col)
				end
			else
				rows = cargo.query(mainTable, col .. ',COUNT(DISTINCT _pageID)=Count', {
					where   = optWhere,
					groupBy = col, orderBy = 'Count DESC', limit = 201
				})
			end
			local nullCount   = 0
			local nonNullRows = {}
			for _, row in ipairs(rows) do
				local v = row[col]
				if v == nil or v == '' then
					nullCount = nullCount + (tonumber(row.Count) or 0)
				else
					table.insert(nonNullRows, row)
				end
			end
			local resolve = resolvesLinks(f) and resolveLinks or function(raw) return raw end
			if resolvesLinks(f) then
				local raws = {}
				for _, row in ipairs(nonNullRows) do table.insert(raws, row[col]) end
				for _, row in ipairs(vocabRows or {}) do table.insert(raws, row[col]) end
				learnLinks(raws)
			end
			local map, labels, order, targets = {}, {}, {}, {}
			local vocabTargets = targets
			if vocabRows then
				vocabTargets = {}
				for _, row in ipairs(vocabRows) do
					for _, v in ipairs(normaliseOptionValue(resolve(row[col]), true)) do
						v = v:match('^%s*(.-)%s*$')
						if v ~= '' then vocabTargets[v:lower()] = v end
					end
				end
			end
			local keepTarget = f.productValues or f.verbatimValues
			for _, row in ipairs(nonNullRows) do
				accumulateOption(resolve(row[col]), tonumber(row.Count) or 0, map, labels, order,
					f.boolean, keepTarget, targets, f.productValues)
			end
			local htypes4 = historyTypes(f)
			if #htypes4 > 0 and cfg.historyTable then
				local histTable  = cfg.historyTable
				local typeParts4 = {}
				for _, ht in ipairs(htypes4) do
					table.insert(typeParts4, '"' .. escapeSql(ht) .. '"')
				end
				local histRows = cargo.query(
					histTable,
					'Name,COUNT(DISTINCT _pageTitle)=Count',
					{
						where   = 'Type IN (' .. table.concat(typeParts4, ',') .. ')' ..
						          ' AND Name IS NOT NULL AND Name != "" AND Position > 1 AND _pageNamespace = 0',
						groupBy = 'Name', orderBy = 'Count DESC', limit = 200
					}
				)
				local names = {}
				for _, row in ipairs(histRows) do table.insert(names, row.Name) end
				if resolvesLinks(f) then learnLinks(names) end
				for _, row in ipairs(histRows) do
					if row.Name and row.Name ~= '' then
						accumulateOption(resolve(row.Name), tonumber(row.Count) or 0, map, labels, order, f.boolean)
					end
				end
			end
			local items = buildOptionsFromMap(map, labels, order)
			if not f.hideUnknown then
				if nullCount > 0 then
					local found = false
					for _, m in ipairs(items) do
						if m.value:lower() == 'unknown' then
							m.count = m.count + nullCount; found = true; break
						end
					end
					if not found then
						table.insert(items, { value = 'Unknown', label = 'Unknown', count = nullCount })
					end
				end
			else
				local filtered = {}
				for _, m in ipairs(items) do
					if m.value:lower() ~= 'unknown' then table.insert(filtered, m) end
				end
				items = filtered
			end
			if f.productValues then
				local makers = productMakers(f.productTable)
				applyProductLabels(items, targets, ambiguousShortNames(vocabTargets, makers), makers)
			end
			sortOptions(items)
			if f.scopedToProduct then
				items = applyVariantBuckets(items, f.variantTable, splitArg(args.product)[1])
			end
			listOptions[argKey] = items
		end
	end

	-- Range bounds, histograms + grand total
	--
	-- whereWithout, not fullWhere, for the reason the list facets already give:
	-- a facet's own selection must not narrow its own options. Bounds took the
	-- full where and so answered from inside the cut -- set Height to 50-100 and
	-- the bounds came back 50-100, which is the number the box clamps to, so 20
	-- could no longer be typed back in and Clear was the only way out. The
	-- histogram makes it plainer still: the bars exist to show the distribution
	-- the range is being cut FROM, and a bar chart of the slice already kept is
	-- one flat block.
	local rangeFilters = filtersOfType(cfg, 'range')

	-- One MIN/MAX query per distinct where clause rather than per filter: with no
	-- range filter active every filter shares fullWhere, and this is the single
	-- query it has always been.
	local boundsByWhere, whereOrder = {}, {}
	for _, f in ipairs(rangeFilters) do
		local w = rangeWhere(f)
		if not boundsByWhere[w] then
			boundsByWhere[w] = {}
			table.insert(whereOrder, w)
		end
		table.insert(boundsByWhere[w], f)
	end

	local bounds      = {}
	local histograms  = {}
	-- Whether a column holds whole numbers, asked of the data rather than
	-- declared. It decides how a bucket names itself -- inversions bucketed at
	-- width 1 hold exactly one value each, so the bar is "1", not "1-2" -- and
	-- nothing here knows a Cargo column's type. A config flag would be one more
	-- thing to forget on a new filter, and wrong silently when forgotten.
	local integralCol = {}
	local grandTotal  = nil
	local unfiltered  = BASE_WHERE

	for _, w in ipairs(whereOrder) do
		local boundParts = {}
		for _, f in ipairs(boundsByWhere[w]) do
			local colExpr = rangeBoundExpr(f)
			-- A date's slider runs from the earliest year any row can be to the
			-- latest.
			local years = rangeYears(f, mainTable)
			table.insert(boundParts, 'MIN(' .. (years and years.lo or colExpr) .. ')=Min_' .. f.column)
			table.insert(boundParts, 'MAX(' .. (years and years.hi or colExpr) .. ')=Max_' .. f.column)
			-- The largest fractional part in the column: zero means every value
			-- is whole. Live 2026-08-31: 0 for Track_Inversions, 0.9 for Angle.
			table.insert(boundParts,
				'MAX(' .. colExpr .. ' - FLOOR(' .. colExpr .. '))=Frac_' .. f.column)
		end
		-- The grand total rides along with the first unfiltered bound query, as
		-- it always did, rather than paying for a scan of its own.
		local wantTotal = (grandTotal == nil and w == unfiltered)
		local fields    = table.concat(boundParts, ',')
		if wantTotal then fields = 'COUNT(DISTINCT _pageID)=Total,' .. fields end
		local r = (cargo.query(mainTable, fields, { where = w })[1]) or {}
		if wantTotal then grandTotal = tonumber(r.Total or 0) end
		for _, f in ipairs(boundsByWhere[w]) do
			local key  = rangeArgKey(f)
			local frac = tonumber(r['Frac_' .. f.column])
			bounds[key] = {
				min = tonumber(r['Min_' .. f.column]),
				max = tonumber(r['Max_' .. f.column]),
			}
			-- A year is whole whatever the aggregate says, so a date field never
			-- has to be measured to be believed.
			integralCol[key] = (frac ~= nil and frac == 0) or (f.fieldType == 'date')
		end
	end

	if grandTotal == nil then
		grandTotal = tonumber(((cargo.query(mainTable, 'COUNT(DISTINCT _pageID)=Total',
			{ where = unfiltered })[1]) or {}).Total or 0)
	end

	-- One grouped query per range filter. Cargo passes an expression through in
	-- both the field list and GROUP BY, so the whole distribution comes back as
	-- one row per occupied bucket -- there is no per-bucket query and no reading
	-- of the values themselves. `histogram = false` on a filter opts out.
	for _, f in ipairs(rangeFilters) do
		local key      = rangeArgKey(f)
		local b        = bounds[key]
		local integral = integralCol[key] or false
		local edges    = (f.scale == 'log' and f.histogram ~= false and b)
			and logHistogramEdges(b.min, b.max) or nil
		local w        = (not edges) and b and histogramWidth(b.min, b.max, integral) or nil
		if edges then
			-- One row, one counted range per bucket. The first bucket is open
			-- below and the last closed above, so the bounds' own rows are in.
			local colExpr = rangeBoundExpr(f)
			local n       = #edges - 1
			local parts   = {}
			for i = 1, n do
				local cond
				if i == 1 then
					cond = colExpr .. ' < ' .. sqlNum(edges[2])
				elseif i == n then
					cond = colExpr .. ' >= ' .. sqlNum(edges[i])
				else
					cond = colExpr .. ' >= ' .. sqlNum(edges[i]) .. ' AND ' .. colExpr .. ' < ' .. sqlNum(edges[i + 1])
				end
				table.insert(parts, 'COUNT(DISTINCT IF(' .. cond .. ', _pageID, NULL))=B' .. i)
			end
			local r = (cargo.query(mainTable, table.concat(parts, ','), {
				where = rangeWhere(f) .. ' AND ' .. colExpr .. ' IS NOT NULL',
			})[1]) or {}
			local counts = {}
			for i = 1, n do counts[i] = tonumber(r['B' .. i]) or 0 end
			-- `edges` in place of start/width is what tells the gadget the axis
			-- is not linear.
			histograms[key] = { edges = edges, counts = counts, integral = integral or nil }
		elseif w and f.histogram ~= false then
			local colExpr = rangeBoundExpr(f)
			local inBucket = colExpr .. ' IS NOT NULL'
			-- A date is a bar only where it certainly falls in that bucket.
			local years = rangeYears(f, mainTable)
			if years then
				colExpr = years.lo
				inBucket = years.guard .. ' AND FLOOR(' .. years.lo .. '/' .. sqlNum(w) .. ') = FLOOR('
					.. years.hi .. '/' .. sqlNum(w) .. ')'
			end
			local bucket  = 'FLOOR(' .. colExpr .. '/' .. sqlNum(w) .. ')'
			local first   = math.floor(b.min / w)
			local last    = math.floor(b.max / w)
			local rows = cargo.query(mainTable, bucket .. '=Bucket,COUNT(DISTINCT _pageID)=Count', {
				where   = rangeWhere(f) .. ' AND ' .. inBucket,
				groupBy = bucket,
				orderBy = 'Bucket ASC',
				limit   = MAX_HIST_BUCKETS + 2,
			})
			-- Sent dense, zeros included: an empty bucket is a real answer the
			-- chart has to draw, and a sparse map would encode as a JSON object
			-- with the gaps left for the gadget to rediscover.
			local counts = {}
			for i = 1, (last - first + 1) do counts[i] = 0 end
			for _, row in ipairs(rows) do
				local idx = tonumber(row.Bucket)
				if idx then
					idx = math.floor(idx) - first + 1
					if counts[idx] then
						counts[idx] = counts[idx] + (tonumber(row.Count) or 0)
					end
				end
			end
			histograms[key] = {
				start    = first * w,
				width    = w,
				counts   = counts,
				integral = integral or nil,
			}
		end
	end

	-- History mode counts
	local historyModeCounts = {}
	for _, f in ipairs(filtersOfType(cfg, 'list')) do
		local htypes = historyTypes(f)
		local argKey = listArgKey(f)
		local values = splitArg(args[argKey])
		if #htypes > 0 and cfg.historyTable and #values > 0 then

			local colMatchClause     = buildColMatchClause(f.columns, values)
			local formerStatusClause = buildFormerStatusClause(f)
			local colClause          = colMatchClause
			if colMatchClause and formerStatusClause then
				colClause = colMatchClause .. ' AND NOT ' .. formerStatusClause
			end
			local colFormerClause = nil
			if colMatchClause and formerStatusClause then
				colFormerClause = colMatchClause .. ' AND ' .. formerStatusClause
			end

			local histTitles = buildHistoryInList(values, htypes, cfg.historyTable)
			local histIn = nil
			if #histTitles > 0 then
				histIn = '_pageTitle IN (' .. cargoUtils.quoteList(histTitles) .. ')'
			end

			local baseWhere    = '_pageNamespace = 0'
			local currentCount = 0
			if colClause then
				local r = cargo.query(mainTable, 'COUNT(DISTINCT _pageID)=Count', {
					where = baseWhere .. ' AND ' .. colClause
				})
				currentCount = tonumber((r[1] or {}).Count or 0)
			end

			local formerCount = 0
			do
				local fParts = {}
				if histIn then
					local histInExcl = histIn
					if colMatchClause and formerStatusClause then
						histInExcl = histIn .. ' AND (NOT (' .. colMatchClause .. ') OR ' .. formerStatusClause .. ')'
					end
					table.insert(fParts, histInExcl)
				end
				if colFormerClause then table.insert(fParts, colFormerClause) end
				if #fParts > 0 then
					local r = cargo.query(mainTable, 'COUNT(DISTINCT _pageID)=Count', {
						where = baseWhere .. ' AND (' .. table.concat(fParts, ' OR ') .. ')'
					})
					formerCount = tonumber((r[1] or {}).Count or 0)
				end
			end

			historyModeCounts[argKey] = {
				current = currentCount,
				former  = formerCount,
				all     = currentCount + formerCount,
			}
		end
	end

	-- Travelling: one option, counted against everything but its own tick.
	local travellingCount = nil
	if #filtersOfType(cfg, 'travelling') > 0 then
		local clause = Travelling.clause(mainTable)
		if clause then
			local r = cargo.query(mainTable, 'COUNT(DISTINCT _pageID)=Count',
				{ where = whereWithout('travelling') .. ' AND ' .. clause })
			travellingCount = tonumber((r[1] or {}).Count) or 0
		end
	end

	-- Moved: two options, each counted against everything but the Moved choice.
	local movedCounts = nil
	if #filtersOfType(cfg, 'moved') > 0 and cfg.pastLocations then
		movedCounts = {}
		for _, v in ipairs({ 'yes', 'no' }) do
			local clause = movedClause(v, cfg)
			local where = whereWithout('moved') .. (clause and (' AND ' .. clause) or '')
			local r = cargo.query(mainTable, 'COUNT(DISTINCT _pageID)=Count', { where = where })
			movedCounts[v] = tonumber((r[1] or {}).Count) or 0
		end
	end

	-- Photo: the same two-option shape as Moved.
	local photoCounts = nil
	if #filtersOfType(cfg, 'photo') > 0 then
		photoCounts = {}
		for _, v in ipairs({ 'yes', 'no' }) do
			local clause = photoClause(v, cfg)
			local where = whereWithout('photo') .. (clause and (' AND ' .. clause) or '')
			local r = cargo.query(mainTable, 'COUNT(DISTINCT _pageID)=Count', { where = where })
			photoCounts[v] = tonumber((r[1] or {}).Count) or 0
		end
	end

	return wrapJson({
		grandTotal        = grandTotal,
		travellingCount   = travellingCount,
		movedCounts       = movedCounts,
		photoCounts       = photoCounts,
		statuses          = statuses,
		countries         = countries,
		states            = stateOptions,
		locationCounts    = locationCounts,
		searchScopeCounts = searchScopeCounts,
		listOptions       = listOptions,
		historyModeCounts = historyModeCounts,
		bounds            = bounds,
		histograms        = histograms,
	})
end

-- ---------------------------------------------------------------------------
-- p.debug — visible JSON output for integration testing
-- ---------------------------------------------------------------------------

function p.debug(frame)
	local args    = require('Module:Arguments').getArgs(frame)
	local func    = args.func or 'query'
	local fnMap   = { query = p._query, options = p._options, getConfig = p.getConfig }
	local fn      = fnMap[func]
	if not fn then
		return '<pre>Unknown func: ' .. tostring(func) .. '</pre>'
	end
	local ok, result = pcall(fn, args)
	if not ok then
		return '<pre>Error: ' .. mw.text.nowiki(tostring(result)) .. '</pre>'
	end
	local raw = result:match('<div[^>]*>(.-)</div>')
	if not raw then raw = result end
	local ok2, decoded = pcall(mw.text.jsonDecode, raw)
	if not ok2 then
		return '<pre>JSON decode error: ' .. mw.text.nowiki(tostring(decoded)) .. '</pre>'
	end
	local display = mw.text.jsonEncode(decoded)
	return '<pre style="max-height:500px;overflow:auto;font-size:11px;white-space:pre-wrap;word-break:break-all">' .. mw.text.nowiki(display) .. '</pre>'
end

-- ---------------------------------------------------------------------------
-- Testing-only exports
--
-- `local function` declarations aren't visible outside this file, so without
-- this table a test suite would have to keep hand-copied stubs that silently
-- drift. p._internal exposes the pure-logic helpers (no live Cargo query) so
-- the suite exercises the actual code.
-- ---------------------------------------------------------------------------

p._internal = {
	-- The past-location ID set lives for one #invoke; a harness running many
	-- scenarios in one process has to drop it between them.
	resetMovedIds = function() movedIdCache = nil end,
	photoClause               = photoClause,
	uploadFor                 = uploadFor,
	resetUnpaired = function() unpairedCache = {} end,
	sanitiseInput             = sanitiseInput,
	splitArg                  = splitArg,
	escapeSql                 = escapeSql,
	escapeLikePattern         = escapeLikePattern,
	stripLinks                = stripLinks,
	ucfirst                   = ucfirst,
	normaliseName             = normaliseName,
	normaliseOptionValue      = normaliseOptionValue,
	accumulateOption          = accumulateOption,
	buildOptionsFromMap       = buildOptionsFromMap,
	sortOptions               = sortOptions,
	resolveAttractionLocation = resolveAttractionLocation,
	historyTypes              = historyTypes,
	historyFilterMode         = historyFilterMode,
	buildFormerStatusClause   = buildFormerStatusClause,
	buildColMatchClause       = buildColMatchClause,
	buildValueAlternatives    = buildValueAlternatives,
	buildWhere                = buildWhere,
	filtersOfType             = filtersOfType,
	expandProductFilter       = expandProductFilter,
	ambiguousShortNames       = ambiguousShortNames,
	applyProductLabels        = applyProductLabels,
	applyVariantBuckets       = applyVariantBuckets,
	listArgKey                = listArgKey,
	rangeArgKey               = rangeArgKey,
	rangeBoundExpr            = rangeBoundExpr,
	histogramWidth            = histogramWidth,
	logHistogramEdges         = logHistogramEdges,
	buildSelectFields         = buildSelectFields,
	missingImageTitles        = missingImageTitles,
	resolveRowImage           = resolveRowImage,
	buildSortMap              = buildSortMap,
	getUnitSuffix             = getUnitSuffix,
	getStoredUnits            = getStoredUnits,
	isDefunctStatus           = isDefunctStatus,
	formatDateRange           = formatDateRange,
	formatPastLocation        = formatPastLocation,
	fold                      = fold,
	charLen                   = charLen,
	isSubstringQuery          = isSubstringQuery,
	buildRelevanceOrder       = buildRelevanceOrder,
	searchScope               = searchScope,
	searchColumns             = searchColumns,
	buildCurrentMatchExpr     = buildCurrentMatchExpr,
	buildCurrentMissExpr      = buildCurrentMissExpr,
	searchAliases             = searchAliases,
	termClause                = termClause,
}

return p
