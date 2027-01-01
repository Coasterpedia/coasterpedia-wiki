-- Offline proof of the list-filter paths Module:AttractionBrowser grew for the
-- water slide component split (design.md §10): a main-table Cargo list field
-- (Class) and an auxiliary-table filter reading Water_Slide_Components.
--
-- Run from the harness root:  lua5.4 tests/browser_filter_tests.lua
--
-- The module and its configs are loaded from the mirrored sources one directory
-- up rather than from modules/, so there is no vendored copy to drift.
local H = require('bootstrap')
local cargo = H.cargo

local SRC = '../AttractionBrowser.lua'
local CFG = '../AttractionBrowser/'

package.preload['Module:AttractionBrowser'] = function()
	return assert(loadfile(SRC))()
end
for _, name in ipairs({ 'WaterSlides', 'Coasters', 'Rides' }) do
	package.preload['Module:AttractionBrowser/' .. name] = function()
		return assert(loadfile(CFG .. name .. '.lua'))()
	end
end

local AB       = require('Module:AttractionBrowser')
local internal = AB._internal

local passed, failed = 0, 0
local function ok(cond, msg)
	if cond then passed = passed + 1
	else failed = failed + 1; print('  FAIL: ' .. tostring(msg)) end
end
local function eq(a, b, msg)
	if a == b then passed = passed + 1
	else failed = failed + 1
		print(string.format('  FAIL: %s\n    expected: %s\n    got:      %s',
			tostring(msg), tostring(b), tostring(a)))
	end
end
local function has(haystack, needle, msg)
	ok(haystack and haystack:find(needle, 1, true) ~= nil,
		msg .. '\n    looked for: ' .. needle .. '\n    in:         ' .. tostring(haystack))
end
local function hasNot(haystack, needle, msg)
	ok(not (haystack and haystack:find(needle, 1, true)),
		msg .. '\n    should not contain: ' .. needle .. '\n    in: ' .. tostring(haystack))
end
local function battery(name, fn)
	print('== ' .. name)
	cargo.reset()
	fn()
end

-- A config carrying only the filter under test, so a where clause is short
-- enough to assert on whole.
local function cfgWith(filter)
	return { mainTable = 'Water_Slides', filters = { filter } }
end

local LIST_FILTER = {
	type = 'list', columns = { 'Class' }, label = 'Class',
	listField = true, listDelimiter = '#',
}
local AUX_PRODUCT = {
	type = 'list', columns = { 'Product' }, table = 'Water_Slide_Components',
	label = 'Product',
}

--------------------------------------------------------------------------------
battery('buildWhere — a main-table list field speaks HOLDS and nothing else', function()
	local w = internal.buildWhere({ class = 'Body' }, cfgWith(LIST_FILTER))
	has(w, 'Class HOLDS "Body"', 'a single value matches with HOLDS')
	hasNot(w, 'LIKE "%[[', 'no wikilink alternatives: list members are canonical')
	hasNot(w, 'COALESCE', 'no COALESCE: the field is virtual')
	hasNot(w, 'LOWER(Class)', 'no LOWER: the field is virtual')

	w = internal.buildWhere({ class = 'Body,Tube' }, cfgWith(LIST_FILTER))
	has(w, 'Class HOLDS "Body"', 'first of several values')
	has(w, 'Class HOLDS "Tube"', 'second of several values')
	has(w, ' OR ', 'several values in one group are ORed')
end)

--------------------------------------------------------------------------------
battery('buildWhere — Unknown survives on a virtual field', function()
	-- IS NULL / = "" are both rejected against a list field, so the empty test
	-- has to be spoken in the HOLDS family. Verified live on Images.Attraction
	-- 2026-08-20: HOLDS LIKE "%" and HOLDS NOT LIKE "%" partition the table.
	local w = internal.buildWhere({ class = 'Unknown' }, cfgWith(LIST_FILTER))
	has(w, 'Class HOLDS NOT LIKE "%"', 'Unknown asks for the empty list')
	hasNot(w, 'Class IS NULL', 'never the plain-column form')
	hasNot(w, 'Class = ""', 'never the plain-column form')

	w = internal.buildWhere({ class = 'Body,Unknown' }, cfgWith(LIST_FILTER))
	has(w, 'Class HOLDS "Body"', 'a real value alongside Unknown')
	has(w, 'Class HOLDS NOT LIKE "%"', 'and the empty test alongside it')

	-- The gadget lower-cases list values when it parses them back out of the
	-- URL, so a shared link says "unknown" where the click said "Unknown".
	w = internal.buildWhere({ class = 'unknown' }, cfgWith(LIST_FILTER))
	has(w, 'Class HOLDS NOT LIKE "%"', 'a shared link still reaches the empty bucket')
	hasNot(w, 'HOLDS "unknown"', 'and never looks for a member spelled unknown')
end)

--------------------------------------------------------------------------------
battery('buildWhere — a list value is still escaped', function()
	local w = internal.buildWhere({ class = 'Kid\'s "Body"' }, cfgWith(LIST_FILTER))
	hasNot(w, 'HOLDS "Kid\'s "Body""', 'the inner quotes cannot close the literal')
	has(w, '\\"', 'double quotes are backslash-escaped')
end)

--------------------------------------------------------------------------------
battery('buildWhere — a plain column is untouched by the list branch', function()
	local plain = { type = 'list', columns = { 'Containment' }, label = 'Containment' }
	local w = internal.buildWhere({ containment = 'Enclosed' }, cfgWith(plain))
	has(w, 'LIKE "%[[Enclosed]]%"', 'still builds the wikilink alternatives')
	hasNot(w, 'HOLDS', 'HOLDS belongs only to a declared list field')
end)

--------------------------------------------------------------------------------
battery('buildWhere — a plain column reaches Unknown from a shared link too', function()
	-- The gadget lower-cases list values on the way out of the URL, so a link
	-- shared from a session where Unknown was ticked arrives as "unknown". A
	-- case-sensitive test sent it down the value branch, where it looked for a
	-- column literally spelled unknown and returned nothing.
	local plain = { type = 'list', columns = { 'Containment' }, label = 'Containment' }
	local w = internal.buildWhere({ containment = 'unknown' }, cfgWith(plain))
	has(w, 'Containment IS NULL', 'the empty test is reached')
	has(w, 'LOWER(Containment) = "unknown"', 'along with the literal spelling')
	hasNot(w, 'LIKE "%[[unknown]]%"', 'and never the ordinary value alternatives')

	eq(internal.buildWhere({ containment = 'unknown' }, cfgWith(plain)),
	   internal.buildWhere({ containment = 'Unknown' }, cfgWith(plain)),
	   'both spellings build the same clause')
end)

--------------------------------------------------------------------------------
battery('buildWhere — the component table resolves to a title set', function()
	cargo.setResponder(function(tables)
		if tables == 'Water_Slide_Components' then
			return { { _pageTitle = 'Colossal Curl' }, { _pageTitle = 'Tornado (Sunway)' } }
		end
		return {}
	end)
	local w = internal.buildWhere({ product = 'TORNADO' }, cfgWith(AUX_PRODUCT))
	has(w, '_pageTitle IN (', 'the aux filter is a two-step, never a join')
	has(w, 'Colossal Curl', 'both matching pages carried through')
	has(w, 'Tornado (Sunway)', 'a disambiguated title survives the quoting')

	-- The redirect lookup (_pageData) runs first; this is about the one after.
	local call
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'Water_Slide_Components' then call = c end
	end
	eq(call and call.tables, 'Water_Slide_Components', 'the lookup asks the child table')
	-- buildValueMatchClause anchors its link alternatives at the start of the
	-- cell. One component row holds exactly one product, so this is an exact
	-- match -- the %...%-wrapped forms the parent columns need are what let a
	-- product name absorb a longer one that starts with it.
	has(call.args.where, 'Product LIKE "[[TORNADO]]"', 'link alternative is anchored, not wrapped')
	has(call.args.where, 'Product LIKE "[[TORNADO|%"', 'piped alternative is anchored too')
	hasNot(call.args.where, '"%[[TORNADO', 'no leading wildcard to over-match on')
end)

--------------------------------------------------------------------------------
battery('buildWhere — a component filter matching nothing returns nothing', function()
	cargo.setResponder(function() return {} end)
	local w = internal.buildWhere({ product = 'Nonexistent' }, cfgWith(AUX_PRODUCT))
	has(w, '1=0', 'an empty title set excludes every row rather than being dropped')
end)

--------------------------------------------------------------------------------
-- Option counts
--------------------------------------------------------------------------------

