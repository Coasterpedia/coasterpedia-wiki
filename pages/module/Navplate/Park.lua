local NavplatePark = {}

local metatable = {}
local methodtable = {}

metatable.__index = methodtable

local cargo = mw.ext.cargo
local navplate = require( 'Module:Navplate' )
local cargoUtils = require( 'Module:CargoUtils' )
local placeholderTitle = require( 'Module:PlaceholderTitle' )
local fuzzyDate = require( 'Module:FuzzyDate' )
local parkRoster = require( 'Module:ParkRoster' )
local travelling = require( 'Module:Travelling' )

--- Statuses that put a row under Former: you can't ride it here now. Stored
--- counts as gone, whether the status or the Location says so.
local NOT_HERE = { defunct = true, unknown = true, cancelled = true, [ 'in storage' ] = true }

local LIST_FOR = { Roller_Coasters = 'Coasters', Rides = 'Rides', Water_Slides = 'Slides' }

--- The years that tell two same-named attractions apart: "1989–1997", or
--- "1989" while it runs. The EDTF also holds an uncertain date, such as
--- "1989 or earlier", that leaves YEAR(Opened) empty.
local function years( row )
	local from = row.OpenedEdtf or row.Opened
	local to = row.ClosedEdtf or row.Closed
	local opened = from and fuzzyDate.format( tostring( from ), { year = true } )
	if not opened then return nil end
	local closed = to and fuzzyDate.format( tostring( to ), { year = true } )
	if closed and closed ~= opened then return fuzzyDate.span( tostring( from ), tostring( to ) ) end
	return opened
end

--- @param cargoResult table Rows from getParkLists, or getPresentCargoData / getFormerCargoData
--- @param placeholders table Set of page names with a placeholder title
function methodtable.processCargoData( self, cargoResult, placeholders )
	-- A placeholder page goes by its title, in italics: its stored Name is
	-- often just "Unknown".
	for _, row in ipairs( cargoResult ) do
		if row.PageName and placeholders[ row.PageName ] then
			row.SortName = placeholderTitle.label( row.PageName )
			row.Name = '[[' .. row.PageName .. "|''" .. row.SortName .. "'']]"
		end
	end

	table.sort( cargoResult, function( a, b ) return ( a.SortName or '' ) < ( b.SortName or '' ) end )

	local outputData = ''
	for _, v1 in ipairs( cargoResult ) do
		local match = false
		for _, v2 in ipairs( cargoResult ) do
			if v1.SortName == v2.SortName and v1.Name ~= v2.Name then
				match = true
			end
		end
		
		if (v1.Name ~= nil) then
			outputData = outputData .. v1.Name
		elseif (v1.PageName ~= nil) then
			outputData = outputData .. '[[' .. v1.PageName .. '|' .. v1.PageName:gsub("%(.*", "") .. ']]'
		end
		
		if match == true then
			outputData = outputData .. '<div style="color: var(--color-subtle); margin-left: -2px; display: inline-block;">'
			local span = years( v1 )
			if span then
				outputData = outputData .. '(' .. span .. ')'
			else
				outputData = outputData .. "''(unknown)''"
			end
			outputData = outputData .. '</div>'
		end
	end

	return outputData
end

--- @param queryTable string The attraction table to list from
--- @param column string The column to match the subject against. Owner plates
---   only now: park plates come from getParkLists.
--- @param links table Every title the subject page is reachable by
--- @return table rows, formatted later by processCargoData
function methodtable.getPresentCargoData( self, queryTable, column, links )
	return cargo.query(queryTable, "CONCAT( '[[',_pageTitle, '|',Name,']]' )=Name,YEAR(Opened)=Opened,YEAR(Closed)=Closed,Opened_EDTF=OpenedEdtf,Closed_EDTF=ClosedEdtf,COALESCE(Name,_pageName)=SortName,_pageName=PageName", {
		where = cargoUtils.buildWikilinkMatchClause(queryTable .. '.' .. column, links) .. ' AND Status NOT IN ("defunct", "unknown", "cancelled")',
		groupBy = '_pageID'
	}) or {}
end

