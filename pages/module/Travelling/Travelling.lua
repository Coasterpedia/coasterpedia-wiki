--[[
	Module:Travelling

	Where an attraction is, read from its Park, Owner and Location: at a park,
	travelling, in storage, standalone, or unknown. The only statement of that
	rule on the wiki. design-system/DR-006-travelling-rule.md holds the decision
	table, the live data behind each row of it, and what every consumer did before.

	classify() is the rule. clause() reads the answer the infobox stored from
	it; spell() and label() are projections of it. Nothing else may
	restate the rule: a surface that needs to know asks classify() and renders
	the answer its own way.

	Water slides never travel: no Water_Slides row says so, so clause() returns
	nil for it.
]]

require('strict')

local checkType   = require('libraryUtil').checkType
local cargoUtils  = require('Module:CargoUtils')

local Travelling = {}

--- Tables clause() answers for.
local SUPPORTED = {
	Roller_Coasters = true,
	Rides = true,
}

--- Values that record nothing, read as if the field were empty. Country names
--- come from Module:Infobox/values, less 'ship', which says where a ship-borne
--- ride is rather than standing in for a place.
local PLACEHOLDER_WORDS = { 'unknown', 'owner unknown' }

local placeholderSet
local function placeholders()
	if not placeholderSet then
		placeholderSet = {}
		for _, word in ipairs(PLACEHOLDER_WORDS) do placeholderSet[word] = true end
		for _, country in ipairs(require('Module:Infobox/values').country) do
			if country:lower() ~= 'ship' then placeholderSet[country:lower()] = true end
		end
	end
	return placeholderSet
end

local function clean(value)
	if value == nil then return nil end
	return cargoUtils.cleanName(tostring(value))
end

local function isPlaceholder(text)
	return text ~= nil and placeholders()[text:lower()] == true
end

local function linkTarget(value)
	local target = value and cargoUtils.extractLinkTarget(tostring(value)) or nil
	target = target and target:match('^%s*(.-)%s*$') or nil
	return target ~= '' and target or nil
end

--- "Travelling", "Traveling", "Travelling UK", "Travelling (stored 1995)" and the
--- typos "Travellng" and "Travellling" all start this way.
local function isTravelMarker(text)
	return text ~= nil and text:lower():find('^travel') ~= nil
end

local function isStorageMarker(text)
	if text == nil then return false end
	local lower = text:lower()
	return lower:find('^in storage') ~= nil or lower:find('^stored') ~= nil
end

local function isStandaloneMarker(text)
	return text ~= nil and (text:lower():gsub('[%s%-]', '')) == 'standalone'
end

--- The place a storage marker names after a comma: "In storage, Middle East".
--- Text after any other separator is a note ("In storage - restoration").
local function storagePlace(text)
	local place = text:match('^[^,]*,%s*(.-)%s*$')
	return place ~= '' and place or nil
end