-- _options runs a fixed battery of queries beyond the one under test (country
-- counts, range bounds, grand total). Unmatched ones fall through to {}, which
-- every consumer tolerates; only the list-value query is answered here.
local function optionsFor(filter, rows)
	cargo.reset()
	cargo.setResponder(function(tables, fields)
		if tables == 'Water_Slides' and fields:find('ListVal', 1, true) then
			return rows
		end
		return {}
	end)
	local cfg = cfgWith(filter)
	package.preload['Module:AttractionBrowser/Test'] = function() return cfg end
	package.loaded['Module:AttractionBrowser/Test'] = nil
	local out = AB._options({ config_name = 'test' })
	return out
end

local function optionByValue(json, value)
	-- _options returns a JSON string. The option objects are flat, so walking
	-- the braced chunks beats decoding the whole payload back -- and it survives
	-- key order, which pairs() does not fix.
	-- Innermost objects only: %b{} would match the whole payload first and hand
	-- back whichever count came earliest in it, which is a test that passes by
	-- accident.
	for chunk in json:gmatch('{[^{}]*}') do
		if chunk:find('"value":"' .. value .. '"', 1, true) then
			local n = chunk:match('"count":(%d+)')
			return n and tonumber(n) or nil
		end
	end
	return nil
end

battery('_options — a list field counts pages, not values', function()
	local json = optionsFor(LIST_FILTER, {
		{ _pageTitle = 'Anaconda',      ListVal = 'Body#Tube' },
		{ _pageTitle = 'Colossal Curl', ListVal = 'Tube' },
		{ _pageTitle = 'Plain Flume',   ListVal = 'Body' },
		{ _pageTitle = 'Undeclared',    ListVal = '' },
	})
	eq(optionByValue(json, 'body'), 2, 'Body counts the two pages that hold it')
	eq(optionByValue(json, 'tube'), 2, 'Tube counts its two pages')
	eq(optionByValue(json, 'Unknown'), 1, 'the page holding no class falls to Unknown')

	local listCall
	for _, c in ipairs(cargo.calls) do
		if c.fields and c.fields:find('ListVal', 1, true) then listCall = c end
	end
	ok(listCall, 'the list-value query ran')
	eq(listCall.args.groupBy, '_pageTitle', 'grouping moves to the page: the field is virtual')
	hasNot(listCall.args.where, 'Class IS NOT NULL', 'and it cannot be guarded')
	hasNot(listCall.args.where, 'Class != ""', 'nor compared to the empty string')
end)

battery('_options — one page naming a value twice still counts once', function()
	local json = optionsFor(LIST_FILTER, {
		{ _pageTitle = 'Doubled', ListVal = 'Body#Body' },
	})
	eq(optionByValue(json, 'body'), 1, 'a duplicated member is one page, not two')
end)

battery('_options — hideUnknown drops the empty bucket', function()
	local f = {}
	for k, v in pairs(LIST_FILTER) do f[k] = v end
	f.hideUnknown = true
	local json = optionsFor(f, {
		{ _pageTitle = 'Has One',   ListVal = 'Body' },
		{ _pageTitle = 'Undeclared', ListVal = '' },
	})
	eq(optionByValue(json, 'body'), 1, 'the declared page still counts')
	eq(optionByValue(json, 'Unknown'), nil, 'no Unknown option is offered')
end)

battery('_options — a gather larger than one page is not truncated', function()
	-- Cargo caps a single query silently, so the ceiling has to be paged past
	-- rather than guessed at. 2,500 is the page size; the second page is short,
	-- which is what ends the loop.
	local PAGE = 2500
	local served = {}
	cargo.reset()
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Water_Slides' and fields:find('ListVal', 1, true) then
			local offset = args.offset or 0
			table.insert(served, { offset = offset, orderBy = args.orderBy, limit = args.limit })
			local rows = {}
			local n = offset == 0 and PAGE or 1
			for i = 1, n do
				table.insert(rows, { _pageTitle = 'Slide ' .. (offset + i), ListVal = 'Body' })
			end
			return rows
		end
		return {}
	end)
	local cfg = cfgWith(LIST_FILTER)
	package.preload['Module:AttractionBrowser/Test'] = function() return cfg end
	package.loaded['Module:AttractionBrowser/Test'] = nil
	local json = AB._options({ config_name = 'test' })

	eq(optionByValue(json, 'body'), PAGE + 1, 'every page counted, not just the first')
	eq(#served, 2, 'the short second page ends the loop')
	eq(served[1].offset, 0, 'first page starts at nothing')
	eq(served[2].offset, PAGE, 'second page starts where the first ended')
	eq(served[1].limit, PAGE, 'and asks for one page, not a guessed ceiling')
	-- OFFSET without a total order lets the database reorder between pages,
	-- which duplicates some rows and drops others.
	eq(served[1].orderBy, '_pageTitle', 'paging always names a total order')
end)

--------------------------------------------------------------------------------
-- The product block
--------------------------------------------------------------------------------

local slidesCfg   = require('Module:AttractionBrowser/WaterSlides')
local coastersCfg = require('Module:AttractionBrowser/Coasters')

local function productBlock(cfg)
	for _, f in ipairs(cfg.filters) do
		if f.type == 'product' then return f end
	end
end

battery('product block — expands to three levels on the original arg keys', function()
	local block = productBlock(slidesCfg)
	ok(block, 'the slides config carries a product block')
	-- parseConfig expands on the way in; this config was required directly, so
	-- ask for it explicitly rather than depending on another call having run.
	internal.expandProductFilter(block)
	-- Existing links say ?manufacturer= / ?product= / ?product_variant=; the
	-- block is a change of presentation, not of address.
	local keys = {}
	for _, sub in ipairs(block.subFilters or {}) do
		table.insert(keys, internal.listArgKey(sub))
	end
	eq(table.concat(keys, ','), 'manufacturer,product,product_variant',
		'three sub-filters, in cascade order, on the keys they always had')

	local generic = internal.filtersOfType(slidesCfg, 'list')
	local found = {}
	for _, f in ipairs(generic) do found[internal.listArgKey(f)] = true end
	ok(found.manufacturer and found.product and found.product_variant,
		'and every generic consumer still reaches them as list filters')
end)

battery('product block — a product matches its page, not its display name', function()
	local w = internal.buildWhere({ product = 'boomerang (vekoma product)' }, coastersCfg)
	has(w, 'LIKE "%[[boomerang (vekoma product)]]%"', 'the full target is what is matched')
	has(w, 'LIKE "%[[boomerang (vekoma product)|%"', 'piped form too')
	-- The bare-name alternatives are what merged two manufacturers' AquaTubes
	-- into one option, and what let a short name absorb a longer one.
	hasNot(w, 'LIKE "%[[boomerang (%', 'no bare-name reconnect pattern')
	hasNot(w, 'Product,"") = "boomerang', 'and no bare equality')
end)

battery('product block — with a component table, variant is paired to product', function()
	cargo.reset()
	cargo.setResponder(function(tables)
		if tables == 'Water_Slide_Components' then return { { _pageTitle = 'Colossal Curl' } } end
		return {}
	end)
	internal.buildWhere(
		{ product = 'tornado (proslide product)', product_variant = '45' }, slidesCfg)

	local variantCall
	for _, c in ipairs(cargo.calls) do
		if c.args.where and c.args.where:find('Product_Variant', 1, true) then variantCall = c end
	end
	ok(variantCall, 'the variant lookup ran against the component table')
	-- Both predicates on ONE row. Two title sets intersected would match a slide
	-- running a TORNADO 45 and a TornadoWAVE 60 on product=TORNADO+variant=60,
	-- a component it does not have.
	has(variantCall.args.where, 'Product_Variant = "45"', 'the variant predicate')
	has(variantCall.args.where, 'Product = "tornado (proslide product)"',
		'and the product predicate, in the same where')
end)

battery('product block — without a component table there is nothing to pair on', function()
	local block = productBlock(coastersCfg)
	local variant = block.subFilters[3]
	eq(variant.pairWith, nil, 'no pairing claimed where the data cannot support it')
	eq(variant.table, nil, 'the attraction column is the only source there')
	local w = internal.buildWhere({ product_variant = 'custom' }, coastersCfg)
	has(w, 'Product_Variant', 'and it matches as an ordinary column')
end)

--------------------------------------------------------------------------------
local function slideOptions(args, componentRows, pages)
	cargo.reset()
	cargo.setResponder(function(tables, fields)
		if tables == 'Water_Slide_Components' then return componentRows end
		if tables == 'Water_Slides' and fields == '_pageTitle' then return pages end
		return {}
	end)
	args.config_name = 'waterSlides'
	return AB._options(args)
end

local PAGES = {
	{ _pageTitle = 'Colossal Curl' }, { _pageTitle = 'Tornado Alley' },
	{ _pageTitle = 'Aqua One' },
}

