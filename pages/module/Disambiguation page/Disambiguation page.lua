require("strict");
local listModule = require('Module:List')
local cargo = mw.ext.cargo
local getArgs = require('Module:Arguments').getArgs
local cargoUtils = require('Module:CargoUtils')
local Travelling = require('Module:Travelling')


local p = {}

-- "owned by" for a ride on the road, or stored with no park; "at" otherwise.
-- Which it is comes from Module:Travelling (DR-006).
local function isOwned(row)
	local where = Travelling.classify(row.Park, row.Owner, row.Location)
	return where.kind == 'travelling' or (where.kind == 'storage' and where.park == nil)
end

local function insertListItem(listName, queryOutput, i)
	local atOrOwnedBy = isOwned(queryOutput[i]) and ', owned by ' or ' at '

	if queryOutput[i].Name ~= nil then
		local listItem = "''[[" .. queryOutput[i]._pageTitle .. "|" .. queryOutput[i].Name .. "]]''"
		if queryOutput[i].Park ~= nil then
			listItem = listItem .. atOrOwnedBy .. queryOutput[i].Park
		elseif queryOutput[i].Owner ~= nil then
			listItem = listItem .. atOrOwnedBy .. queryOutput[i].Owner
		end
		-- A name history row is listed under a name the attraction has since
		-- dropped, so it has to say what the article is called now.
		if queryOutput[i].CurrentName ~= nil then
			listItem = listItem .. ", now ''" .. queryOutput[i].CurrentName .. "''"
		end
		table.insert(listName, listItem)
	end
end

local function insertParkListItem(listName, queryOutput, i)
	if queryOutput[i].Name ~= nil and queryOutput[i]._pageTitle ~= nil then
		local listItem = "''[[" .. queryOutput[i]._pageTitle .. "|" .. queryOutput[i].Name .. "]]''"
		if queryOutput[i].Country ~= nil then
			listItem = listItem .. " in " .. queryOutput[i].Country
		end
		-- A name history row is listed under a name the park has since dropped,
		-- so it has to say what the article is called now.
		if queryOutput[i].CurrentName ~= nil then
			listItem = listItem .. ", now ''" .. queryOutput[i].CurrentName .. "''"
		end
		table.insert(listName, listItem)
	end
end

local function insertProductListItem(listName, queryOutput, i)
	if queryOutput[i].Name ~= nil and queryOutput[i]._pageTitle ~= nil then
		local productListItem = "''[[" .. queryOutput[i]._pageTitle .. "|" .. queryOutput[i].Name .. "]]''"
		if queryOutput[i].Manufacturer ~= nil then
			productListItem = productListItem .. " from " .. queryOutput[i].Manufacturer
		end
		table.insert(listName, productListItem)
	end
end

local function getSortKey(result)
	if result.Park ~= nil then
		return cargoUtils.extractLinkTarget(result.Park) or result.Park
	elseif result.Owner ~= nil then
		return cargoUtils.extractLinkTarget(result.Owner) or result.Owner
	else
		return result.Name or 'zzzzzz'
	end
end

local PRODUCT_TABLES = {
	'Roller_Coaster_Products',
	'Ride_Products',
	'Water_Slide_Products',
	'Product_Lines',
}

local function queryProducts(where)
	local results = {}
	for _, productTable in ipairs(PRODUCT_TABLES) do
		local tableResults = cargo.query(productTable,'Name, _pageTitle, Manufacturer',{where = where, groupBy = '_pageTitle'})
		for i=1,#tableResults do
			if tableResults[i]._pageTitle ~= nil then
				table.insert(results, tableResults[i])
			end
		end
	end
	table.sort(results, function(a,b) return getSortKey(a) < getSortKey(b) end)
	return results
end


local function emptyToNil(value)
	if value == nil or value == '' then return nil end
	return value
end

-- Titles and infobox names mix ’ and ', and MySQL treats them as different
-- characters, so every name condition matches the name with either apostrophe.
local function apostropheForms(name)
	local straight = (name:gsub('’', "'"))
	local curly = (name:gsub("'", '’'))
	if straight == curly then
		return { name }
	end
	return { straight, curly }
end

local function nameIs(field, forms, withThe)
	local parts = {}
	for _, form in ipairs(forms) do
		local escaped = cargoUtils.escapeSql(form)
		table.insert(parts, field .. '="' .. escaped .. '"')
		if withThe then
			table.insert(parts, field .. '="The ' .. escaped .. '"')
		end
	end
	return '(' .. table.concat(parts, ' OR ') .. ')'