--- @param queryTable string The attraction table to list from
--- @param column string The column to match the subject against, as above
--- @param links table Every title the subject page is reachable by
--- @return table rows, formatted later by processCargoData
function methodtable.getFormerCargoData( self, queryTable, column, links )
	local cargoResult = cargo.query(queryTable, "CONCAT( '[[',_pageTitle, '|',Name,']]' )=Name,YEAR(Opened)=Opened,YEAR(Closed)=Closed,Opened_EDTF=OpenedEdtf,Closed_EDTF=ClosedEdtf,COALESCE(Name,_pageName)=SortName,_pageName=PageName", {
		where = cargoUtils.buildWikilinkMatchClause(queryTable .. '.' .. column, links) .. ' AND Status IN ("defunct", "unknown", "cancelled")',
		groupBy = '_pageID'
	}) or {}

	local pastResult = cargo.query('Roller_Coaster_Past_Locations,' .. queryTable .. '=RideTable',
		"COALESCE(Roller_Coaster_Past_Locations.Name, RideTable.Name, Roller_Coaster_Past_Locations._pageName)=SortName,CONCAT( '[[', Roller_Coaster_Past_Locations._pageTitle, '|',IF(Roller_Coaster_Past_Locations.Name IS NULL, RideTable.Name, Roller_Coaster_Past_Locations.Name),']]' )=Name,YEAR(Roller_Coaster_Past_Locations.Opened)=Opened,YEAR(Roller_Coaster_Past_Locations.Closed)=Closed,Roller_Coaster_Past_Locations.Opened_EDTF=OpenedEdtf,Roller_Coaster_Past_Locations.Closed_EDTF=ClosedEdtf,Roller_Coaster_Past_Locations._pageName=PageName", {
		where = cargoUtils.buildWikilinkMatchClause('Roller_Coaster_Past_Locations.' .. column, links),
		join = 'RideTable._pageID = Roller_Coaster_Past_Locations._pageID',
		groupBy = 'Roller_Coaster_Past_Locations._pageID'
	}) or {}

	for k,v in pairs(pastResult) do
		table.insert(cargoResult, v)
	end

	return cargoResult
end

--- A park's six lists, from Module:ParkRoster: its current rows, plus the past
--- stints of attractions that have since moved on.
---
--- @param links table Every title the park page is reachable by
--- @return table { presentCoasters, presentRides, presentSlides, formerCoasters, formerRides, formerSlides }
function methodtable.getParkLists( self, parkName, links )
	local lists = {}
	for _, list in pairs( LIST_FOR ) do
		lists[ 'present' .. list ], lists[ 'former' .. list ] = {}, {}
	end

	local seen = {}
	for _, r in ipairs( parkRoster.getRoster( parkName, { titles = links } ) ) do
		-- A stint whose attraction has no page left has no list to go in.
		local list = LIST_FOR[ r.present and r.source or r.currentTable ]
		if list and not seen[ list .. '#' .. r.page ] then
			seen[ list .. '#' .. r.page ] = true
			local here = r.present and not NOT_HERE[ mw.ustring.lower( r.status or '' ) ]
				and travelling.classify( r.park, r.owner, r.location ).kind ~= 'storage'
			table.insert( lists[ ( here and 'present' or 'former' ) .. list ], {
				PageName = r.page,
				SortName = r.name or r.page,
				Name = r.name and ( '[[' .. r.page .. '|' .. r.name .. ']]' ) or nil,
				Opened = r.opened, Closed = r.closed,
				OpenedEdtf = r.openedEdtf, ClosedEdtf = r.closedEdtf,
			} )
		end
	end
	return lists
end

