--[[
	Module:Navplate/Product — {{Navplate product}}.

	One navplate per wikilinked manufacturer of the page's subject, listing
	that firm's products by class. The companion of Module:Navplate/Park: that
	one answers "what else is at this park", this one "what else does this
	firm make". The rows are Module:ProductRoster's, the same ones
	{{Products by manufacturer}} draws on the manufacturer's own page
	(DR-004 §11).

	The subject is the product on a product page and the attraction on an
	attraction page. |manufacturer= names a firm directly, for docs and tests.
]]

require('strict')

local cargo = mw.ext.cargo
local navplate = require('Module:Navplate')
local cargoUtils = require('Module:CargoUtils')
local schema = require('Module:ProductSchema')
local Scope = require('Module:Scope')
local ProductRoster = require('Module:ProductRoster')

local NavplateProduct = {}

--- In render order.
local CLASSES = {
	{ class = 'coaster',     label = 'Coasters' },
	{ class = 'ride',        label = 'Rides' },
	{ class = 'water slide', label = 'Water slides' },
}

--- As Module:ProductsByManufacturer: anything else, `in production` or unset,
--- is a current product.
local RETIRED = { discontinued = true, cancelled = true }

--- The subject's Manufacturer field as stored. Product tables first; a page is
--- only ever a row in one of the six.
---
--- @param pageId number
--- @return string|nil
local function subjectManufacturer(pageId)
	local tables = {}
	for _, entry in ipairs(CLASSES) do table.insert(tables, schema.CLASSES[entry.class].product) end
	for _, entry in ipairs(CLASSES) do table.insert(tables, schema.CLASSES[entry.class].attraction) end

	for _, tableName in ipairs(tables) do
		local rows = cargo.query(tableName, 'Manufacturer', { where = '_pageID = ' .. pageId })
		if #rows > 0 then return rows[1].Manufacturer end
	end
	-- No row at all: Cargo hasn't stored this page yet.
	navplate.notCached()
	return nil
end

--- Every wikilinked firm in a Manufacturer value, in the order written and
--- resolved through redirects. Plain text is dropped: a firm with no article
--- has nothing to navigate to. Values like `[[Chance Rides]] <br> [[Larson
--- International]]` are common, so this is a list, not a single link.
---
--- @param value string|nil
--- @return string[]
local function manufacturerPages(value)
	if value == nil or value == '' then return {} end
	local targets = {}
	for link in value:gmatch('%[%[(.-)%]%]') do
		local target = mw.text.trim(link:match('^([^|]*)') or '')
		if target ~= '' and not target:find(':') then table.insert(targets, target) end
	end
	if #targets == 0 then return {} end

	local resolved = cargoUtils.resolvePageTitles(targets)
	local pages, seen = {}, {}
	for _, target in ipairs(targets) do
		local page = resolved[target] or target
		if not seen[page] then
			seen[page] = true
			table.insert(pages, page)
		end
	end
	return pages
end

--- Links, one per product. A name two of the firm's products share falls back
--- to the page title, whose disambiguator is what tells them apart.
---
--- @param rows table[]  ProductRoster rows
--- @param shared table<string, boolean>  names held by more than one product
--- @return string
local function links(rows, shared)
	local out = {}
	for _, row in ipairs(rows) do
		local name = cargoUtils.cleanName(row.name) or row.page
		if shared[name] then name = row.page end
		table.insert(out, '[[' .. row.page .. '|' .. name .. ']]')
	end
	return table.concat(out)
end

--- @param manufacturer string  page title
--- @param open boolean
--- @return string  '' when the firm has no product but the current page
local function plate(manufacturer, open)
	local scope = Scope.new({ manufacturer = manufacturer })
	local current = mw.title.getCurrentTitle().prefixedText

	local byClass, names, others = {}, {}, 0
	for _, entry in ipairs(CLASSES) do
		local present, former = {}, {}
		for _, row in ipairs(ProductRoster.forScope(scope, { class = entry.class })) do
			local retired = RETIRED[mw.ustring.lower(row.status or '')]
			table.insert(retired and former or present, row)
			local name = cargoUtils.cleanName(row.name) or row.page
			names[name] = (names[name] or 0) + 1
			if row.page ~= current then others = others + 1 end
		end
		byClass[entry.class] = { present = present, former = former }
	end

	-- A plate holding only the page it sits on navigates nowhere.
	if others == 0 then return '' end

	local shared = {}
	for name, count in pairs(names) do shared[name] = count > 1 end

	local args = {
		id = manufacturer .. ' products',
		open = tostring(open),
		subtitle = 'Products',
		title = '[[' .. manufacturer .. '|' .. (manufacturer:gsub('%s*%(.*', '')) .. ']]',
	}

	-- header, then one label/list per class, for each half. Navplate renders
	-- by row number and drops a label whose list is empty.
	local n = 0
	for _, half in ipairs({ { key = 'present', header = 'Current' }, { key = 'former', header = 'Former' } }) do
		n = n + 1
		local headerRow, any = n, false
		for _, entry in ipairs(CLASSES) do
			n = n + 1
			local rows = byClass[entry.class][half.key]
			if #rows > 0 then
				any = true
				args['label' .. n] = entry.label
				args['list' .. n] = links(rows, shared)
			end
		end
		if any then args['header' .. headerRow] = half.header end
	end

	return tostring(navplate.navplateTemplate({ args = args }))
end

--- @param frame table
--- @return string
function NavplateProduct.main(frame)
	local args = require('Module:Arguments').getArgs(frame)
	local title = mw.title.getCurrentTitle()

	local manufacturers
	if args.manufacturer or args[1] then
		manufacturers = { cargoUtils.resolvePageTitle(args.manufacturer or args[1]) }
	else
		if title.id == 0 then
			return navplate.unsaved()
		end
		if title.namespace ~= 0 then
			return navplate.navplateTemplate({ args = { title = 'Navboxes only appear on articles' } })
				.. '[[Category:Navboxes not in main namespace]]'
		end
		manufacturers = manufacturerPages(subjectManufacturer(title.id))
	end

	-- The first firm named is the one the page is chiefly about, so only its
	-- plate starts open, as only the current park's does. A firm whose plate
	-- is skipped passes that to the next.
	local out = {}
	for _, manufacturer in ipairs(manufacturers) do
		local rendered = plate(manufacturer, #out == 0)
		if rendered ~= '' then table.insert(out, rendered) end
	end
	return table.concat(out)
end

return NavplateProduct