end

local function nameStartsWith(field, forms)
	local likes, nots = {}, {}
	for _, form in ipairs(forms) do
		table.insert(likes, field .. ' LIKE "' .. cargoUtils.escapeLikePattern(form) .. '%"')
		table.insert(nots, field .. ' <> "' .. cargoUtils.escapeSql(form) .. '"')
	end
	return '(' .. table.concat(likes, ' OR ') .. ') AND ' .. table.concat(nots, ' AND ')
end

local function nameContains(field, forms)
	local likes, nots = {}, {}
	for _, form in ipairs(forms) do
		local escaped = cargoUtils.escapeLikePattern(form)
		table.insert(likes, field .. ' LIKE "%' .. escaped .. '%"')
		table.insert(nots, field .. ' NOT LIKE "' .. escaped .. '%"')
	end
	return '(' .. table.concat(likes, ' OR ') .. ') AND ' .. table.concat(nots, ' AND ')
end

--- Attractions that used to carry the name, read from the name history.
--
-- History holds one row per name spell on an attraction page: LocationOrdering 0
-- is the current location, N matches Roller_Coaster_Past_Locations.Ordering on
-- the same page, and Position 1 is the name held at the end of that spell --
-- which is the article's own Name, or the past location's Name, both already
-- listed by the queries above. Only Position > 1 is new here.
--
-- Cargo emits LEFT OUTER for every join, which is what makes the three-table read
-- work: a LocationOrdering 0 row has no past location to match and comes back
-- with an empty right side instead of dropping out. The IS NOT NULL guard is what
-- turns the attraction side back into an inner join.
local function queryFormerNames(attractionTable, nameCondition, hasOwner)
	local pastLocations = 'Roller_Coaster_Past_Locations'
	local fields = 'History.Name=FormerName, History.LocationOrdering=LocationOrdering, '
		.. attractionTable .. '.Name=CurrentName, ' .. attractionTable .. '._pageTitle=PageTitle, '
		.. 'CONCAT(' .. attractionTable .. '.Park)=CurrentPark, '
		.. attractionTable .. '.Location=CurrentLocation, '
		.. pastLocations .. '.Name=PastName, CONCAT(' .. pastLocations .. '.Park)=PastPark, '
		.. 'CONCAT(' .. pastLocations .. '.Owner)=PastOwner, '
		.. pastLocations .. '.Location=PastLocation'
	if hasOwner then -- Water_Slides has no Owner column
		fields = fields .. ', CONCAT(' .. attractionTable .. '.Owner)=CurrentOwner'
	end
	local rows = cargo.query(
		'History, ' .. attractionTable .. ', ' .. pastLocations,
		fields,
		{
			where = 'History.Type="name" AND History.Position > 1'
				.. ' AND History.LocationOrdering >= 0'
				.. ' AND (' .. nameCondition .. ')'
				.. ' AND History._pageNamespace = 0'
				.. ' AND ' .. attractionTable .. '._pageID IS NOT NULL',
			join = 'History._pageID=' .. attractionTable .. '._pageID,'
				.. ' History._pageID=' .. pastLocations .. '._pageID,'
				.. ' History.LocationOrdering=' .. pastLocations .. '.Ordering',
			groupBy = 'History._pageName, History.Name, History.LocationOrdering',
		}
	)

	local results = {}
	for i=1,#rows do
		local formerName = emptyToNil(rows[i].FormerName)
		local currentName = emptyToNil(rows[i].CurrentName)
		local pageTitle = emptyToNil(rows[i].PageTitle)
		-- A name taken up again later at the same location -- A, then B, then A
		-- again -- is already listed under the name the attraction carries now,
		-- or under the name it left a past location with. Only renames away from
		-- the name are wanted here.
		if formerName ~= nil and pageTitle ~= nil and formerName ~= currentName
			and formerName ~= emptyToNil(rows[i].PastName) then
			local result = {
				_pageTitle = pageTitle,
				Name = formerName,
				CurrentName = currentName,
			}
			-- Context is where the attraction stood while it held the name: its
			-- own park for a spell at the current location, that past location's
			-- park or showman for anything earlier.
			if tonumber(rows[i].LocationOrdering) == 0 then
				result.Park = emptyToNil(rows[i].CurrentPark)
				result.Owner = emptyToNil(rows[i].CurrentOwner)
				result.Location = emptyToNil(rows[i].CurrentLocation)
			else
				result.Park = emptyToNil(rows[i].PastPark)
				result.Owner = emptyToNil(rows[i].PastOwner)
				result.Location = emptyToNil(rows[i].PastLocation)
			end
			table.insert(results, result)
		end
	end
	return results