battery('product block — variant options stay hidden until one product is picked', function()
	local rows = {
		{ _pageTitle = 'Colossal Curl', AuxVal = '45' },
		{ _pageTitle = 'Tornado Alley', AuxVal = '60' },
	}
	local json = slideOptions({}, rows, PAGES)
	has(json, '"product_variant":[]', 'no product selected: no variant level')

	json = slideOptions({ product = 'a,b' }, rows, PAGES)
	has(json, '"product_variant":[]', 'two products selected: still nothing readable to show')

	json = slideOptions({ product = 'tornado (proslide product)' }, rows, PAGES)
	eq(optionByValue(json, '45'), 1, 'one product selected: its variants appear')
	eq(optionByValue(json, '60'), 1, 'both of them')
end)

battery('product block — the variant gather is scoped to the chosen product', function()
	slideOptions({ product = 'tornado (proslide product)' },
		{ { _pageTitle = 'Colossal Curl', AuxVal = '45' } }, PAGES)
	local variantCall
	for _, c in ipairs(cargo.calls) do
		if c.fields and c.fields:find('Product_Variant=AuxVal', 1, true) then variantCall = c end
	end
	ok(variantCall, 'the variant option gather ran')
	has(variantCall.args.where, 'Product = "tornado (proslide product)"',
		'and reads only that product\'s component rows')
end)

battery('product block — product options key on the page and label on the name', function()
	local json = slideOptions({}, {
		{ _pageTitle = 'Colossal Curl', AuxVal = '[[TORNADO (ProSlide product)|TORNADO]]' },
		{ _pageTitle = 'Aqua One',      AuxVal = '[[AquaTube (Polin product)|AquaTube]]' },
	}, PAGES)
	eq(optionByValue(json, 'tornado (proslide product)'), 1,
		'the option value is the page, so two same-named products stay apart')
	has(json, '"label":"TORNADO"', 'while the label reads as the wiki does')
	hasNot(json, '"value":"tornado"', 'the stripped form is never the value')
end)

battery('product block — the product gather is not capped at the facet limit', function()
	-- An ordinary facet stops at the 201 commonest values, which is right for a
	-- short vocabulary and wrong for products: Rides holds 2,009 distinct Product
	-- cells, and a product past the cap could not be found even by searching,
	-- because the group searches only what was loaded.
	cargo.reset()
	local call
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Roller_Coasters' and fields:find('Product=ListVal', 1, true) then
			call = args
		end
		return {}
	end)
	AB._options({ config_name = 'coasters' })
	ok(call, 'the product option gather ran')
	ok((call.limit or 0) > 201, 'it asks for more than the general facet cap')
	eq(call.orderBy, '_pageTitle', 'and pages on a total order rather than by count')
end)

--------------------------------------------------------------------------------
-- Regressions from the live Disk'O rows (Rides, 2026-08-20)
--------------------------------------------------------------------------------