function methodtable.getParkNames( self )
	-- If page is a park
	local parkQuery = cargo.query("Amusement_Parks", "_pageTitle=PageTitle", {where = '_pageID = ' .. mw.title.getCurrentTitle().id})
	if #parkQuery > 0 then
		return {{ 
			name = parkQuery[1].PageTitle, 
			current = true
		}}
	end
	
	local function getPrimaryPark()
		local function parkQuery(tableName)
			return cargo.query(tableName, "Park", {where = '_pageID = ' .. mw.title.getCurrentTitle().id})
		end

		local coasterQuery = parkQuery("Roller_Coasters")
		if #coasterQuery > 0 then
			return coasterQuery[1].Park
		end
		
		local ridesQuery = parkQuery("Rides")
		if #ridesQuery > 0 then
			return ridesQuery[1].Park
		end
		
		local slidesQuery = parkQuery("Water_Slides")
		if #slidesQuery > 0 then
			return slidesQuery[1].Park
		end
		
		-- Cargo may not have stored a new page's row when the save renders it.
		navplate.notCached()
		error("Couldn't find this page in the wiki's data. Save it again to add it.")
	end

	local primaryPark = cargoUtils.cleanParameter(getPrimaryPark())

	local parks = {}
	
	if (primaryPark ~= nil) then
		table.insert(parks, {
			name = primaryPark,
			current = true
		})
	end
	
	local previousParks = cargo.query("Roller_Coaster_Past_Locations", "Park", {
		where = '_pageID = ' .. mw.title.getCurrentTitle().id, 
		groupBy = 'Park',
		orderBy = 'Ordering'
	})
	for k,v in pairs(previousParks) do
		local cleanPark = cargoUtils.cleanParameter(v.Park)
		if cleanPark ~= nil then
			table.insert(parks, { name = cleanPark, current = false })
		end
	end
	
	local deduplicatedParks = {}
	for k1, v1 in pairs( parks ) do
		local matches = false
		for k2, v2 in pairs( deduplicatedParks ) do
			if v1.name == v2.name then
				matches = true
			end
		end

		if matches == false then
			table.insert(deduplicatedParks, v1)
		end
	end

	return deduplicatedParks
end

--- Every owner this attraction has or had, current spell first, then
--- past locations in Ordering order. Only wikilinked owners are returned:
--- cleanParameter yields nil for plain text, and an owner with no article
--- has nothing to navigate to.
---
--- @return table
function methodtable.getOwnerNames( self )
	local function ownerQuery(tableName)
		return cargo.query(tableName, "Owner", {where = '_pageID = ' .. mw.title.getCurrentTitle().id})
	end

	local owners = {}

	-- Water_Slides has no Owner field, so it is deliberately not queried --
	-- an unknown field would fail the whole query.
	local function getPrimaryOwner()
		local coasterQuery = ownerQuery("Roller_Coasters")
		if #coasterQuery > 0 then
			return coasterQuery[1].Owner
		end

		local ridesQuery = ownerQuery("Rides")
		if #ridesQuery > 0 then
			return ridesQuery[1].Owner
		end

		return nil
	end

	local primaryOwner = cargoUtils.cleanParameter(getPrimaryOwner())

	if (primaryOwner ~= nil) then
		table.insert(owners, {
			name = primaryOwner,
			current = true
		})
	end

	local previousOwners = cargo.query("Roller_Coaster_Past_Locations", "Owner", {
		where = '_pageID = ' .. mw.title.getCurrentTitle().id,
		groupBy = 'Owner',
		orderBy = 'Ordering'
	})
	for k,v in pairs(previousOwners) do
		local cleanOwner = cargoUtils.cleanParameter(v.Owner)
		if cleanOwner ~= nil then
			table.insert(owners, { name = cleanOwner, current = false })
		end
	end

	local deduplicatedOwners = {}
	for k1, v1 in pairs( owners ) do
		local matches = false
		for k2, v2 in pairs( deduplicatedOwners ) do
			if v1.name == v2.name then
				matches = true
			end
		end

		if matches == false then
			table.insert(deduplicatedOwners, v1)
		end
	end

	return deduplicatedOwners
end