end

--- Parks that used to carry the name. The same History table as the attractions,
-- read from the other side of the discriminator: a park row never sets
-- LocationOrdering, and Position 1 is the name the park goes by now.
local function queryFormerParkNames(nameCondition)
	local rows = cargo.query(
		'History, Amusement_Parks',
		'History.Name=FormerName, Amusement_Parks.Name=CurrentName, '
			.. 'Amusement_Parks._pageTitle=PageTitle, Amusement_Parks.Country=Country',
		{
			where = 'History.Type="name" AND History.Position > 1'
				.. ' AND History.LocationOrdering IS NULL'
				.. ' AND (' .. nameCondition .. ')'
				.. ' AND History._pageNamespace = 0'
				.. ' AND Amusement_Parks._pageID IS NOT NULL',
			join = 'History._pageID=Amusement_Parks._pageID',
			groupBy = 'History._pageName, History.Name',
		}
	)

	local results = {}
	for i=1,#rows do
		local formerName = emptyToNil(rows[i].FormerName)
		local currentName = emptyToNil(rows[i].CurrentName)
		local pageTitle = emptyToNil(rows[i].PageTitle)
		-- A name the park has since taken up again is already listed under it.
		if formerName ~= nil and pageTitle ~= nil and formerName ~= currentName then
			table.insert(results, {
				_pageTitle = pageTitle,
				Name = formerName,
				CurrentName = currentName,
				Country = emptyToNil(rows[i].Country),
			})
		end
	end
	return results
end

local ATTRACTION_TABLES = {
	{ name = 'Roller_Coasters', hasOwner = true },
	{ name = 'Rides',           hasOwner = true },
	{ name = 'Water_Slides',    hasOwner = false },
}

--- Former names from all three attraction tables at once, for the see also and
-- contains sections, which pool the attraction types into one list.
local function appendFormerNames(results, nameCondition)
	for _, attraction in ipairs(ATTRACTION_TABLES) do
		local formerNames = queryFormerNames(attraction.name, nameCondition, attraction.hasOwner)
		for i=1,#formerNames do
			table.insert(results, formerNames[i])
		end
	end
end

-- Every article with the name has to land in one list or the other, so current
-- is whatever isn't former. Naming the current statuses instead left out
-- anything in storage, under refurbishment, planned or cancelled. A blank Status
-- can be NULL, which <> never matches.
local IS_FORMER = '(Status="defunct" OR Status="unknown")'
local IS_CURRENT = '(Status IS NULL OR (Status<>"defunct" AND Status<>"unknown"))'