--- Where an attraction is. First match wins; DR-006 §3 is the same table.
---
---   1. Location, or an unlinked Park, starts with "travel"   -> travelling
---   2. Location starts with "in storage" or "stored"          -> storage
---   3. Park is linked                                         -> park
---      ...and an Owner is named                               -> park, on loan
---   4. Park is "Standalone" / "Stand alone"                   -> standalone
---   5. Location names a place                                 -> standalone
---   6. No place, but an Owner or unlinked Park text           -> travelling
---   7. Nothing                                                -> unknown
---
--- Before any of it, a placeholder ("unknown", "Owner unknown", a bare country)
--- is read as empty. A linked park is never a placeholder.
---
--- @param park string|nil  raw Park wikitext
--- @param owner string|nil  raw Owner
--- @param location string|nil  raw Location
--- @return table  { kind, park, owner, onLoan, venue, place }
---   kind      'park' | 'travelling' | 'storage' | 'standalone' | 'unknown'
---   park      the linked page title, unresolved: kind 'park', or 'storage' at
---             a park
---   owner     who has it, markup off: a travelling or stored ride's showman, a
---             standalone attraction's Owner, or who a park has it on loan from
---   onLoan    true on kind 'park' when an Owner other than the park is named
---   venue     a standalone attraction's unlinked Park text
---   place     a standalone attraction's Location, or the place a storage
---             marker names
function Travelling.classify(park, owner, location)
	local target = linkTarget(park)

	local parkText = clean(park)
	local own      = clean(owner)
	local loc      = clean(location)
	if not target and isPlaceholder(parkText) then parkText = nil end
	if isPlaceholder(own) then own = nil end
	if isPlaceholder(loc) then loc = nil end

	-- Unlinked Park text that is itself a marker names nobody.
	local who = parkText
	if not target and (isTravelMarker(parkText) or isStandaloneMarker(parkText)) then
		who = nil
	end

	-- Travelling wins over a linked park: a carnival company is linked in Park as
	-- often as a park is, and it is then the showman.
	if isTravelMarker(loc) or (not target and isTravelMarker(parkText)) then
		return { kind = 'travelling', owner = own or who }
	end
	if isStorageMarker(loc) then
		return {
			kind  = 'storage',
			park  = target,
			owner = own or (not target and who or nil),
			place = storagePlace(loc),
		}
	end
	if target then
		-- The park runs it and someone else owns it. A park naming itself is not.
		if own and (linkTarget(owner) or own) == target then own = nil end
		return { kind = 'park', park = target, owner = own, onLoan = own ~= nil }
	end
	if isStandaloneMarker(parkText) then
		return { kind = 'standalone', owner = own, place = loc }
	end
	if loc then
		return { kind = 'standalone', owner = own, venue = who, place = loc }
	end
	if own or who then
		return { kind = 'travelling', owner = own or who }
	end
	return { kind = 'unknown' }
end

--- The spell a row records, for filing a photo against it and grouping photos by
--- it: the park, or else who had it. Never both — a loaned ride's photos file
--- under the park it stands at.
---
--- @return string|nil park  the linked page title, unresolved
--- @return string|nil owner  markup off
function Travelling.spell(park, owner, location)
	local where = Travelling.classify(park, owner, location)
	if where.park then return where.park, nil end
	return nil, where.owner
end

--- Plain-text name for where an attraction is, for a row or a subtitle.
---
---   travelling  "Travelling (Billy Irvin)"; "Traveling" when the country is USA
---   storage     "In storage at Alton Towers"; else "In storage in Middle East"
---               or "In storage", with the owner in brackets
---   park        the park's display text; "Pleasurewood Hills (on loan from
---               Darran Church)" when on loan
---   standalone  the venue, else the place, else "Standalone", with the
---               owner in brackets when recorded
---   unknown     nil
---
--- The showman is bracketed because a row's heading is the attraction's Name,
--- and two same-named rides of one showman differ only there.
---
--- @param country string|nil  'USA' takes the American spelling.
--- @return string|nil
function Travelling.label(park, owner, location, country)
	local where = Travelling.classify(park, owner, location)
	local function withOwner(text)
		return where.owner and (text .. ' (' .. where.owner .. ')') or text
	end

	if where.kind == 'travelling' then
		local word = (country and country:upper() == 'USA') and 'Traveling' or 'Travelling'
		return withOwner(word)
	elseif where.kind == 'storage' then
		if where.park then return 'In storage at ' .. clean(park) end
		return withOwner(where.place and ('In storage in ' .. where.place) or 'In storage')
	elseif where.kind == 'park' then
		if where.onLoan then return clean(park) .. ' (on loan from ' .. where.owner .. ')' end
		return clean(park)
	elseif where.kind == 'standalone' then
		return withOwner(where.venue or where.place or 'Standalone')
	end
	return nil
end

--- A WHERE clause matching the rows classify() calls travelling, for the
--- tables that can express it. The infobox stores classify()'s own answer in
--- LocationKind, so SQL reads the answer instead of restating the rule.
---
--- @param tableName string
--- @return string|nil  nil when the table cannot express the rule.
function Travelling.clause(tableName)
	checkType('Module:Travelling.clause', 1, tableName, 'string')
	if not SUPPORTED[tableName] then return nil end
	return 'LocationKind = "travelling"'
end

--- Whether a table can be asked at all.
--- @param tableName string
--- @return boolean
function Travelling.supports(tableName)
	checkType('Module:Travelling.supports', 1, tableName, 'string')
	return SUPPORTED[tableName] == true
end

return Travelling