-- Product and Product_Variant are list columns, so the module reads one row for
-- each page and counts the pages. The cells below are written the short way,
-- with a count, and this spreads them out into the rows Cargo would give.
local function asPages(cells, column)
	local rows = {}
	for _, cell in ipairs(cells) do
		for _ = 1, cell.Count do
			table.insert(rows, { _pageTitle = 'Ride ' .. (#rows + 1), ListVal = cell[column] })
		end
	end
	return rows
end

local function ridesOptions(args, productCells, variantRows)
	cargo.reset()
	cargo.setResponder(function(tables, fields)
		if tables == 'Rides' and fields:find('Product=ListVal', 1, true) then
			return asPages(productCells, 'Product')
		end
		if tables == 'Rides' and fields:find('Product_Variant=ListVal', 1, true) then
			return asPages(variantRows, 'Product_Variant')
		end
		return {}
	end)
	args.config_name = 'rides'
	return AB._options(args)
end

battery('product options — one product spelled five ways is one option', function()
	-- Every one of these is live on Rides. The fourth carries text OUTSIDE the
	-- link, which used to clean up to "Disk'O (Zamperla product) Coaster" -- an
	-- option naming a page that does not exist, sitting next to the real one.
	local json = ridesOptions({}, {
		{ Product = "[[Disk'O (Zamperla product)]]",                     Count = 1 },
		{ Product = "[[Disk'O (Zamperla product)|Disk'O Coaster (40)]]", Count = 6 },
		{ Product = "[[Disk'O (Zamperla product)|Disk'O]]",              Count = 57 },
		{ Product = "[[Disk'O (Zamperla product)|Disk'O]] Coaster",      Count = 2 },
		{ Product = "[[Disk'O (Zamperla product)|Mega Disk'O (24)]]",    Count = 3 },
	}, {})
	eq(optionByValue(json, "disk'o (zamperla product)"), 69,
		'all five spellings count toward the one product page')
	hasNot(json, "Disk'O (Zamperla product) Coaster",
		'and the trailing free text never becomes a product of its own')
end)

battery('variant options — a variant keeps the parenthetical that names it', function()
	-- "Mega Disk'O (24)" is the variant's name, not a disambiguator. Stripping it
	-- made the option value "mega disk'o", which matched none of the rows it had
	-- just been counted from: pick it, get nothing.
	local json = ridesOptions({ product = "disk'o (zamperla product)" }, {}, {
		{ Product_Variant = "Mega Disk'O (24)", Count = 1 },
	})
	eq(optionByValue(json, "mega disk'o (24)"), 1, 'the whole name is the value')
	has(json, '"label":"Mega Disk\'O (24)"', 'and the label reads as the wiki does')

	-- The round trip is the actual bug: whatever the option offers must be what
	-- the where clause then looks for.
	local w = internal.buildWhere({ product_variant = "mega disk'o (24)" }, coastersCfg)
	has(w, 'Product_Variant HOLDS "mega disk\'o (24)"',
		'and selecting it asks for exactly that value')
end)

battery('_options — a facet does not narrow its own options', function()
	-- Counted with the full where, a single-column facet collapsed to whatever
	-- was ticked: pick Disk'O and every other product vanished, so the only way
	-- to look at a different one was Clear. Every other list branch already
	-- counted with whereWithout; this one did not.
	cargo.reset()
	local productWhere, classWhere
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Rides' and fields:find('Product=ListVal', 1, true) then
			productWhere = args.where
		end
		if tables == 'Rides' and fields:find('Category1,COUNT', 1, true) then
			classWhere = args.where
		end
		return {}
	end)
	AB._options({ config_name = 'rides', product = "disk'o (zamperla product)" })

	hasNot(productWhere, "disk'o", 'the product facet is counted without the product filter')
	eq(productWhere, '_pageNamespace = 0', 'so with nothing else active it sees everything')
	-- ...while every OTHER facet still narrows to the current selection.
	has(classWhere, "disk'o", 'a different facet is still counted with it applied')
end)

battery('product labels — a product is called the same thing whatever is selected', function()
	-- One ride cites the generic ride-type page [[Disk'O]] where the other 90
	-- cite [[Disk'O (Zamperla product)]] -- two real pages, one short name. The
	-- label used to be decided over the options currently on screen, so ticking
	-- Zamperla dropped the generic page from the facet and silently renamed the
	-- product from "Disk'O (Zamperla product)" back to "Disk'O".
	local VOCAB = {
		{ Product = "[[Disk'O (Zamperla product)|Disk'O]]",           Count = 90 },
		{ Product = "[[Disk'O]]",                                     Count = 1  },
		{ Product = "[[Jump Around (Zamperla product)|Jump Around]]", Count = 94 },
	}
	local function labelsFor(args, cells)
		cargo.reset()
		cargo.setResponder(function(tables, fields, queryArgs)
			if tables == 'Rides' and fields:find('Product=ListVal', 1, true) then
				-- The vocabulary is the same gather with nothing filtering it.
				local unfiltered = queryArgs.where == '_pageNamespace = 0'
				return asPages(unfiltered and VOCAB or cells, 'Product')
			end
			return {}
		end)
		args.config_name = 'rides'
		return tostring(AB._options(args))
	end

	local unfiltered = labelsFor({}, VOCAB)
	local filtered   = labelsFor({ manufacturer = 'zamperla' }, {
		{ Product = "[[Disk'O (Zamperla product)|Disk'O]]",           Count = 90 },
		{ Product = "[[Jump Around (Zamperla product)|Jump Around]]", Count = 94 },
	})

	has(unfiltered, '"label":"Disk\'O (Zamperla product)"',
		'ambiguous unfiltered: the full title')
	has(filtered, '"label":"Disk\'O (Zamperla product)"',
		'and still the full title once the other claimant is filtered away')
	eq(optionByValue(unfiltered, "disk'o"), 1, 'with no filter the generic page is offered')
	eq(optionByValue(filtered, "disk'o"), nil, 'and it goes when the filter leaves it nothing')
	has(unfiltered, '"label":"Jump Around"', 'an unambiguous product stays short')
	has(filtered, '"label":"Jump Around"', 'in both states')
end)

battery('product labels — the maker tells same-named products apart', function()
	-- Six makers ship a "Family Coaster". The old rule gave colliding names
	-- their page title -- "(SBF Visa Group product)", "(product)", "(model)",
	-- whatever the title said -- and left the rest bare. Now every product is
	-- its short name, with its maker on a line of its own.
	local function slideOptionsWithMakers(makerRows)
		cargo.reset()
		cargo.setResponder(function(tables, fields)
			if tables == 'Water_Slide_Components' then
				return {
					{ _pageTitle = 'Colossal Curl', AuxVal = '[[AquaTube (Polin product)|AquaTube]]' },
					{ _pageTitle = 'Aqua One',      AuxVal = '[[AquaTube (WhiteWater West product)|AquaTube]]' },
					{ _pageTitle = 'Tornado Alley', AuxVal = '[[Tornado (ProSlide product)|Tornado]]' },
				}
			end
			if tables == 'Water_Slides' and fields == '_pageTitle' then return PAGES end
			if tables == 'Water_Slide_Products' then return makerRows end
			return {}
		end)
		return tostring(AB._options({ config_name = 'waterSlides' }))
	end

	local json = slideOptionsWithMakers({
		{ Page = 'AquaTube (Polin product)',          Manufacturer = '[[Polin]]' },
		{ Page = 'AquaTube (WhiteWater West product)', Manufacturer = '[[WhiteWater West]]' },
		{ Page = 'Tornado (ProSlide product)',         Manufacturer = '[[proSlide]]' },
	})
	hasNot(json, 'Polin product)"', 'no page-title bracket on a colliding product')
	has(json, '"hint":"Polin"', 'Polin names itself underneath')
	has(json, '"hint":"WhiteWater West"', 'and so does WhiteWater West')
	has(json, '"label":"Tornado"', 'an unambiguous product reads the same way')
	has(json, '"hint":"ProSlide"', 'with its maker too, first letter raised')

	-- With no product row behind them the maker cannot separate two options,
	-- so the page titles, unique already, are the fallback.
	json = slideOptionsWithMakers({})
	hasNot(json, '"label":"AquaTube"', 'no maker: the colliding short label is dropped')
	has(json, '"label":"AquaTube (Polin product)"', 'Polin falls back to its title')
	has(json, '"label":"AquaTube (WhiteWater West product)"', 'and so does WhiteWater West')
	has(json, '"label":"Tornado"', 'a name nobody else claims stays short')
end)

battery('redirects — a product cited through one is the product it points at', function()
	-- Live: 28 coasters cite [[Galaxi (product)]], one [[Galaxi (model)]], which
	-- redirects there. It stood as an option of its own, and ticking Galaxi
	-- missed the ride that spelled it the old way.
	local REDIRECTS = {
		{ Title = 'Galaxi (model)',   Target = 'Galaxi (product)' },
		{ Title = 'Galaxi (product)', Target = 'Galaxi (product)' },
	}
	local CELLS = {
		{ Product = '[[Galaxi (product)|Galaxi]]', Count = 28 },
		{ Product = '[[Galaxi (model)|Galaxi]]',   Count = 1  },
	}
	cargo.reset()
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Roller_Coasters' and fields:find('Product=ListVal', 1, true) then
			return asPages(CELLS, 'Product')
		end
		if tables == '_pageData' and fields:find('_pageTitle=Title,_pageNameOrRedirect=PageName', 1, true) then
			-- resolvePageTitles: title -> the page it resolves to
			local out = {}
			for _, r in ipairs(REDIRECTS) do
				if args.where:find("'" .. r.Title .. "'", 1, true) then
					table.insert(out, { Title = r.Title, PageName = r.Target })
				end
			end
			return out
		end
		if tables == '_pageData' then return REDIRECTS end
		return {}
	end)
	local json = tostring(AB._options({ config_name = 'coasters' }))
	eq(optionByValue(json, 'galaxi (product)'), 29, 'the redirect folds into its target')
	eq(optionByValue(json, 'galaxi (model)'), nil, 'and is not an option of its own')

	local w = internal.buildWhere({ product = 'galaxi (product)' }, coastersCfg)
	has(w, '[[galaxi (product)]]', 'selecting it matches the page itself')
	has(w, '[[galaxi (model)]]', 'and the rows citing its redirect')
end)

battery('redirects — a short facet finds redirects to its disambiguated page', function()
	-- A manufacturer option drops the "(…)", so "mack" has to reach redirects
	-- to "Mack (company)" as well as to "Mack".
	cargo.reset()
	local lookup
	cargo.setResponder(function(tables, fields, args)
		if tables == '_pageData' then
			lookup = args.where
			return {
				{ Title = 'Mack Rides GmbH', Target = 'Mack (company)' },
				{ Title = 'Mackay',          Target = 'Mackay (town)' },
			}
		end
		return {}
	end)
	local w = internal.buildWhere({ manufacturer = 'mack' }, coastersCfg)
	has(lookup, '_pageNameOrRedirect LIKE "mack (%"', 'the lookup reaches past the disambiguator')
	has(w, '[[mack rides gmbh]]', 'a redirect to the disambiguated page is matched')
	hasNot(w, 'mackay', 'but only an exact stripped target counts')
end)

--------------------------------------------------------------------------------
-- Variant buckets (design.md 4.4, 4.5)
--------------------------------------------------------------------------------

local function variantOptions(cfgName, declaredVariants, rows)
	cargo.reset()
	local catalogueWhere
	cargo.setResponder(function(tables, fields, args)
		if tables:find('_Product_Variants', 1, true) then
			catalogueWhere = args.where
			return { { N = tostring(declaredVariants) } }
		end
		if tables == 'Rides' and fields:find('Product_Variant=ListVal', 1, true) then
			return asPages(rows, 'Product_Variant')
		end
		if tables == 'Water_Slide_Components' then return rows end
		if tables == 'Water_Slides' and fields == '_pageTitle' then
			return { { _pageTitle = 'A' }, { _pageTitle = 'B' }, { _pageTitle = 'C' } }
		end
		return {}
	end)
	local json = tostring(AB._options({
		config_name = cfgName, product = "disk'o (zamperla product)",
	}))
	return json, catalogueWhere
end

local function optionOrder(json)
	local names = {}
	for chunk in ( json:match('"product_variant":%[.-%]') or '' ):gmatch('{[^{}]*}') do
		table.insert(names, chunk:match('"label":"(.-)"'))
	end
	return table.concat(names, ',')
end

battery('variant buckets — a blank means Unknown when the product declares variants', function()
	local json, where = variantOptions('rides', 9, {
		{ Product_Variant = "Mega Disk'O (24)", Count = 1  },
		{ Product_Variant = 'Custom',           Count = 12 },
		{ Product_Variant = '',                 Count = 90 },
	})
	eq(optionOrder(json), "Mega Disk'O (24),Custom,Unknown",
		'real configurations, then Custom, then the blank')
	eq(optionByValue(json, 'Unknown'), 90, 'the blank keeps its count')
	-- Every product carries a synthesised row with no Variant_Name, so the
	-- question has to be about NAMED variants or every product looks declared.
	has(where, 'Variant_Name IS NOT NULL', 'the catalogue is asked for named variants')
	has(where, 'Parent_Product = "disk\'o (zamperla product)"', 'scoped to the selected product')
end)

battery('variant buckets — a blank means Base when it declares none', function()
	local json = variantOptions('rides', 0, {
		{ Product_Variant = '',       Count = 40 },
		{ Product_Variant = 'Custom', Count = 2  },
	})
	eq(optionOrder(json), 'Custom,Base',
		'one configuration, and the blank IS it')
	-- Only the label moves. The value is what buildWhere matches on, and it has
	-- to keep meaning "no value recorded" in both states.
	eq(optionByValue(json, 'Unknown'), 40, 'the arg value is unchanged')
end)

battery('variant buckets — the blank bucket exists on the component path too', function()
	-- Water_Slides.Product_Variant has three non-empty rows wiki-wide, so for
	-- slides the blank is very nearly the whole facet. The aux gather used to
	-- guard empties away in SQL, which left the level with nothing to show.
	local json = variantOptions('waterSlides', 0, {
		{ _pageTitle = 'A', AuxVal = ''   },
		{ _pageTitle = 'B', AuxVal = ''   },
		{ _pageTitle = 'C', AuxVal = '45' },
	})
	eq(optionOrder(json), '45,Base', 'the recorded variant, then the blank')
	eq(optionByValue(json, 'Unknown'), 2, 'counting the two components with no variant')
end)

battery('variant buckets — selecting the blank asks for an absence', function()
	cargo.reset()
	cargo.setResponder(function(tables)
		if tables == 'Water_Slide_Components' then return { { _pageTitle = 'Colossal Curl' } } end
		return {}
	end)
	internal.buildWhere(
		{ product = 'tornado (proslide product)', product_variant = 'Unknown' }, slidesCfg)
	local call
	for _, c in ipairs(cargo.calls) do
		if c.args.where and c.args.where:find('Product_Variant', 1, true) then call = c end
	end
	ok(call, 'the variant lookup ran')
	has(call.args.where, 'Product_Variant IS NULL OR Product_Variant = ""',
		'matched as the absence it is, never as a row spelled unknown')
	hasNot(call.args.where, 'Product_Variant = "unknown"', 'no literal lookup')
	has(call.args.where, 'Product = "tornado (proslide product)"',
		'and still paired to the product')
end)

--------------------------------------------------------------------------------
-- Pills
--------------------------------------------------------------------------------

local function pillsFor(filter, row)
	cargo.reset()
	cargo.setResponder(function(tables, fields)
		if tables == 'Water_Slides' and fields:find('_pageTitle', 1, true)
			and not fields:find('COUNT', 1, true) then
			return { row }
		end
		return {}
	end)
	local cfg = cfgWith(filter)
	cfg.image = false
	package.preload['Module:AttractionBrowser/Test'] = function() return cfg end
	package.loaded['Module:AttractionBrowser/Test'] = nil
	return AB._query({ config_name = 'test' })
end

battery('_query — a list field renders one pill per member', function()
	local f = {}
	for k, v in pairs(LIST_FILTER) do f[k] = v end
	f.pill = true
	local json = pillsFor(f, {
		_pageTitle = 'Anaconda', Name = 'Anaconda',
		Class = 'Body#Tube', Status = 'operating',
	})
	-- Field by field, never as a whole object: jsonEncode walks a Lua table with
	-- pairs(), so key order inside one object varies between runs.
	has(json, '"label":"Body"', 'the first member is its own pill')
	has(json, '"slug":"body"', 'slugged for the stylesheet')
	has(json, '"label":"Tube"', 'and so is the second')
	has(json, '"slug":"tube"', 'slugged too')
	hasNot(json, 'Body#Tube', 'the joined form never reaches the page')
end)

battery('_query — a plain pill column still normalises its wikilinks', function()
	local json = pillsFor(
		{ type = 'list', columns = { 'Containment' }, label = 'Containment', pill = true },
		{
			_pageTitle = 'Anaconda', Name = 'Anaconda',
			Containment = '[[Enclosed slide|Enclosed]]', Status = 'operating',
		})
	has(json, '"label":"Enclosed slide"', 'the link target still becomes the pill')
end)


--------------------------------------------------------------------------------
-- Past names (History, keyed to a location by LocationOrdering)
--------------------------------------------------------------------------------

-- An attraction config with the past-name wiring the three real ones carry.
local NAME_SEARCH = {
	type = 'search', columns = { 'Name', '_pageTitle', 'Park', 'Owner' },
	historyType = 'name',
}
local function nameCfg()
	return {
		mainTable = 'Roller_Coasters', image = false,
		pastLocations = true, historyTable = 'History', historyByLocation = true,
		filters = { NAME_SEARCH, { type = 'country' } },
	}
end

-- Sand Serpent: opened at a park it has left, renamed there, renamed twice more
-- where it stands now.
local ROW = {
	_pageTitle = 'Sand Serpent', Name = 'Sand Serpent',
	Park = 'Busch Gardens Tampa Bay', Country = 'United States', Status = 'operating',
}
local PAST = {
	_pageTitle = 'Sand Serpent', Ordering = '1', Name = 'Sand Serpent',
	Park = 'Cypress Gardens', State = 'Florida', Country = 'United States',
	Opened = '2004', Closed = '2008',
}
-- Position 1 is the current name and never comes back (Position > 1 in the
-- WHERE); these are the former ones.
local HIST = {
	-- At the current park.
	{ _pageTitle = 'Sand Serpent', Type = 'name', Name = 'Cheetah Chase',
	  Start = '2009', ['End'] = '2011', Position = '2', LocationOrdering = '0' },
	-- At the past one. The name it LEFT with is Past_Locations.Name, so the only
	-- History row here is the one before it.
	{ _pageTitle = 'Sand Serpent', Type = 'name', Name = 'Wild Izzy',
	  Start = '2004', ['End'] = '2006', Position = '2', LocationOrdering = '1' },
}

--- Drive _query with the fixture above, answering each of its reads by table.
--- `titleHits` is what the two title-set lookups (past locations, history)
--- return for the query — the real ones are LIKE matches in SQL.
local function nameQuery(args, opts)
	opts = opts or {}
	cargo.reset()
	cargo.setResponder(function(tables, fields, qargs)
		if tables == '_pageData' then return {} end
		if tables == 'Roller_Coasters' then
			if fields:find('COUNT', 1, true) then return { { Total = '1' } } end
			return { opts.row or ROW }
		end
		if tables == 'Roller_Coaster_Past_Locations' then
			-- The title-set lookup asks for _pageTitle alone.
			if fields == '_pageTitle' then
				return opts.pastHit and { { _pageTitle = 'Sand Serpent' } } or {}
			end
			return opts.past or { PAST }
		end
		if tables == 'History' then
			if fields == '_pageTitle' then
				return opts.histHit and { { _pageTitle = 'Sand Serpent' } } or {}
			end
			local out = {}
			for _, h in ipairs(opts.hist or HIST) do
				if tonumber(h.Position) > 1 then table.insert(out, h) end
			end
			return out
		end
		return {}
	end)
	local cfg = opts.cfg or nameCfg()
	package.preload['Module:AttractionBrowser/Test'] = function() return cfg end
	package.loaded['Module:AttractionBrowser/Test'] = nil
	args.config_name = 'test'
	return AB._query(args)
end

battery('past names — the History lookup is scoped to attraction rows', function()
	cargo.setResponder(function() return {} end)
	internal.buildWhere({ q = 'wild izzy' }, nameCfg())
	local seen
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'History' then seen = c end
	end
	ok(seen, 'the search asks History for titles')
	has(seen.args.where, 'Type IN ("name")', 'for name spells')
	has(seen.args.where, 'Name LIKE "%wild izzy%"', 'matching the query')
	has(seen.args.where, 'LocationOrdering >= 0',
		'and only the rows an attraction wrote — parks share the table')
	has(seen.args.where, 'Position > 1',
		'and only FORMER ones: Position 1 is the current name, which History now'
		.. ' holds for every attraction on the wiki')
end)

battery('past names — a park config leaves the History lookup unscoped', function()
	cargo.setResponder(function() return {} end)
	internal.buildWhere({ q = 'camelot' }, {
		mainTable = 'Amusement_Parks', historyTable = 'History',
		filters = { { type = 'search', columns = { 'Name' }, historyType = 'name' } },
	})
	local seen
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'History' then seen = c end
	end
	hasNot(seen.args.where, 'LocationOrdering',
		'park rows never carry the column, so testing it would return nothing')
	has(seen.args.where, 'Position > 1', 'former names either way')
end)

battery('past names — the row fetch groups by location', function()
	nameQuery({ q = 'wild izzy' }, { histHit = true })
	local seen
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'History' and c.fields ~= '_pageTitle' then seen = c end
	end
	has(seen.fields, 'LocationOrdering', 'the column is read')
	has(seen.args.groupBy, 'LocationOrdering',
		'and grouped on — without it two locations collapse on a shared Position')
end)

battery('past names — a former name at the current park is a rename, not a move', function()
	local json = nameQuery({ q = 'cheetah chase' }, { histHit = true })
	has(json, 'named Cheetah Chase (2009\226\128\1472011)', 'the line says what it was called')
	has(json, '"isRenamedMatch":true', 'and the row is tagged renamed')
	has(json, '"isFormerlyMatch":false', 'but not relocated: it has not moved for this')
end)

battery('past names — a former name at a former park is both', function()
	local json = nameQuery({ q = 'wild izzy' }, { histHit = true })
	has(json, 'Cypress Gardens, Florida, United States (2004\226\128\1472008) as Wild Izzy',
		'the name hangs off the location it was carried at')
	has(json, '"isRenamedMatch":true', 'renamed')
	has(json, '"isFormerlyMatch":true', 'and relocated — the two halves of the same hit')
	hasNot(json, 'Cheetah Chase', 'the name it never matched stays off the line')
end)

battery('past names — the name it left with is named too', function()
	-- No History row for the past location: the only name there is the one
	-- Past_Locations.Name stores, and it is still not what the ride is called now.
	local json = nameQuery({ q = 'cypress' }, {
		pastHit = true, hist = {},
		past = { { _pageTitle = 'Sand Serpent', Ordering = '1', Name = 'Wild Izzy',
			Park = 'Cypress Gardens', Country = 'United States',
			Opened = '2004', Closed = '2008' } },
	})
	has(json, 'as Wild Izzy', 'a park hit still says what it was called there')
	has(json, '"isFormerlyMatch":true', 'relocated')
	has(json, '"isRenamedMatch":false', 'but the query found the park, not the name')
end)

battery('past names — a location it never changed name at says nothing extra', function()
	local json = nameQuery({ q = 'cypress' }, {
		pastHit = true, hist = {},
		past = { { _pageTitle = 'Sand Serpent', Ordering = '1', Name = 'Sand Serpent',
			Park = 'Cypress Gardens', Country = 'United States',
			Opened = '2004', Closed = '2008' } },
	})
	hasNot(json, 'as Sand Serpent', '"as" what it is already called is noise')
end)

battery('past names — a hit on the current name is neither', function()
	local json = nameQuery({ q = 'sand serpent' }, {})
	has(json, '"isRenamedMatch":false', 'not renamed')
	has(json, '"isFormerlyMatch":false', 'not relocated')
end)

battery('past names — a chain of names at one location reads oldest first', function()
	local json = nameQuery({ q = 'wild izzy' }, {
		histHit = true,
		past = { { _pageTitle = 'Sand Serpent', Ordering = '1', Name = 'Sand Adder',
			Park = 'Cypress Gardens', Country = 'United States',
			Opened = '2004', Closed = '2008' } },
		hist = {
			{ _pageTitle = 'Sand Serpent', Type = 'name', Name = 'Izzy Twister',
			  Position = '2', LocationOrdering = '1' },
			{ _pageTitle = 'Sand Serpent', Type = 'name', Name = 'Wild Izzy',
			  Position = '3', LocationOrdering = '1' },
		},
	})
	has(json, 'as Wild Izzy, then Izzy Twister, then Sand Adder',
		'Position runs newest-first; the sentence runs the way it happened, and'
		.. ' Past_Locations.Name closes the chain')
end)

battery('past names — a park found by its old name is renamed, not relocated', function()
	-- The parks browser has read History for a while; what it did with a hit was
	-- call the park "Relocated", the one tag a park can never earn.
	cargo.reset()
	cargo.setResponder(function(tables, fields)
		if tables == '_pageData' then return {} end
		if tables == 'Amusement_Parks' then
			if fields:find('COUNT', 1, true) then return { { Total = '1' } } end
			return { { _pageTitle = 'Camelot Theme Park', Name = 'Camelot Theme Park',
				Country = 'United Kingdom', Status = 'defunct' } }
		end
		if tables == 'History' then
			if fields == '_pageTitle' then return { { _pageTitle = 'Camelot Theme Park' } } end
			return { { _pageTitle = 'Camelot Theme Park', Type = 'name',
				Name = 'Camelot Rheged', Start = '2010', ['End'] = '2012', Position = '2' } }
		end
		return {}
	end)
	local cfg = { mainTable = 'Amusement_Parks', image = false,
		pastLocations = false, historyTable = 'History',
		filters = { { type = 'search', columns = { 'Name' }, historyType = 'name' } } }
	package.preload['Module:AttractionBrowser/Test'] = function() return cfg end
	package.loaded['Module:AttractionBrowser/Test'] = nil
	local json = AB._query({ config_name = 'test', q = 'rheged' })
	has(json, 'named Camelot Rheged', 'the former name is on the line')
	has(json, '"isRenamedMatch":true', 'renamed')
	has(json, '"isFormerlyMatch":false', 'and a park does not relocate')
end)

battery('past names — with no query the former names still stand alone', function()
	-- A country filter and nothing else: every former spell shows, as it always has.
	local json = nameQuery({ country = 'United States' }, {})
	has(json, 'named Cheetah Chase', 'the current-park name is its own clause')
	has(json, 'as Wild Izzy', 'the past-park one hangs off its location')
end)

battery('country — the re-check folds case, as the WHERE does', function()
	-- The Ships page linked ?country=ship. SQL matched every Country=Ship park
	-- and a case-sensitive == then tagged each one "Relocated".
	cargo.reset()
	cargo.setResponder(function(tables, fields)
		if tables == 'Amusement_Parks' then
			if fields:find('COUNT', 1, true) then return { { Total = '1' } } end
			return { { _pageTitle = 'Carnival Breeze', Name = 'Carnival Breeze',
				Country = 'Ship', Status = 'operating' } }
		end
		return {}
	end)
	local cfg = { mainTable = 'Amusement_Parks', image = false, pastLocations = false,
		filters = { { type = 'country' } } }
	package.preload['Module:AttractionBrowser/Test'] = function() return cfg end
	package.loaded['Module:AttractionBrowser/Test'] = nil
	local json = AB._query({ config_name = 'test', country = 'ship' })
	has(json, '"isFormerlyMatch":false', 'a ship at sea has not relocated')

	json = nameQuery({ country = 'united states' }, {})
	has(json, '"isFormerlyMatch":false', 'nor has a coaster in its own country')
	has(json, 'Cypress Gardens', 'and a past spell still passes the folded filter')
end)

--------------------------------------------------------------------------------
-- Search scope. A free-text query reaches past names and past locations as well
-- as current ones, and until there was a control for it a search for a park
-- opened on the rides that had LEFT it, with no way to say otherwise.
--------------------------------------------------------------------------------

battery('search scope — the default admits past spells, as it always has', function()
	cargo.setResponder(function(tables, fields)
		if tables == 'History' and fields == '_pageTitle' then
			return { { _pageTitle = 'Sand Serpent' } }
		end
		return {}
	end)
	local w = internal.buildWhere({ q = 'cypress' }, nameCfg(), '"Sand Serpent"')
	has(w, 'Name LIKE "%cypress%"', 'the current row is still tested')
	has(w, '_pageTitle IN (', 'and the past-spell title sets are unioned in')
end)

battery('search scope — current asks nothing about the past', function()
	cargo.reset()
	cargo.setResponder(function() return {} end)
	-- The past-location title list is passed in anyway: a caller that forgets to
	-- withhold it must not quietly reinstate the hits the reader asked to lose.
	local w = internal.buildWhere({ q = 'cypress', q_scope = 'current' },
		nameCfg(), '"Sand Serpent"')
	has(w, 'Name LIKE "%cypress%"', 'the current row is all that is tested')
	hasNot(w, '_pageTitle IN (', 'no title set reaches the clause')
	for _, c in ipairs(cargo.calls) do
		ok(c.tables ~= 'History',
			'and History is not read at all — the work is skipped, not discarded')
	end
end)

battery('search scope — formerly keeps only what a past spell explains', function()
	cargo.setResponder(function(tables, fields)
		if tables == 'History' and fields == '_pageTitle' then
			return { { _pageTitle = 'Sand Serpent' } }
		end
		return {}
	end)
	local w = internal.buildWhere({ q = 'cypress', q_scope = 'formerly' },
		nameCfg(), '"Sand Serpent"')
	has(w, '_pageTitle IN (', 'the title sets are the whole of the clause')
	has(w, '(Name IS NULL OR Name NOT LIKE "%cypress%")',
		'and a row that still matches is subtracted -- null-safely, because'
		.. ' NOT (Name LIKE ...) is NULL on a row with no Name, and those are'
		.. ' exactly the sparse rows this scope exists to surface')
end)

battery('search scope — formerly with nothing former returns nothing', function()
	cargo.setResponder(function() return {} end)
	local w = internal.buildWhere({ q = 'cypress', q_scope = 'formerly' }, nameCfg())
	has(w, '1=0', 'not the unfiltered list')
end)

battery('search scope — an unknown value is the default, not an error', function()
	cargo.setResponder(function() return {} end)
	local w = internal.buildWhere({ q = 'cypress', q_scope = 'nonsense' },
		nameCfg(), '"Sand Serpent"')
	has(w, '_pageTitle IN (', 'a URL carrying junk browses as if it carried nothing')
end)

battery('search scope — the still-matching rows are ranked first', function()
	-- The reported fault: past-spell hits tied with everything else on all four
	-- name terms, so the alphabet chose the top of the page.
	cargo.reset()
	nameQuery({ q = 'cypress', sort = 'relevance' }, { pastHit = true })
	local seen
	for _, c in ipairs(cargo.calls) do
		if c.tables == 'Roller_Coasters' and c.args.orderBy then seen = c.args.orderBy end
	end
	ok(seen, 'the results read carries an ORDER BY')
	local current = seen:find('Name LIKE "%cypress%"', 1, true)
	local exact   = seen:find('(_pageTitle = "cypress")', 1, true)
	ok(current and exact and current < exact,
		'"does this still match" outranks every term a past hit ties on')
end)

battery('search scope — the counts partition the results', function()
	-- 'formerly' subtracts the rows that still match, so current + formerly is
	-- the whole set and `both` need not be a third read.
	cargo.reset()
	cargo.setResponder(function(tables, fields, qargs)
		-- The bare total only. The country facet asks for a count too, and it
		-- asks for Country alongside it.
		if tables == 'Roller_Coasters' and fields == 'COUNT(DISTINCT _pageID)=Total' then
			-- Tell the two scopes apart by the clause each one built.
			if (qargs.where or ''):find('NOT LIKE', 1, true) then return { { Total = '3' } } end
			return { { Total = '14' } }
		end
		-- Something former to find, or 'formerly' is 1=0 and the two scopes
		-- cannot be told apart.
		if tables == 'Roller_Coaster_Past_Locations' and fields == '_pageTitle' then
			return { { _pageTitle = 'All American Triple Loop' } }
		end
		return {}
	end)
	package.preload['Module:AttractionBrowser/Test'] = function() return nameCfg() end
	package.loaded['Module:AttractionBrowser/Test'] = nil
	local json = AB._options({ config_name = 'test', q = 'flamingo land' })
	has(json, '"searchScopeCounts"', 'the control gets its counts')
	has(json, '"current":14', 'still there')
	has(json, '"formerly":3', 'and gone')
	has(json, '"both":17', 'the sum, not a third query')
end)

battery('search scope — no query, no counts', function()
	cargo.setResponder(function() return {} end)
	package.preload['Module:AttractionBrowser/Test'] = function() return nameCfg() end
	package.loaded['Module:AttractionBrowser/Test'] = nil
	local json = AB._options({ config_name = 'test' })
	hasNot(json, 'searchScopeCounts',
		'with the box empty the search reaches nothing past to offer')
end)

--------------------------------------------------------------------------------
battery('histogramWidth — nice widths, whole numbers preferred', function()
	local hw = internal.histogramWidth
	local function bars(mn, mx, w) return math.floor(mx / w) - math.floor(mn / w) + 1 end

	-- Live Roller_Coasters bounds, 2026-08-31.
	eq(hw(1.6, 225.55, false), 10, 'height: metres in tens')
	eq(hw(6, 250, false), 10, 'speed')
	eq(hw(10, 4300, false), 200, 'track length')
	eq(hw(20, 121.5, false), 5, 'drop angle')
	eq(hw(1842, 2027, true), 10, 'opened: decades')

	-- The whole-number rule. 0-14 inversions is 15 good bars at width 1;
	-- narrowest-that-fits alone chose 0.5 and drew seven empty bars by
	-- construction.
	eq(hw(0, 14, false), 1, 'inversions stay whole')
	eq(hw(1, 30, false), 1, 'number of slides stays whole')
	-- Genuinely fractional data still gets a fractional width: whole numbers
	-- would leave two bars, which is fewer than MIN_HIST_BUCKETS.
	eq(hw(0.2, 1.4, false), 0.05, 'a sub-unit span reaches below 1')
	-- A date never does, however narrow.
	eq(hw(2019, 2024, true), 1, 'six years is six bars, not sixty tenths')

	for _, c in ipairs({ { 1.6, 225.55 }, { 6, 250 }, { 10, 4300 }, { 20, 121.5 },
			{ 0, 14 }, { 1, 30 }, { 0.2, 1.4 } }) do
		local n = bars(c[1], c[2], hw(c[1], c[2], false))
		ok(n >= 2 and n <= 32, 'bar count in range for ' .. c[1] .. '..' .. c[2] .. ' (got ' .. n .. ')')
	end

	eq(hw(5, 5, false), nil, 'no span, no histogram')
	eq(hw(nil, 10, false), nil, 'no bounds, no histogram')
end)

--------------------------------------------------------------------------------
battery('rangeBoundExpr — the comparable column, never the display one', function()
	eq(internal.rangeBoundExpr({ column = 'Height', metricColumn = 'Height_Metric' }),
		'Height_Metric', 'metric column wins')
	eq(internal.rangeBoundExpr({ column = 'Track_Inversions' }),
		'Track_Inversions', 'no metric column, no rewrite')
	eq(internal.rangeBoundExpr({ column = 'Opened', fieldType = 'date' }),
		'YEAR(Opened)', 'a date field is bounded on its year')
end)

--------------------------------------------------------------------------------
battery('options — the histogram comes back dense, and from outside its own cut', function()
	local histWhere, histFields, histGroup
	cargo.setResponder(function(tables, fields, args)
		if fields:find('MIN(', 1, true) then
			return { { Min_Height = '1.6', Max_Height = '225.55', Total = '4004' } }
		end
		if fields:find('=Bucket', 1, true) then
			histWhere, histFields, histGroup = args.where, fields, args.groupBy
			-- Buckets 0, 2 and 22 occupied; 1 and everything between 3 and 21 empty.
			return { { Bucket = '0', Count = '457' }, { Bucket = '2', Count = '424' },
				{ Bucket = '22', Count = '1' } }
		end
		return {}
	end)
	local cfg = { mainTable = 'Roller_Coasters', image = false, filters = { {
		type = 'range', column = 'Height', label = 'Height',
		metricColumn = 'Height_Metric', unitSuffix = { metric = 'm', imperial = 'ft' },
	} } }
	package.preload['Module:AttractionBrowser/Test'] = function() return cfg end
	package.loaded['Module:AttractionBrowser/Test'] = nil

	local json = AB._options({ config_name = 'test', height_min = '50', height_max = '100' })

	has(histFields, 'FLOOR(Height_Metric/10)=Bucket', 'bucketed on the metric column')
	eq(histGroup, 'FLOOR(Height_Metric/10)', 'and grouped on the same expression')
	hasNot(histWhere, 'Height_Metric >=', 'the range does not narrow its own histogram')
	has(histWhere, 'Height_Metric IS NOT NULL', 'rows with no height are not a bucket')

	has(json, '"start":0', 'first bucket edge is a multiple of the width, not the minimum')
	has(json, '"width":10', 'the chosen width travels with the counts')
	-- 23 buckets, 0..22, zeros filled in: a gap in the distribution is a fact
	-- the chart has to draw, not a bucket the gadget has to rediscover.
	has(json, '"counts":[457,0,424,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1]',
		'counts are dense and index-aligned')
	hasNot(json, '"integral"', 'a metric column is not integral')
end)

--------------------------------------------------------------------------------
battery('options — whether a column is whole is measured, not declared', function()
	-- Inversions bucketed at width 1 hold exactly one value each, so the bar has
	-- to name itself "1" and not "1-2". Nothing in the config says the column is
	-- an integer, so the bounds query asks the data: MAX(x - FLOOR(x)) is 0 when
	-- every value is whole. Live 2026-08-31: 0 for Track_Inversions, 0.9 for
	-- Angle.
	local function optionsFor(filter, frac)
		cargo.reset()
		cargo.setResponder(function(tables, fields, args)
			if fields:find('MIN(', 1, true) then
				local col = filter.column
				return { { ['Min_' .. col] = '0', ['Max_' .. col] = '14',
					['Frac_' .. col] = frac } }
			end
			if fields:find('=Bucket', 1, true) then
				return { { Bucket = '0', Count = '9' } }
			end
			return {}
		end)
		local cfg = { mainTable = 'Roller_Coasters', image = false, filters = { filter } }
		package.preload['Module:AttractionBrowser/Test'] = function() return cfg end
		package.loaded['Module:AttractionBrowser/Test'] = nil
		return AB._options({ config_name = 'test' })
	end

	local whole = optionsFor(
		{ type = 'range', column = 'Track_Inversions', label = 'Inversions' }, '0')
	has(whole, '"integral":true', 'a whole-numbered column says so')
	has(whole, '"width":1', 'and is never cut finer than one of whatever it counts')

	local fractional = optionsFor(
		{ type = 'range', column = 'Angle', label = 'Steepest Drop' }, '0.9')
	hasNot(fractional, '"integral"', 'a column carrying 121.5 does not')
end)

--------------------------------------------------------------------------------
battery('options — bounds answer from outside the range\'s own selection', function()
	-- The bug the histogram made unmissable: bounds took the full where, so
	-- setting Height 50-100 moved the bounds to 50-100, and 20 could no longer be
	-- typed into a box that clamps to them. Clear was the only way back out.
	local boundWheres = {}
	cargo.setResponder(function(tables, fields, args)
		if fields:find('MIN(', 1, true) then
			table.insert(boundWheres, args.where)
			return { { Min_Height = '1.6', Max_Height = '225.55' } }
		end
		return {}
	end)
	local cfg = { mainTable = 'Roller_Coasters', image = false, filters = { {
		type = 'range', column = 'Height', label = 'Height', metricColumn = 'Height_Metric',
	} } }
	package.preload['Module:AttractionBrowser/Test'] = function() return cfg end
	package.loaded['Module:AttractionBrowser/Test'] = nil

	AB._options({ config_name = 'test', height_min = '50', height_max = '100' })
	eq(#boundWheres, 1, 'one MIN/MAX query')
	hasNot(boundWheres[1], 'Height_Metric >=', 'and it does not carry the range it is bounding')
end)

--------------------------------------------------------------------------------
battery('options — histogram = false opts a filter out', function()
	local histCalls = 0
	cargo.setResponder(function(tables, fields, args)
		if fields:find('MIN(', 1, true) then
			return { { Min_Opened = '1842', Max_Opened = '2027' } }
		end
		if fields:find('=Bucket', 1, true) then histCalls = histCalls + 1 end
		return {}
	end)
	local cfg = { mainTable = 'Roller_Coasters', image = false, filters = { {
		type = 'range', column = 'Opened', label = 'Opened', fieldType = 'date',
		histogram = false,
	} } }
	package.preload['Module:AttractionBrowser/Test'] = function() return cfg end
	package.loaded['Module:AttractionBrowser/Test'] = nil

	local json = AB._options({ config_name = 'test' })
	eq(histCalls, 0, 'no bucket query is run')
	has(json, '"histograms":[]', 'and nothing is sent -- an empty map, as the other facet maps encode')
end)

--------------------------------------------------------------------------------
battery('moved — past locations as an ID list, counted per option', function()
	internal.resetMovedIds()
	local stintCalls = 0
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Roller_Coaster_Past_Locations' and fields == '_pageID=ID' then
			stintCalls = stintCalls + 1
			return { { ID = '17716' }, { ID = '22735' } }
		end
		if fields == 'COUNT(DISTINCT _pageID)=Count' then
			if (args.where or ''):find('_pageID NOT IN (17716,22735)', 1, true) then return { { Count = '134' } } end
			if (args.where or ''):find('_pageID IN (17716,22735)', 1, true) then return { { Count = '119' } } end
		end
		return {}
	end)
	local cfg = { mainTable = 'Rides', pastLocations = true, filters = { { type = 'moved' } } }
	has(internal.buildWhere({ moved = 'yes' }, cfg), '_pageID IN (17716,22735)', 'has moved: a past location')
	has(internal.buildWhere({ moved = 'no' }, cfg), '_pageID NOT IN (17716,22735)', 'never moved: none')
	hasNot(internal.buildWhere({ moved = 'maybe' }, cfg), '_pageID', 'anything else is no filter')
	hasNot(internal.buildWhere({}, cfg), '_pageID IN', 'and no argument is no filter')
	has(internal.buildWhere({ moved = 'yes' }, { mainTable = 'Amusement_Parks', filters = {} }), '1=0',
		'a table with no past locations has nothing that moved')
	eq(stintCalls, 1, 'the past-location IDs are read once per #invoke')

	package.preload['Module:AttractionBrowser/Test'] = function() return cfg end
	package.loaded['Module:AttractionBrowser/Test'] = nil
	local json = AB._options({ config_name = 'test', moved = 'yes' })
	has(json, '"movedCounts":{', 'the options carry both counts')
	has(json, '"yes":119', 'has moved, counted without its own choice')
	has(json, '"no":134', 'never moved, likewise')
end)

battery('photo — own image or a documented one, counted per option', function()
	require('Module:ImageGallery/data')._resetPhotographed()
	local idCalls, idArgs = 0, nil
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Images=I,_pageData=PD,Rides=M' and fields == 'M._pageID=ID' then
			idCalls = idCalls + 1
			idArgs = args
			return { { ID = '501' }, { ID = '502' } }
		end
		if fields == 'COUNT(DISTINCT _pageID)=Count' then
			local w = args.where or ''
			if w:find('_pageID NOT IN (501,502)', 1, true) then return { { Count = '40' } } end
			if w:find('_pageID IN (501,502)', 1, true) then return { { Count = '60' } } end
		end
		return {}
	end)
	local cfg = { mainTable = 'Rides', image = { column = 'Image' }, filters = { { type = 'photo' } } }
	has(internal.buildWhere({ photo = 'yes' }, cfg),
		'((Image IS NOT NULL AND Image != "") OR _pageID IN (501,502))',
		'with a photo: its own, or a documented one')
	has(internal.buildWhere({ photo = 'no' }, cfg),
		'((Image IS NULL OR Image = "") AND _pageID NOT IN (501,502))',
		'without: neither')
	hasNot(internal.buildWhere({ photo = 'maybe' }, cfg), '_pageID', 'anything else is no filter')
	hasNot(internal.buildWhere({}, cfg), 'Image IS', 'and no argument is no filter')
	eq(idCalls, 1, 'the documented-photo IDs are read once per #invoke')
	has(idArgs.join, 'I.Attraction HOLDS PD._pageName', 'an attraction is joined through Attraction')
	has(idArgs.where, '(M.Image IS NULL OR M.Image = "")', 'only pages the column leaves empty')
	has(idArgs.where, 'M._pageID IS NOT NULL', 'with the third table\'s phantoms dropped')

	has(internal.buildWhere({ photo = 'yes' }, { mainTable = 'Rides', image = false, filters = {} }), '1=0',
		'a table with no image column has no photos')

	package.preload['Module:AttractionBrowser/Test'] = function() return cfg end
	package.loaded['Module:AttractionBrowser/Test'] = nil
	local json = AB._options({ config_name = 'test', photo = 'no' })
	has(json, '"photoCounts":{', 'the options carry both counts')
	has(json, '"yes":60', 'with a photo, counted without its own choice')
	has(json, '"no":40', 'without, likewise')
end)

battery('photo — a park is joined through Park, photos of the park only', function()
	require('Module:ImageGallery/data')._resetPhotographed()
	local idArgs
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Images=I,_pageData=PD,Amusement_Parks=M' then idArgs = args; return {} end
		return {}
	end)
	local cfg = { mainTable = 'Amusement_Parks', image = { column = 'Image', subject = 'park' }, filters = {} }
	-- No documented-only parks: the clause is the column alone.
	eq(internal.photoClause('yes', cfg), '(Image IS NOT NULL AND Image != "")', 'the column alone')
	has(idArgs.join, 'I.Park = PD._pageName', 'joined through Park')
	has(idArgs.where, 'I.Type HOLDS "Park"', 'photos of the park')
end)

battery('photo — a config without an image column drops the control', function()
	local cfg = { mainTable = 'Rides', filters = { { type = 'photo' }, { type = 'status' } } }
	package.preload['Module:AttractionBrowser/Noimage'] = function() return cfg end
	package.loaded['Module:AttractionBrowser/Noimage'] = nil
	local json = AB.getConfig({ args = { config_name = 'noimage' } })
	hasNot(json, '"photo"', 'no Photo control')
	has(json, '"status"', 'the rest stay')
	for _, name in ipairs({ 'Coasters', 'Rides', 'WaterSlides' }) do
		local found
		for _, f in ipairs(require('Module:AttractionBrowser/' .. name).filters) do
			if f.type == 'photo' then found = f end
		end
		ok(found ~= nil, name .. ' offers the Photo control')
	end
end)

battery('opening — every type offers it, as the year pages link it', function()
	for _, name in ipairs({ 'Coasters', 'Rides', 'WaterSlides' }) do
		local cfg = require('Module:AttractionBrowser/' .. name)
		local found
		for _, f in ipairs(cfg.filters) do
			if f.type == 'range' and f.column == 'Opening' then found = f end
		end
		ok(found and found.fieldType == 'date' and found.sort, name .. ' has a sortable Opening range')
		local where = internal.buildWhere({ opening_min = '2027', opening_max = '2027' },
			{ mainTable = cfg.mainTable, filters = { found } })
		has(where, 'YEAR(Opening) >= 2027', name .. ': announced from 2027')
		has(where, 'YEAR(Opening) <= 2027', name .. ': to 2027')
	end
end)

--------------------------------------------------------------------------------
print(string.format('\n%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
