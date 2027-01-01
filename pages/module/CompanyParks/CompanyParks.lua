--[[
	Module:CompanyParks

	Render-free core answering two questions from the park infoboxes'
	owner/operator history (Cargo History, Type owner/operator, Position 1 =
	the spell in force now):

	  getParks(company)       every park the company owns or operates, or did
	  companiesOfPark(pageId) every company a park has been owned or operated by

	Opinion-free like Module:ParkRoster: plain rows, sorted by name, no display
	strings. Module:Navplate/Company draws them.
]]

require('strict')

local checkType  = require('libraryUtil').checkType
local cargoUtils = require('Module:CargoUtils')
local cargo      = mw.ext.cargo

local p = {}

-- A company relationship is either role; History holds names too, and
-- attractions' owner spells, which the Amusement_Parks join drops.
local ROLES = '(History.Type = "owner" OR History.Type = "operator")'

-- The statuses Module:Navplate/Park files under Former for an attraction.
local FORMER_STATUS = { defunct = true, unknown = true, cancelled = true }

local MAX_ROWS = 5000

local function emptyToNil(v)
	if v == nil or v == '' then return nil end
	return v
end

--- '[[Defunct]]', 'Defunct' -> 'defunct'
local function statusKey(status)
	local text = cargoUtils.categoryText(status)
	return text and mw.ustring.lower(text) or nil
end

--- `column` names one of `titles`, linked or as the bare title. Same test as
--- Module:Infobox/park company's counts, so a plate and those counts agree.
--- @param column string
--- @param titles string[]
--- @return string
function p.matchClause(column, titles)
	local parts = { cargoUtils.buildWikilinkMatchClause(column, titles) }
	for _, title in ipairs(titles) do
		table.insert(parts, column .. ' = "' .. cargoUtils.escapeSql(title) .. '"')
	end
	return '(' .. table.concat(parts, ' OR ') .. ')'
end

--------------------------------------------------------------------------------
-- getParks
--------------------------------------------------------------------------------

--- One row per History spell -> one park per page.
---
--- A park is `current` when any of the company's spells there is the one in
--- force (Position 1), and `present` when it is current and the park itself
--- has not closed, been cancelled or gone unknown.
---
--- @param rows table[]  Page, Name, Country, Status, Opened, Closed, HistType, Spell
--- @return table[]
function p._shapeParks(rows)
	local byPage, parks = {}, {}
	for _, row in ipairs(rows or {}) do
		local page = emptyToNil(row.Page)
		if page then
			local park = byPage[page]
			if not park then
				park = {
					page    = page,
					name    = cargoUtils.cleanName(row.Name) or (page:gsub('%s*%(.*%)$', '')),
					country = emptyToNil(row.Country),
					status  = statusKey(row.Status),
					opened  = emptyToNil(row.Opened),
					closed  = emptyToNil(row.Closed),
					roles   = {},
				}
				byPage[page] = park
				table.insert(parks, park)
			end
			local role, spell = row.HistType, tonumber(row.Spell)
			if role and spell and (park.roles[role] == nil or spell < park.roles[role]) then
				park.roles[role] = spell
			end
		end
	end
	for _, park in ipairs(parks) do
		park.current = park.roles.owner == 1 or park.roles.operator == 1
		park.present = park.current and not FORMER_STATUS[park.status or '']
	end
	table.sort(parks, function(a, b)
		local fa, fb = cargoUtils.fold(a.name), cargoUtils.fold(b.name)
		if fa ~= fb then return fa < fb end
		return a.page < b.page
	end)
	return parks
end

--- Every park `company` owns or operates now or has in the past.
--- @param company string  The company's page title
--- @return table[]  { page, name, country, status, opened, closed, roles,
---         current, present }, sorted by name
function p.getParks(company)
	checkType('Module:CompanyParks.getParks', 1, company, 'string')
	local titles = cargoUtils.findAllTitlesForPage(company)
	local rows = cargo.query('History,Amusement_Parks', table.concat({
		'Amusement_Parks._pageName=Page',
		'Amusement_Parks.Name=Name',
		'Amusement_Parks.Country=Country',
		'Amusement_Parks.Status=Status',
		'YEAR(Amusement_Parks.Opened)=Opened',
		'YEAR(Amusement_Parks.Closed)=Closed',
		'History.Type=HistType',
		'History.Position=Spell',
	}, ','), {
		join  = 'History._pageID = Amusement_Parks._pageID',
		where = ROLES .. ' AND ' .. p.matchClause('History.Name', titles)
			.. ' AND History._pageNamespace = 0',
		limit = MAX_ROWS,
	})
	return p._shapeParks(rows)
end

--------------------------------------------------------------------------------
-- companiesOfPark
--------------------------------------------------------------------------------

--- History rows -> distinct linked companies, the ones in force first.
---
--- Only wikilinked names count: plain text has nothing to navigate to. A
--- spell naming two companies ("[[A]] / [[B]]") yields both.
---
--- @param rows table[]  Name, HistType, Spell
--- @param resolve function|nil  title -> page it resolves to (redirects)
--- @return table[]  { page, current }
function p._shapeCompanies(rows, resolve)
	local found = {}
	for _, row in ipairs(rows or {}) do
		local name, spell = row.Name, tonumber(row.Spell) or math.huge
		if name and name:find('[[', 1, true) then
			for _, target in ipairs(cargoUtils.extractLinkTargets(name)) do
				local page = resolve and resolve(target) or target
				local seen = found[page]
				if not seen then
					seen = { page = page, spell = spell, owner = false }
					found[page] = seen
				elseif spell < seen.spell then
					seen.spell = spell
				end
				seen.owner = seen.owner or row.HistType == 'owner'
			end
		end
	end
	local companies = {}
	for _, c in pairs(found) do table.insert(companies, c) end
	-- Spell order, owners before operators, then by name: stable across renders.
	table.sort(companies, function(a, b)
		if a.spell ~= b.spell then return a.spell < b.spell end
		if a.owner ~= b.owner then return a.owner end
		return a.page < b.page
	end)
	for i, c in ipairs(companies) do
		companies[i] = { page = c.page, current = c.spell == 1 }
	end
	return companies
end

--- Every company the park has been owned or operated by.
--- @param pageId number  The park page's ID
--- @return table[]  { page, current }, current spells first
function p.companiesOfPark(pageId)
	checkType('Module:CompanyParks.companiesOfPark', 1, pageId, 'number')
	local rows = cargo.query('History', 'Name,Type=HistType,Position=Spell', {
		where = '_pageID = ' .. pageId .. ' AND (Type = "owner" OR Type = "operator")',
		limit = 100,
	})
	local targets = {}
	for _, row in ipairs(rows or {}) do
		if row.Name and row.Name:find('[[', 1, true) then
			for _, target in ipairs(cargoUtils.extractLinkTargets(row.Name)) do
				table.insert(targets, target)
			end
		end
	end
	if #targets == 0 then return {} end
	local resolved = cargoUtils.resolvePageTitles(targets)
	return p._shapeCompanies(rows, function(title) return resolved[title] or title end)
end

return p
