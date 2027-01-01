--[[
    Module:PlaceholderTitle — which pages carry {{Placeholder title}}.

    A placeholder title is a descriptive name ("Blue Water Slide") written
    because the real one isn't known. The template's category is the record:
    Cargo keeps every page's categories in _pageData, so no attraction table
    needs a column. A reader shows such a page by its title, less the
    qualifier, in italics, as the wiki already italicises "unknown".
]]

require('strict')

local cargoUtils = require('Module:CargoUtils')

local PlaceholderTitle = {}

local CATEGORY = 'Articles with a placeholder title'
local CHUNK = 200

--- Which of `pageNames` carry a placeholder title.
---
--- Keys are the titles exactly as stored. The IN match is case- and
--- accent-blind, so only titles that come back byte-equal count.
---
--- @param pageNames string[]
--- @return table set of page name → true
function PlaceholderTitle.set(pageNames)
	local out, seen, list = {}, {}, {}
	for _, name in ipairs(pageNames or {}) do
		if name and name ~= '' and not seen[name] then
			seen[name] = true
			table.insert(list, name)
		end
	end
	for i = 1, #list, CHUNK do
		local chunk = {}
		for j = i, math.min(i + CHUNK - 1, #list) do table.insert(chunk, list[j]) end
		-- _categories is a list field: HOLDS, and no table alias. A save stores
		-- names with spaces; Cargo's category hooks add them with underscores.
		for _, row in ipairs(mw.ext.cargo.query('_pageData', '_pageName=Page', {
			where = '_pageNamespace = 0 AND _pageName IN (' .. cargoUtils.quoteList(chunk) .. ')'
			        .. ' AND (_categories HOLDS "' .. CATEGORY .. '"'
			        .. ' OR _categories HOLDS "' .. CATEGORY:gsub(' ', '_') .. '")',
			limit = #chunk,
		}) or {}) do
			if row.Page and seen[row.Page] then out[row.Page] = true end
		end
	end
	return out
end

--- The name a placeholder page goes by: its title without the qualifier.
---
--- @param pageName string
--- @return string
function PlaceholderTitle.label(pageName)
	return mw.text.trim((pageName:gsub('%s*%(.*$', '')))
end

return PlaceholderTitle
