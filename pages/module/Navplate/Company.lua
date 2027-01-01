--[[
	Module:Navplate/Company

	The owner/operator navplates at the foot of a park page: one per company in
	the park's owner/operator history, listing every park that company owns or
	operates (Present) or used to (Former), a row per country. Open for the
	companies in force now, closed for the rest, as Module:Navplate/Park does
	for an attraction's owners.

	Called from {{Park footer}}. It takes no options on purpose: every company's
	plate is drawn the same way. Data comes from Module:CompanyParks.
]]

require('strict')

local navplate     = require('Module:Navplate')
local companyParks = require('Module:CompanyParks')
local cargoUtils   = require('Module:CargoUtils')

local p = {}

local SUBTITLE   = 'Owner or operator'
local SHIPS      = 'Ships'
local NO_COUNTRY = 'Other'

-- Rows sort by country name, with these two after every country.
local LAST = { [SHIPS] = 1, [NO_COUNTRY] = 2 }

-- A plate listing only the page it sits on navigates nowhere.
local MIN_PARKS = 2

local function displayTitle(page)
	return (page:gsub('%s*%(.*%)$', ''))
end

local function countryLabel(country)
	local text = cargoUtils.categoryText(country)
	if text == nil then return NO_COUNTRY end
	if cargoUtils.fold(text) == 'ship' then return SHIPS end
	return text
end

--- One list per country, rows in country order, parks in the order given.
---
--- Parks sharing a name ("Peppa Pig Theme Park", three times) show their page
--- title instead: it is unique, and its disambiguator is where the park is,
--- which years would not say.
local function countryRows(parks, ambiguous)
	local byCountry, order = {}, {}
	for _, park in ipairs(parks) do
		local label = countryLabel(park.country)
		if not byCountry[label] then
			byCountry[label] = {}
			table.insert(order, label)
		end
		local text = ambiguous[cargoUtils.fold(park.name)] and park.page or park.name
		table.insert(byCountry[label], '[[' .. park.page .. '|' .. text .. ']]')
	end
	table.sort(order, function(a, b)
		local ra, rb = LAST[a] or 0, LAST[b] or 0
		if ra ~= rb then return ra < rb end
		return cargoUtils.fold(a) < cargoUtils.fold(b)
	end)
	local rows = {}
	for _, label in ipairs(order) do
		table.insert(rows, { label = label, list = table.concat(byCountry[label]) })
	end
	return rows
end

--- {{Navplate}} arguments for one company's plate.
--- @param company string  The company's page title
--- @param parks table[]   Module:CompanyParks.getParks rows
--- @param open boolean
--- @return table
function p._plateArgs(company, parks, open)
	local present, former, names, ambiguous = {}, {}, {}, {}
	for _, park in ipairs(parks) do
		table.insert(park.present and present or former, park)
		local key = cargoUtils.fold(park.name)
		if names[key] then ambiguous[key] = true end
		names[key] = true
	end

	local args = {
		id       = company,
		open     = tostring(open),
		subtitle = SUBTITLE,
		title    = '[[' .. company .. '|' .. displayTitle(company) .. ']]',
	}
	local n = 0
	local function tier(header, tierParks)
		if #tierParks == 0 then return end
		n = n + 1
		args['header' .. n] = header
		for _, row in ipairs(countryRows(tierParks, ambiguous)) do
			n = n + 1
			args['label' .. n] = row.label
			args['list' .. n] = row.list
		end
	end
	tier('Present', present)
	tier('Former', former)
	return args
end

--- Every plate for the park with this page ID, concatenated.
--- @param pageId number
--- @return string
function p._render(pageId)
	local out = {}
	for _, company in ipairs(companyParks.companiesOfPark(pageId)) do
		local parks = companyParks.getParks(company.page)
		if #parks >= MIN_PARKS then
			table.insert(out, tostring(navplate.navplateTemplate({
				args = p._plateArgs(company.page, parks, company.current),
			})))
		end
	end
	return table.concat(out)
end

--- {{#invoke:Navplate/Company|main|page=}}; page defaults to the current page.
--- Off a saved main-namespace page there is no History to read, so nothing.
function p.main(frame)
	local page = mw.text.trim(frame.args.page or '')
	local title = page ~= '' and mw.title.new(page) or mw.title.getCurrentTitle()
	if title and title.isRedirect then title = title.redirectTarget end
	if not title or title.namespace ~= 0 then return '' end
	if title.id == 0 then
		navplate.notCached()
		return ''
	end
	return p._render(title.id)
end

return p
