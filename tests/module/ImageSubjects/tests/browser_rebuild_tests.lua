-- The 2026-10 attraction-table rebuild (migration/rebuild-2026-10.md), as it
-- stands contracted: every consumer speaks the new schema, with no switch.
--
-- Run from the harness root:  lua5.4 tests/browser_rebuild_tests.lua
local H = require('bootstrap')
local cargo = H.cargo

package.preload['Module:AttractionBrowser'] = function()
	return assert(loadfile('../AttractionBrowser.lua'))()
end
for _, name in ipairs({ 'WaterSlides', 'Coasters', 'Rides' }) do
	package.preload['Module:AttractionBrowser/' .. name] = function()
		return assert(loadfile('../AttractionBrowser/' .. name .. '.lua'))()
	end
end

local AB          = require('Module:AttractionBrowser')
local internal    = AB._internal
local Travelling  = require('Module:Travelling')
local schema      = require('Module:ProductSchema')

local passed, failed = 0, 0
local function ok(cond, msg)
	if cond then passed = passed + 1 else failed = failed + 1; print('  FAIL: ' .. tostring(msg)) end
end
local function eq(a, b, msg)
	if a == b then passed = passed + 1
	else failed = failed + 1
		print(string.format('  FAIL: %s\n    expected: %s\n    got:      %s', tostring(msg), tostring(b), tostring(a)))
	end
end
local function has(s, needle, msg)
	ok(s and s:find(needle, 1, true) ~= nil, msg .. '\n    looked for: ' .. needle .. '\n    in: ' .. tostring(s))
end
local function hasNot(s, needle, msg)
	ok(not (s and s:find(needle, 1, true)), msg .. '\n    should not contain: ' .. needle .. '\n    in: ' .. tostring(s))
end
local function battery(name, fn)
	print('== ' .. name)
	cargo.reset()
	fn()
end

--- A fresh config: listField and productList are decided when it loads.
local function config(name)
	package.loaded['Module:AttractionBrowser/' .. name] = nil
	return require('Module:AttractionBrowser/' .. name)
end

--------------------------------------------------------------------------------

battery('Travelling.clause — the stored answer', function()
	eq(Travelling.clause('Roller_Coasters'), 'LocationKind = "travelling"', 'coasters')
	eq(Travelling.clause('Rides'), 'LocationKind = "travelling"', 'rides')
	eq(Travelling.clause('Water_Slides'), nil, 'a table the rule never applied to is unchanged')
end)

battery('ProductSchema — every attraction table is a list', function()
	for _, t in ipairs({ 'Roller_Coasters', 'Rides', 'Water_Slides' }) do
		eq(schema.productIsList(t), true, t .. ': queried as a list')
	end
end)

battery('browser product filter — HOLDS LIKE on the list', function()
	local w = internal.buildWhere({ product = 'Boomerang (Vekoma product)' }, config('Coasters'))
	has(w, 'Product HOLDS LIKE "%[[Boomerang (Vekoma product)]]%"', 'link form, per member')
	has(w, 'Product HOLDS LIKE "%[[Boomerang (Vekoma product)|%"', 'piped link form')
	hasNot(w, 'COALESCE(Product', 'no function may wrap a list field')

	w = internal.buildWhere({ product = 'Unknown' }, config('Coasters'))
	has(w, 'Product HOLDS NOT LIKE "%"', 'Unknown is "holds nothing"')

	w = internal.buildWhere({ product = 'Boomerang (Vekoma product)', product_variant = 'Standard' }, config('Coasters'))
	has(w, 'Product_Variant HOLDS "Standard"', 'the variant level is a list too')
	hasNot(w, 'COALESCE(Product_Variant', 'and unwrapped')
end)

battery('browser restraints and material', function()
	local w = internal.buildWhere({ restraints = 'Lap-bars' }, config('Coasters'))
	has(w, 'Restraints HOLDS "Lap-bars"', 'HOLDS, so a two-restraint car matches either')
	w = internal.buildWhere({ material = 'Wooden' }, config('Coasters'))
	has(w, 'COALESCE(Track_Material,"") = "Wooden"', 'material reads its own column')
	hasNot(w, 'Category1', 'and not the type slots')
end)

local function optionByValue(json, value)
	for chunk in json:gmatch('{[^{}]*}') do
		if chunk:find('"value":"' .. value .. '"', 1, true) then
			return tonumber(chunk:match('"count":(%d+)'))
		end
	end
	return nil
end

