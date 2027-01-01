--[[
	Module:ProductRoster

	The product pages in a scope, how many installations each has, and the
	products those installations link to that have no article yet.

	Render-free, per the Module:ParkRoster contract. Module:ProductsByManufacturer
	draws these as cards and a table; anything else listing a firm's range reads the
	same rows.

	Installation counts go through Module:LinkTally, so a product cited under a
	title it has since been moved from still counts -- the same answer the
	product's own infobox gives.

	See design-system/DR-004-scoped-aggregates.md §11.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')
local schema = require('Module:ProductSchema')
local Scope = require('Module:Scope')
local LinkTally = require('Module:LinkTally')

local ProductRoster = {}

local function nonEmpty(v)
	if v == nil or v == '' then return nil end
	return v
end

--- @param scope table	a Module:Scope instance (manufacturer and/or status)
--- @param opts table  `class` ('coaster', 'ride' or 'water slide'), and
---		   optionally `fallback`, a list column read as the subtitle when the
---		   product declares no Type.
--- @return table[]	 `{ page, name, image, status, types, fallback, variants,
---			introduced, discontinued, introducedEdtf, discontinuedEdtf }` ordered
---			by name. `types` and `fallback` are lists. The dates are the Date
---			columns; the EDTF ones are the dates as written (A9), set also when
---			uncertain and the Date column is empty.
function ProductRoster.forScope(scope, opts)
	checkType('Module:ProductRoster.forScope', 1, scope, 'table')
	checkType('Module:ProductRoster.forScope', 2, opts, 'table')
	local class = schema.CLASSES[opts.class]
	if not class or not scope:appliesTo(class.product) then return {} end

	local fields = '_pageTitle=Page,Name=Name,Image=Image,Status=Status,Type=Type,Variant_Count=Variants'
	if opts.fallback then fields = fields .. ',' .. opts.fallback .. '=Fallback' end
	fields = fields .. ',Introduced=Introduced,Discontinued=Discontinued'
	if Scope.dateBounds(class.product, 'Introduced') then
		fields = fields .. ',Introduced_EDTF=IntroducedEdtf,Discontinued_EDTF=DiscontinuedEdtf'
	end

	local rows = cargo.query(class.product, fields, {
		where = scope:filter(class.product),
		orderBy = 'Name ASC',
		groupBy = '_pageTitle',
		limit = 500,
	})

	local out = {}
	for _, row in ipairs(rows) do
		table.insert(out, {
			page = row.Page,
			name = (row.Name and row.Name ~= '') and row.Name or row.Page,
			image = row.Image,
			status = row.Status,
			types = cargoUtils.splitList(row.Type, '#'),
			fallback = cargoUtils.splitList(row.Fallback, '#'),
			variants = tonumber(row.Variants) or 0,
			introduced = nonEmpty(row.Introduced),
			discontinued = nonEmpty(row.Discontinued),
			introducedEdtf = nonEmpty(row.IntroducedEdtf),
			discontinuedEdtf = nonEmpty(row.DiscontinuedEdtf),
		})
	end
	return out
end

--- Installations per product, as one query for the whole set rather than one
--- per product. Read per page, so a link differing only in case counts toward
--- the title it actually names, not the product's article.
--- @param rows table[]  from forScope
--- @param class string
--- @return table<string, number>  page -> installations, zero included
function ProductRoster.installations(rows, class)
	local counts, pages = {}, {}
	for _, row in ipairs(rows) do
		counts[row.page] = 0
		table.insert(pages, row.page)
	end
	if #pages == 0 or not schema.CLASSES[class] then return counts end

	local scope = Scope.new({ product = pages }):primeTitles(pages)
	for _, row in ipairs(LinkTally.forScope(scope, 'Product', {
		tables = { schema.CLASSES[class].attraction },
		perPage = true,
	})) do
		if counts[row.target] ~= nil then counts[row.target] = row.total end
	end
	return counts
end

--- Products the scope's installations link to that have no article: the part
--- of a firm's range the wiki knows about but has not written up.
---
--- Only linked values count. A bare "Train" is a name, not a title, and
--- linking it would send a reader to the wrong page.
---
--- An attraction can credit two firms, so it can link another firm's product.
--- A "(Klarer Freizeitanlagen product)" title is Klarer's when that page exists
--- and is not `manufacturer` under another title; a disambiguator naming no
--- page ("SBF Visa") is only a label, and the product stays.
--- @param scope table	the manufacturer scope the rows came from
--- @param rows table[]	 from forScope; their pages are written by definition
--- @param class string
--- @param manufacturer string|nil  the scope's manufacturer page
--- @return table[]	 `{ target, total }`, most-cited first, then by title
function ProductRoster.unwritten(scope, rows, class, manufacturer)
	checkType('Module:ProductRoster.unwritten', 1, scope, 'table')
	checkType('Module:ProductRoster.unwritten', 2, rows, 'table')
	checkType('Module:ProductRoster.unwritten', 4, manufacturer, 'string', true)
	local entry = schema.CLASSES[class]
	if not entry then return {} end

	local known = {}
	for _, row in ipairs(rows) do known[row.page] = true end

	-- LinkTally has already folded redirects onto their page, so a target
	-- still not in the roster is another firm's page or no page at all.
	-- The firm in each title's disambiguator is looked up alongside the titles.
	local candidates, titles, asked = {}, {}, {}
	local function ask(title)
		if not asked[title] then asked[title] = true; table.insert(titles, title) end
	end
	for _, row in ipairs(LinkTally.forScope(scope, 'Product', {
		tables = { entry.attraction },
		linkedOnly = true,
		perPage = true,
	})) do
		if not known[row.target] then
			row.firm = row.target:match('%(([^()]+) product%)$')
			table.insert(candidates, row)
			ask(row.target)
			if row.firm then ask(row.firm) end
		end
	end
	if #candidates == 0 then return {} end

	-- title -> the page it is, or redirects to
	local pages = {}
	for _, row in ipairs(cargo.query('_pageData', '_pageTitle=Title,_pageNameOrRedirect=Target', {
		where = '_pageTitle IN (' .. cargoUtils.quoteList(titles) .. ') AND _pageNamespace = 0',
		groupBy = '_pageTitle',
		limit = 5000,
	}) or {}) do
		if row.Title then pages[row.Title] = row.Target or row.Title end
	end

	local ours = {}
	if manufacturer then
		for _, title in ipairs(scope:titlesFor(manufacturer)) do ours[title] = true end
	end

	local out = {}
	for _, row in ipairs(candidates) do
		local firm = row.firm and pages[row.firm]
		local elsewhere = manufacturer and firm and not ours[firm] and not ours[row.firm]
		if not pages[row.target] and not elsewhere then
			table.insert(out, { target = row.target, total = row.total })
		end
	end
	return out
end

return ProductRoster