function p.disamb(frame)
	local args = getArgs(frame)
	local name = mw.title.getCurrentTitle().text
	if args.Name ~= nil then
		name = args.Name
	end
	local forms = apostropheForms(name)
	-- The name history is searched the same three ways as the attraction tables
	-- themselves: the name exactly, names it starts, names it appears inside.
	local formerNameExact = nameIs('History.Name', forms, true)
	local formerNameStartsWith = nameStartsWith('History.Name', forms)
	local formerNameContains = nameContains('History.Name', forms)
	-- Products
	local productResults = queryProducts(nameIs('Name', forms))
    local listItemsProducts = {}
	for i=1,#productResults do
		insertProductListItem(listItemsProducts, productResults, i)
	end
	local listProducts = listModule.bulleted(listItemsProducts)
	-- Amusement parks
	local parkResults=cargo.query('Amusement_Parks','Name, _pageTitle, Country, Status',{where = nameIs('Name', forms) .. ' AND ' .. IS_CURRENT, groupBy = '_pageTitle'})
	local parkResultsPast=cargo.query('Amusement_Parks','Name, _pageTitle, Country, Status',{where = nameIs('Name', forms) .. ' AND ' .. IS_FORMER, groupBy = '_pageTitle'})
	
	local parkFormerNames = queryFormerParkNames(formerNameExact)
	for i=1,#parkFormerNames do
		table.insert(parkResultsPast, parkFormerNames[i])
	end
	table.sort(parkResults, function(a,b) return getSortKey(a) < getSortKey(b) end)
	table.sort(parkResultsPast, function(a,b) return getSortKey(a) < getSortKey(b) end)
    local listItemsParks = {}
    local listItemsParksPast = {}
	for i=1,#parkResults do
		insertParkListItem(listItemsParks, parkResults, i)
	end
	for i=1,#parkResultsPast do
		insertParkListItem(listItemsParksPast, parkResultsPast, i)
	end
	local listParks = listModule.bulleted(listItemsParks)
	local listParksPast = listModule.bulleted(listItemsParksPast)
	-- Coasters
	local coasterResults=cargo.query('Roller_Coasters','Name, CONCAT(Park)=Park,Owner, _pageTitle, Location',{where = nameIs('Name', forms, true) .. ' AND ' .. IS_CURRENT, groupBy = '_pageTitle'})
	local coasterResultsPast=cargo.query('Roller_Coasters','Name, CONCAT(Park)=Park,Owner, _pageTitle, Location',{where = nameIs('Name', forms, true) .. ' AND ' .. IS_FORMER, groupBy = '_pageTitle'})
	local coasterResultsPastLocations=cargo.query('Roller_Coaster_Past_Locations, Roller_Coasters','Roller_Coaster_Past_Locations.Name=Name, CONCAT(Roller_Coaster_Past_Locations.Park)=Park,CONCAT(Roller_Coaster_Past_Locations.Owner)=Owner,Roller_Coaster_Past_Locations._pageTitle=_pageTitle, Roller_Coasters._pageTitle=CoasterPageTitle, Roller_Coaster_Past_Locations.Location=Location',{where = nameIs('Roller_Coaster_Past_Locations.Name', forms, true),groupBy = 'Roller_Coaster_Past_Locations.Park', join = 'Roller_Coaster_Past_Locations._pageID = Roller_Coasters._pageID'})

	for i=1,#coasterResultsPastLocations do
		if coasterResultsPastLocations[i].CoasterPageTitle ~= nil then
			table.insert(coasterResultsPast,coasterResultsPastLocations[i])
		end
	end
	local coasterFormerNames = queryFormerNames('Roller_Coasters', formerNameExact, true)
	for i=1,#coasterFormerNames do
		table.insert(coasterResultsPast, coasterFormerNames[i])
	end
	table.sort(coasterResults, function(a,b) return getSortKey(a) < getSortKey(b) end) -- required in case there are any coasters beginning with "The"
	table.sort(coasterResultsPast, function(a,b) return getSortKey(a) < getSortKey(b) end)
    local listItemsCoasters = {}
    local listItemsCoastersPast = {}
	for i=1,#coasterResults do
		insertListItem(listItemsCoasters, coasterResults, i)
	end
	for i=1,#coasterResultsPast do
		insertListItem(listItemsCoastersPast, coasterResultsPast, i)
	end
	local listCoasters = listModule.bulleted(listItemsCoasters)
	local listCoastersPast = listModule.bulleted(listItemsCoastersPast)
	
	-- Rides
	local rideResults=cargo.query('Rides','Name, CONCAT(Park)=Park,Owner, _pageTitle, Location',{where = nameIs('Name', forms, true) .. ' AND ' .. IS_CURRENT, groupBy = '_pageTitle'})
	local rideResultsPast=cargo.query('Rides','Name, CONCAT(Park)=Park,Owner, _pageTitle, Location',{where = nameIs('Name', forms, true) .. ' AND ' .. IS_FORMER, groupBy = '_pageTitle'})
	local rideResultsPastLocations=cargo.query('Roller_Coaster_Past_Locations, Rides','Roller_Coaster_Past_Locations.Name=Name, CONCAT(Roller_Coaster_Past_Locations.Park)=Park,CONCAT(Roller_Coaster_Past_Locations.Owner)=Owner,Roller_Coaster_Past_Locations._pageTitle=_pageTitle, Rides._pageTitle=RidesPageTitle, Rides.Location=Location',{where = nameIs('Roller_Coaster_Past_Locations.Name', forms, true),groupBy = 'Roller_Coaster_Past_Locations.Park', join = 'Roller_Coaster_Past_Locations._pageID = Rides._pageID'})
	for i=1,#rideResultsPastLocations do
		if rideResultsPastLocations[i].RidesPageTitle ~= nil then
			table.insert(rideResultsPast,rideResultsPastLocations[i])
		end
	end
	local rideFormerNames = queryFormerNames('Rides', formerNameExact, true)
	for i=1,#rideFormerNames do
		table.insert(rideResultsPast, rideFormerNames[i])
	end
	table.sort(rideResults, function(a,b) return getSortKey(a) < getSortKey(b) end) -- required in case there are any rides beginning with "The"
	table.sort(rideResultsPast, function(a,b) return getSortKey(a) < getSortKey(b) end)
    local listItemsRides = {}
    local listItemsRidesPast = {}
	for i=1,#rideResults do
		insertListItem(listItemsRides, rideResults, i)
	end
	for i=1,#rideResultsPast do
		insertListItem(listItemsRidesPast, rideResultsPast, i)
	end
	local listRides = listModule.bulleted(listItemsRides)
	local listRidesPast = listModule.bulleted(listItemsRidesPast)
	-- Water slides
	local slideResults=cargo.query('Water_Slides','Name, CONCAT(Park)=Park, _pageTitle, Location',{where = nameIs('Name', forms, true) .. ' AND ' .. IS_CURRENT, groupBy = '_pageTitle'})
	local slideResultsPast=cargo.query('Water_Slides','Name, CONCAT(Park)=Park, _pageTitle, Location',{where = nameIs('Name', forms, true) .. ' AND ' .. IS_FORMER, groupBy = '_pageTitle'})
	local slideResultsPastLocations=cargo.query('Roller_Coaster_Past_Locations, Water_Slides','Roller_Coaster_Past_Locations.Name=Name, CONCAT(Roller_Coaster_Past_Locations.Park)=Park, Roller_Coaster_Past_Locations._pageTitle=_pageTitle, Water_Slides._pageTitle=SlidePageTitle, Roller_Coaster_Past_Locations.Location=Location',{where = nameIs('Roller_Coaster_Past_Locations.Name', forms, true), groupBy = 'Roller_Coaster_Past_Locations.Park', join = 'Roller_Coaster_Past_Locations._pageID = Water_Slides._pageID'})
	for i=1,#slideResultsPastLocations do
		if slideResultsPastLocations[i].SlidePageTitle ~= nil then
			table.insert(slideResultsPast,slideResultsPastLocations[i])
		end
	end
	local slideFormerNames = queryFormerNames('Water_Slides', formerNameExact, false)
	for i=1,#slideFormerNames do
		table.insert(slideResultsPast, slideFormerNames[i])
	end
	table.sort(slideResults, function(a,b) return getSortKey(a) < getSortKey(b) end) -- required in case there are any slides beginning with "The"
	table.sort(slideResultsPast, function(a,b) return getSortKey(a) < getSortKey(b) end)
    local listItemsSlides = {}
    local listItemsSlidesPast = {}
	for i=1,#slideResults do
		insertListItem(listItemsSlides, slideResults, i)
	end
	for i=1,#slideResultsPast do
		insertListItem(listItemsSlidesPast, slideResultsPast, i)
	end
	local listSlides = listModule.bulleted(listItemsSlides)
	local listSlidesPast = listModule.bulleted(listItemsSlidesPast)
	-- Starting with...
	local seeAlsoCoasterResults=cargo.query('Roller_Coasters','Name, CONCAT(Park)=Park, CONCAT(Owner)=Owner, _pageTitle, Location',{where = nameStartsWith('Name', forms), groupBy = '_pageTitle'})
	local seeAlsoRideResults=cargo.query('Rides','Name, CONCAT(Park)=Park, CONCAT(Owner)=Owner, _pageTitle, Location',{where = nameStartsWith('Name', forms), groupBy = '_pageTitle'})
	local seeAlsoSlideResults=cargo.query('Water_Slides','Name, CONCAT(Park)=Park, _pageTitle, Location',{where = nameStartsWith('Name', forms), groupBy = '_pageTitle'})
	local seeAlsoAttractionResultsPastLocations=cargo.query('Roller_Coaster_Past_Locations','CONCAT(Roller_Coaster_Past_Locations.Park)=Park,CONCAT(Roller_Coaster_Past_Locations.Owner)=Owner,_pageTitle, Location',{where = nameStartsWith('Name', forms), groupBy = 'Roller_Coaster_Past_Locations.Park'})
	local seeAlsoParkResults=cargo.query('Amusement_Parks','Name, _pageTitle, Country',{where = nameStartsWith('Name', forms), groupBy = '_pageTitle'})
	local seeAlsoProductResults = queryProducts(nameStartsWith('Name', forms))

	local seeAlsoAttractionResults = {}
	for i=1,#seeAlsoCoasterResults do
		table.insert(seeAlsoAttractionResults, seeAlsoCoasterResults[i])
	end
	for i=1,#seeAlsoRideResults do
		table.insert(seeAlsoAttractionResults, seeAlsoRideResults[i])
	end
	for i=1,#seeAlsoSlideResults do
		table.insert(seeAlsoAttractionResults, seeAlsoSlideResults[i])
	end
	for i=1,#seeAlsoAttractionResultsPastLocations do
		if seeAlsoAttractionResultsPastLocations[i]._pageTitle ~= nil then
			table.insert(seeAlsoAttractionResults, seeAlsoAttractionResultsPastLocations[i])
		end
	end
	appendFormerNames(seeAlsoAttractionResults, formerNameStartsWith)
	table.sort(seeAlsoAttractionResults, function(a,b) return getSortKey(a) < getSortKey(b) end) -- required in case there are any rides beginning with "The"
	local seeAlsoParkFormerNames = queryFormerParkNames(formerNameStartsWith)
	for i=1,#seeAlsoParkFormerNames do
		table.insert(seeAlsoParkResults, seeAlsoParkFormerNames[i])
	end
	table.sort(seeAlsoParkResults, function(a,b) return getSortKey(a) < getSortKey(b) end)
    local listItemsSeeAlsoAttractions = {}
	for i=1,#seeAlsoAttractionResults do
		insertListItem(listItemsSeeAlsoAttractions, seeAlsoAttractionResults, i)
	end
	local seeAlsoListAttractions = listModule.bulleted(listItemsSeeAlsoAttractions)
    local listItemsSeeAlsoParks = {}
	for i=1,#seeAlsoParkResults do
		insertParkListItem(listItemsSeeAlsoParks, seeAlsoParkResults, i)
	end
	local seeAlsoListParks = listModule.bulleted(listItemsSeeAlsoParks)
    local listItemsSeeAlsoProducts = {}
	for i=1,#seeAlsoProductResults do
		insertProductListItem(listItemsSeeAlsoProducts, seeAlsoProductResults, i)
	end
	local seeAlsoListProducts = listModule.bulleted(listItemsSeeAlsoProducts)
	
	-- Contains...
	local containsCoasterResults=cargo.query('Roller_Coasters','Name, CONCAT(Park)=Park, CONCAT(Owner)=Owner, _pageTitle, Location',{where = nameContains('Name', forms), groupBy = '_pageTitle'})
	local containsRideResults=cargo.query('Rides','Name, CONCAT(Park)=Park, CONCAT(Owner)=Owner, _pageTitle, Location',{where = nameContains('Name', forms), groupBy = '_pageTitle'})
	local containsSlideResults=cargo.query('Water_Slides','Name, CONCAT(Park)=Park, _pageTitle, Location',{where = nameContains('Name', forms), groupBy = '_pageTitle'})
	local containsAttractionResultsPastLocations=cargo.query('Roller_Coaster_Past_Locations','CONCAT(Roller_Coaster_Past_Locations.Park)=Park,CONCAT(Roller_Coaster_Past_Locations.Owner)=Owner,_pageTitle, Location',{where = nameContains('Name', forms), groupBy = 'Roller_Coaster_Past_Locations.Park'})
	local containsParkResults=cargo.query('Amusement_Parks','Name, _pageTitle, Country',{where = nameContains('Name', forms), groupBy = '_pageTitle'})
	local containsProductResults = queryProducts(nameContains('Name', forms))

	local containsAttractionResults = {}
	for i=1,#containsCoasterResults do
		table.insert(containsAttractionResults, containsCoasterResults[i])
	end
	for i=1,#containsRideResults do
		table.insert(containsAttractionResults, containsRideResults[i])
	end
	for i=1,#containsSlideResults do
		table.insert(containsAttractionResults, containsSlideResults[i])
	end
	for i=1,#containsAttractionResultsPastLocations do
		if containsAttractionResultsPastLocations[i]._pageTitle ~= nil then
			table.insert(containsAttractionResults, containsAttractionResultsPastLocations[i])
		end
	end
	appendFormerNames(containsAttractionResults, formerNameContains)
	table.sort(containsAttractionResults, function(a,b) return getSortKey(a) < getSortKey(b) end) -- required in case there are any rides beginning with "The"
	local containsParkFormerNames = queryFormerParkNames(formerNameContains)
	for i=1,#containsParkFormerNames do
		table.insert(containsParkResults, containsParkFormerNames[i])
	end
	table.sort(containsParkResults, function(a,b) return getSortKey(a) < getSortKey(b) end)
    local listItemsContainsAttractions = {}
	for i=1,#containsAttractionResults do
		insertListItem(listItemsContainsAttractions, containsAttractionResults, i)
	end
	local containsListAttractions = listModule.bulleted(listItemsContainsAttractions)
    local listItemsContainsParks = {}
	for i=1,#containsParkResults do
		insertParkListItem(listItemsContainsParks, containsParkResults, i)
	end
	local containsListParks = listModule.bulleted(listItemsContainsParks)
    local listItemsContainsProducts = {}
	for i=1,#containsProductResults do
		insertProductListItem(listItemsContainsProducts, containsProductResults, i)
	end
	local containsListProducts = listModule.bulleted(listItemsContainsProducts)
	-- Output
	local htmlOutput = mw.html.create('div')
	htmlOutput:wikitext(frame:expandTemplate{ title = 'disambig'})
	htmlOutput:newline()
	if listProducts ~= "" then
		htmlOutput:wikitext("The wiki has articles on the following products named ''" .. name .. "'':"):wikitext(listProducts)
	end
	if listParks ~= "" then
		htmlOutput:wikitext("The wiki has articles on the following amusement parks named ''" .. name .. "'':"):wikitext(listParks)
	end
	if listParksPast ~= "" then
		htmlOutput:wikitext("The wiki has articles on the following amusement parks formerly named ''" .. name .. "'':"):wikitext(listParksPast)
	end
	if listCoasters ~= "" then
		htmlOutput:wikitext("The wiki has articles on the following coasters named ''" .. name .. "'':"):wikitext(listCoasters)
	end
	if listCoastersPast ~= "" then
		htmlOutput:wikitext("The wiki has articles on the following coasters formerly named ''" .. name .. "'':"):wikitext(listCoastersPast)
	end
	if listRides ~= "" then
		htmlOutput:wikitext("The wiki has articles on the following rides named ''" .. name .. "'':"):wikitext(listRides)
	end
	if listRidesPast ~= "" then
		htmlOutput:wikitext("The wiki has articles on the following rides formerly named ''" .. name .. "'':"):wikitext(listRidesPast)
	end
	if listSlides ~= "" then
		htmlOutput:wikitext("The wiki has articles on the following water slides named ''" .. name .. "'':"):wikitext(listSlides)
	end
	if listSlidesPast ~= "" then
		htmlOutput:wikitext("The wiki has articles on the following water slides formerly named ''" .. name .. "'':"):wikitext(listSlidesPast)
	end
	if seeAlsoListAttractions ~= "" then
		htmlOutput:wikitext("The following attractions start with ''" .. name .. "'':"):wikitext(seeAlsoListAttractions)
	end
	if seeAlsoListParks ~= "" then
		htmlOutput:wikitext("The following amusement parks start with ''" .. name .. "'':"):wikitext(seeAlsoListParks)
	end
	if seeAlsoListProducts ~= "" then
		htmlOutput:wikitext("The following products start with ''" .. name .. "'':"):wikitext(seeAlsoListProducts)
	end
	if containsListAttractions ~= "" then
		htmlOutput:wikitext("The following attractions contain the phrase ''" .. name .. "'':"):wikitext(containsListAttractions)
	end
	if containsListParks ~= "" then
		htmlOutput:wikitext("The following amusement parks contain the phrase ''" .. name .. "'':"):wikitext(containsListParks)
	end
	if containsListProducts ~= "" then
		htmlOutput:wikitext("The following products contain the phrase ''" .. name .. "'':"):wikitext(containsListProducts)
	end
	if args.seeAlso ~= nil then
		htmlOutput:newline()
		htmlOutput:wikitext("See also:")
		htmlOutput:newline()
		htmlOutput:wikitext(args.seeAlso)
	end
	return htmlOutput
end

return p