--- Outputs the table
---
--- @return string
function methodtable.make( self )
	if (mw.title.getCurrentTitle().id == 0) then
		return navplate.unsaved()
	end
	
	if mw.title.getCurrentTitle().namespace ~= 0 then
		return navplate.navplateTemplate({args = {title = 'Navboxes only appear on articles'}}) .. '[[Category:Navboxes not in main namespace]]'
	end
	
	local parkNames = self:getParkNames()
	local parks = {}
	
	for k, parkName in pairs( parkNames ) do
		local entry = self:getParkLists(parkName.name, cargoUtils.findAllTitlesForPage(parkName.name))
		entry.parkName = parkName.name
		entry.current = parkName.current
		table.insert(parks, entry)
	end

	local owners = {}

	for k, ownerName in pairs( self:getOwnerNames() ) do
		local ownerLinks = cargoUtils.findAllTitlesForPage(ownerName.name)

		table.insert(owners, {
			ownerName = ownerName.name,
			current = ownerName.current,
			presentCoasters = self:getPresentCargoData('Roller_Coasters', 'Owner', ownerLinks),
			presentRides = self:getPresentCargoData('Rides', 'Owner', ownerLinks),
			formerCoasters = self:getFormerCargoData('Roller_Coasters', 'Owner', ownerLinks),
			formerRides = self:getFormerCargoData('Rides', 'Owner', ownerLinks)
		})
	end

	-- One placeholder lookup for every list, then format them all.
	local LISTS = { 'presentCoasters', 'presentRides', 'presentSlides', 'formerCoasters', 'formerRides', 'formerSlides' }
	local pageNames = {}
	for _, group in ipairs( { parks, owners } ) do
		for _, entry in ipairs( group ) do
			for _, key in ipairs( LISTS ) do
				for _, row in ipairs( entry[ key ] or {} ) do
					if row.PageName then table.insert( pageNames, row.PageName ) end
				end
			end
		end
	end
	local placeholders = placeholderTitle.set( pageNames )
	for _, group in ipairs( { parks, owners } ) do
		for _, entry in ipairs( group ) do
			for _, key in ipairs( LISTS ) do
				if entry[ key ] then entry[ key ] = self:processCargoData( entry[ key ], placeholders ) end
			end
		end
	end

	local output = ''
	for k, park in pairs( parks ) do
		local args = {
			id = park.parkName,
			open = tostring(park.current),
			title = '[[' .. park.parkName .. '|' .. park.parkName:gsub("%(.*", "") .. ']]',
			header1 = ((park.presentCoasters ~= '' or park.presentRides ~= '' or park.presentSlides ~= '') and 'Present' or nil),
			label2 = 'Coasters',
			list2 = park.presentCoasters,
			label3 = 'Attractions',
			list3 = park.presentRides,
			label4 = 'Water slides',
			list4 = park.presentSlides,
			header5 = ((park.formerCoasters ~= '' or park.formerRides ~= '' or park.formerSlides ~= '') and 'Former' or nil),
			label6 = 'Coasters',
			list6 = park.formerCoasters,
			label7 = 'Attractions',
			list7 = park.formerRides,
			label8 = 'Water slides',
			list8 = park.formerSlides,
		}
		output = output .. tostring(navplate.navplateTemplate({args = args}))
	end

	for k, owner in pairs( owners ) do
		local hasPresent = owner.presentCoasters ~= '' or owner.presentRides ~= ''
		local hasFormer = owner.formerCoasters ~= '' or owner.formerRides ~= ''

		-- Water slides are absent because Water_Slides has no Owner field.
		if hasPresent or hasFormer then
			local args = {
				id = owner.ownerName,
				open = tostring(owner.current),
				subtitle = 'Owner',
				title = '[[' .. owner.ownerName .. '|' .. owner.ownerName:gsub("%(.*", "") .. ']]',
				header1 = (hasPresent and 'Present' or nil),
				label2 = 'Coasters',
				list2 = owner.presentCoasters,
				label3 = 'Attractions',
				list3 = owner.presentRides,
				header4 = (hasFormer and 'Former' or nil),
				label5 = 'Coasters',
				list5 = owner.formerCoasters,
				label6 = 'Attractions',
				list6 = owner.formerRides,
			}
			output = output .. tostring(navplate.navplateTemplate({args = args}))
		end
	end

	return output
end

--- Set the frame and load args
--- @param frame table
function methodtable.setFrame( self, frame )
	self.currentFrame = frame
	self.frameArgs = require( 'Module:Arguments' ).getArgs( frame )
end

--- New Instance
---
--- @return table NavplatePark
function NavplatePark.new( self )
    local instance = {}
    setmetatable( instance, metatable )
    return instance
end


--- "Main" entry point
---
--- @param frame table Invocation frame
--- @return string
function NavplatePark.main( frame )
    local instance = NavplatePark:new()
	instance:setFrame( frame )

    return instance:make()
end

return NavplatePark
