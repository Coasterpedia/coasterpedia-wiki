--[[
	Module:VariantTally

	A product's installations, split by the variant each was built to.

	Render-free, per the Module:ParkRoster contract. Module:Product variant table
	draws the counts beside each variant; Module:AttractionsByProduct reads the
	pairing for its Variant column and facet row.

	The hard part is the pairing. A coaster or ride has one product and one
	variant slot, so its variant belongs to the product only when the page names
	exactly one of each. A water slide is often several products joined end to
	end, and its own Product_Variant is every component's variant in one
	unpaired list -- Avalaunch's FlyingSAUCER 45 would land on the TornadoWAVE
	page. Slides read the pairing from Water_Slide_Components instead. The
	public API applies the same rule.

	See design-system/DR-004-scoped-aggregates.md §11.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')

local VariantTally = {}

local QUERY_LIMIT = 5000

--- Slides only: each component built to this product, and its variant.
local function componentVariants(titles)
	local byPage, seen = {}, {}
	-- Product here is a plain Wikitext string, one link per component row.
	local match = cargoUtils.buildWikilinkMatchClause('Product', titles)
	if match == nil then return byPage end
	for _, row in ipairs(cargo.query('Water_Slide_Components', '_pageID=Id,Product_Variant=Variant', {
		where = match .. ' AND _pageNamespace = 0',
		orderBy = '_pageID ASC, Ordering ASC',
		limit = QUERY_LIMIT,
	})) do
		local id = tostring(row.Id)
		local list = byPage[id] or {}
		byPage[id] = list
		local variant = mw.text.trim(row.Variant or '')
		-- The same product twice on one slide can carry two variants.
		if variant ~= '' and not seen[id .. '#' .. variant] then
			seen[id .. '#' .. variant] = true
			table.insert(list, variant)
		end
	end
	return byPage
end

--- Every installation in scope, with this product's variants on it.
local function installations(attractionTable, scope, titles, extra)
	local components = attractionTable == 'Water_Slides' and componentVariants(titles) or nil
	local fields = '_pageID,Product=Products,Product_Variant=Variants' .. (extra or '')
	local out = {}
	for _, row in ipairs(cargo.query(attractionTable, fields, {
		where = scope:filter(attractionTable), limit = QUERY_LIMIT,
	})) do
		local id = tostring(row._pageID)
		if components then
			row.variants = components[id] or {}
		else
			local variants = cargoUtils.splitList(row.Variants, '#')
			row.variants = (#variants == 1 and #cargoUtils.splitList(row.Products, '#') == 1)
				and variants or {}
		end
		table.insert(out, row)
	end
	return out
end

--- This product's variant on each installation in scope.
--- @param attractionTable string  Roller_Coasters, Rides or Water_Slides
--- @param scope table  a Module:Scope for the product
--- @param titles string[]  every title the product page answers to
--- @return table  _pageID -> list of variants, empty when none is recorded;
---         every installation in scope is a key.
function VariantTally.byPage(attractionTable, scope, titles)
	checkType('Module:VariantTally.byPage', 1, attractionTable, 'string')
	checkType('Module:VariantTally.byPage', 2, scope, 'table')
	checkType('Module:VariantTally.byPage', 3, titles, 'table')
	local byPage = {}
	for _, row in ipairs(installations(attractionTable, scope, titles)) do
		byPage[tostring(row._pageID)] = row.variants
	end
	return byPage
end

--- Installations per variant, split by status.
---
--- `byStatus` is raw and keyed by the lower-cased status, as Module:Counts
--- keys it, so Counts.sum answers the page's own bundles. `firstOpened` is the
--- earliest Opened date, which holds only dates recorded as certain.
--- @return table  variant -> `{ total, byStatus, firstOpened }`, with '' for
---         installations recording no variant. A slide built to the product
---         twice, with two variants, counts under each.
function VariantTally.forProduct(attractionTable, scope, titles)
	checkType('Module:VariantTally.forProduct', 1, attractionTable, 'string')
	checkType('Module:VariantTally.forProduct', 2, scope, 'table')
	checkType('Module:VariantTally.forProduct', 3, titles, 'table')
	local out = {}
	for _, row in ipairs(installations(attractionTable, scope, titles, ',Status=Status,Opened=Opened')) do
		local variants = #row.variants > 0 and row.variants or { '' }
		local status = (row.Status or ''):match('^%s*(.-)%s*$'):lower()
		local opened = row.Opened ~= '' and row.Opened or nil
		for _, variant in ipairs(variants) do
			local entry = out[variant] or { total = 0, byStatus = {} }
			out[variant] = entry
			entry.total = entry.total + 1
			entry.byStatus[status] = (entry.byStatus[status] or 0) + 1
			if opened and (entry.firstOpened == nil or opened < entry.firstOpened) then
				entry.firstOpened = opened
			end
		end
	end
	return out
end

return VariantTally