battery('browser product options — a list is read per page, never grouped on', function()
	config('Coasters')
	local grouped = false
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Roller_Coasters' and fields:find('Product=ListVal', 1, true) then
			return {
				{ _pageTitle = 'A', ListVal = '[[Boomerang (Vekoma product)|Boomerang]]#[[SLC (Vekoma product)|SLC]]' },
				{ _pageTitle = 'B', ListVal = '[[Boomerang (Vekoma product)|Boomerang]]' },
				{ _pageTitle = 'C', ListVal = '' },
			}
		end
		if tables == 'Roller_Coasters' and (args.groupBy or '') == 'Product' then grouped = true end
		return {}
	end)
	local json = AB._options({ config_name = 'coasters' })
	ok(not grouped, 'no GROUP BY on the list field')
	-- Option values are the lower-cased link target, as on the string path.
	eq(optionByValue(json, 'boomerang (vekoma product)'), 2, 'a product counts its pages')
	eq(optionByValue(json, 'slc (vekoma product)'), 1, 'the second member of a list counts too')
end)

-- Coasters and rides have one variant slot for the whole page: it belongs to a
-- product only beside exactly one product, and only when it is one variant.
-- 'Two' has a variant beside two products, 'Pair' has two variants.
local function unpairedResponder(variantCells)
	cargo.setResponder(function(tables, fields, args)
		if tables == 'Roller_Coasters__Product' and args.having == 'COUNT(*) > 1' then
			return { { Row = '11' } }
		end
		if tables == 'Roller_Coasters__Product_Variant' and args.having == 'COUNT(*) > 1' then
			return { { Row = '12' } }
		end
		if tables == 'Roller_Coasters' and fields == '_pageTitle' then
			local where = args.where or ''
			if where:find('_ID IN (11)', 1, true) and where:find('Product_Variant HOLDS LIKE "%"', 1, true) then
				return { { _pageTitle = 'Two' } }
			end
			if where:find('_ID IN (12)', 1, true) then return { { _pageTitle = 'Pair' } } end
		end
		if variantCells and tables == 'Roller_Coasters' and fields:find('Product_Variant=ListVal', 1, true) then
			return variantCells
		end
		return {}
	end)
end

battery('browser variant filter — a variant pairs with one product only', function()
	internal.resetUnpaired()
	unpairedResponder()
	local args = { product = 'Boomerang (Vekoma product)', product_variant = 'Custom' }
	local w = internal.buildWhere(args, config('Coasters'))
	has(w, 'Product_Variant HOLDS "Custom"', 'a named variant still matches by HOLDS')
	has(w, ') AND _pageTitle NOT IN (\'Pair\',\'Two\'))',
		'and skips the pages it cannot be paired on')

	args.product_variant = 'Unknown'
	w = internal.buildWhere(args, config('Coasters'))
	has(w, '(Product_Variant HOLDS NOT LIKE "%" OR _pageTitle IN (\'Pair\',\'Two\'))',
		'and Unknown takes them')

	-- Slides pair through their component table and never need the set.
	internal.resetUnpaired()
	cargo.reset()
	unpairedResponder()
	internal.buildWhere({ product = 'TORNADO (ProSlide product)', product_variant = 'Custom' },
		config('WaterSlides'))
	local asked = false
	for _, c in ipairs(cargo.calls) do
		if c.tables:find('__Product', 1, true) then asked = true end
	end
	ok(not asked, 'water slides never read the list helper tables')
end)

battery('browser variant options — an unpaired variant counts as Unknown', function()
	internal.resetUnpaired()
	config('Coasters')
	unpairedResponder({
		{ _pageTitle = 'One',  ListVal = 'Custom' },
		{ _pageTitle = 'Two',  ListVal = 'Custom' },
		{ _pageTitle = 'Pair', ListVal = 'Custom#Junior' },
		{ _pageTitle = 'None', ListVal = '' },
	})
	local json = AB._options({ config_name = 'coasters', product = 'Boomerang (Vekoma product)' })
	local variants = json:match('"product_variant":(%b[])') or ''
	eq(optionByValue(variants, 'custom'), 1, 'only the paired page counts under its variant')
	eq(optionByValue(variants, 'junior'), nil, 'a second variant offers nothing')
	eq(optionByValue(variants, 'Unknown'), 3, 'the unpaired pages join the blank bucket')
end)

print(string.format('\n%d passed, %d failed', passed, failed))
os.exit(failed == 0 and 0 or 1)
