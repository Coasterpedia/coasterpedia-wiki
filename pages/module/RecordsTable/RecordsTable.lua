require("strict");
local tables = require('Module:Tables')
local getArgs = require('Module:Arguments').getArgs
local hatnote = require( 'Module:Hatnote' )._hatnote
local cargoUtils = require( 'Module:CargoUtils' )
local tableUtils = require( 'Module:TableUtils' )
local cargo = mw.ext.cargo
local lang = mw.language.new("en")

local p = {}

local function table_insert(args)
	local insert_args = {text=args.text}
	if (args.class) then
		insert_args.attr = {["class"] = args.class}
	end
	if (args.colspan) then
		insert_args.attr = {["colspan"] = args.colspan}
	end
	if (args.tag) then
		insert_args.tag = args.tag
	end
	table.insert(args.field, insert_args)
end
local function round(num, numDecimalPlaces)
	if (num) == nil then
		return num
	else
		local mult = 10^(numDecimalPlaces or 0)
		return math.floor(num * mult + 0.5) / mult
	end
end
local function ordinal_numbers(n)
  local ordinal, digit = {"st", "nd", "rd"}, string.sub(n, -1)
  if tonumber(digit) > 0 and tonumber(digit) <= 3 and string.sub(n,-2) ~= 11 and string.sub(n,-2) ~= 12 and string.sub(n,-2) ~= 13 then
    return n .. ordinal[tonumber(digit)]
  else
    return n .. "th"
  end
end
local function get_table(args)
	local tables
	if (args.type == 'Park') then
		tables = 'Amusement_Parks'
	elseif (args.type == 'Coaster') then
		tables = 'Roller_Coasters'
	elseif (args.type == 'Ride') then
		tables = 'Rides'
	else
		error("expected 'type' argument to be one of 'Park', 'Coaster', or 'Ride', instead got '" .. args.type .. "'")
	end

    local fields = '_pageTitle,Name,Location,Country,Opened,Opened__precision,Status'
    local where = '_pageNamespace = 0 AND Country IS NOT null'
    local orderBy

    if (args.type ~= 'Park') then
    	fields = fields .. ',Manufacturer,Park,Owner'
    end
    if (args.continent == 'Europe') then
		where = where .. [[ AND (Country = "Albania"
			OR Country = "Armenia"
			OR Country = "Austria"
		    OR Country = "Azerbaijan"
		    OR Country = "Belarus"
		    OR Country = "Belgium"
		    OR Country = "Bosnia and Herzegovina"
		    OR Country = "Bulgaria"
		    OR Country = "Croatia"
		    OR Country = "Cyprus"
		    OR Country = "Czechia"
		    OR Country = "Denmark"
		    OR Country = "Estonia"
		    OR Country = "Finland"
		    OR Country = "France"
		    OR Country = "Georgia"
		    OR Country = "Germany"
		    OR Country = "Greece"
		    OR Country = "Hungary"
		    OR Country = "Iceland"
		    OR Country = "Ireland"
		    OR Country = "Italy"
		    OR Country = "Kazakhstan"
		    OR Country = "Kosovo"
		    OR Country = "Latvia"
		    OR Country = "Liechtenstein"
		    OR Country = "Lithuania"
		    OR Country = "Luxembourg"
		    OR Country = "Malta"
		    OR Country = "Moldova"
		    OR Country = "Monaco"
		    OR Country = "Montenegro"
		    OR Country = "Netherlands"
		    OR Country = "North Macedonia"
		    OR Country = "Norway"
		    OR Country = "Poland"
		    OR Country = "Portugal"
		    OR Country = "Romania"
		    OR Country = "Russia"
		    OR Country = "San Marino"
		    OR Country = "Serbia"
		    OR Country = "Slovakia"
		    OR Country = "Slovenia"
		    OR Country = "Spain"
		    OR Country = "Sweden"
		    OR Country = "Switzerland"
		    OR Country = "Turkey"
		    OR Country = "Ukraine"
		    OR Country = "UK")]]
    elseif (args.continent == 'North America') then
		where = where .. [[ AND (Country = "Antigua and Barbuda"
		OR Country = "Bahamas"
		OR Country = "Barbados"
		OR Country = "Belize"
		OR Country = "Canada"
		OR Country = "Costa Rica"
		OR Country = "Cuba"
		OR Country = "Dominica"
		OR Country = "Dominican Republic"
		OR Country = "El Salvador"
		OR Country = "Grenada"
		OR Country = "Guatemala"
		OR Country = "Haiti"
		OR Country = "Honduras"
		OR Country = "Jamaica"
		OR Country = "Mexico"
		OR Country = "Nicaragua"
		OR Country = "Panama"
		OR Country = "Saint Kitts and Nevis"
		OR Country = "Saint Lucia"
		OR Country = "Saint Vincent and the Grenadines"
		OR Country = "Trinidad and Tobago"
		OR Country = "USA")]]
    elseif (args.continent == 'South America') then
		where = where .. [[ AND (Country = "Argentina"
		OR Country = "Bolivia"
		OR Country = "Brazil"
		OR Country = "Chile"
		OR Country = "Colombia"
		OR Country = "Ecuador"
		OR Country = "Guyana"
		OR Country = "Paraguay"
		OR Country = "Peru"
		OR Country = "Suriname"
		OR Country = "Uruguay"
		OR Country = "Venezuela")]]
    elseif (args.continent == 'Oceania') then
		where = where .. [[ AND (Country = "Australia"
		OR Country = "Fiji"
		OR Country = "Kiribati"
		OR Country = "Marshall Islands"
		OR Country = "Micronesia"
		OR Country = "Nauru"
		OR Country = "New Zealand"
		OR Country = "Palau"
		OR Country = "Papua New Guinea"
		OR Country = "Samoa"
		OR Country = "Solomon Islands"
		OR Country = "Tonga"
		OR Country = "Tuvalu"
		OR Country = "Vanuatu")]]
    elseif (args.continent == 'Asia') then
		where = where .. [[ AND (Country = "Afghanistan"
		OR Country = "Armenia"
		OR Country = "Azerbaijan"
		OR Country = "Bahrain"
		OR Country = "Bangladesh"
		OR Country = "Bhutan"
		OR Country = "Brunei"
		OR Country = "Cambodia"
		OR Country = "China"
		OR Country = "Cyprus"
		OR Country = "Georgia"
		OR Country = "India"
		OR Country = "Indonesia"
		OR Country = "Iran"
		OR Country = "Iraq"
		OR Country = "Israel"
		OR Country = "Japan"
		OR Country = "Jordan"
		OR Country = "Kazakhstan"
		OR Country = "Kuwait"
		OR Country = "Kyrgyzstan"
		OR Country = "Laos"
		OR Country = "Lebanon"
		OR Country = "Malaysia"
		OR Country = "Maldives"
		OR Country = "Mongolia"
		OR Country = "Myanmar"
		OR Country = "Nepal"
		OR Country = "North Korea"
		OR Country = "Oman"
		OR Country = "Pakistan"
		OR Country = "Palestine"
		OR Country = "Philippines"
		OR Country = "Qatar"
		OR Country = "Russia"
		OR Country = "Saudi Arabia"
		OR Country = "Singapore"
		OR Country = "South Korea"
		OR Country = "Sri Lanka"
		OR Country = "Syria"
		OR Country = "Taiwan"
		OR Country = "Tajikistan"
		OR Country = "Thailand"
		OR Country = "Timor-Leste"
		OR Country = "Turkey"
		OR Country = "Turkmenistan"
		OR Country = "UAE"
		OR Country = "Uzbekistan"
		OR Country = "Vietnam"
		OR Country = "Yemen")]]
    elseif (args.continent == 'Africa') then
		where = where .. [[ AND (Country = "Algeria"
		OR Country = "Angola"
		OR Country = "Benin"
		OR Country = "Botswana"
		OR Country = "Burkina Faso"
		OR Country = "Burundi"
		OR Country = "Cabo Verde"
		OR Country = "Cameroon"
		OR Country = "Central African Republic"
		OR Country = "Chad"
		OR Country = "Comoros"
		OR Country = "Congo, Democratic Republic of the"
		OR Country = "Congo, Republic of the"
		OR Country = "Djibouti"
		OR Country = "Egypt"
		OR Country = "Equatorial Guinea"
		OR Country = "Eritrea"
		OR Country = "Eswatini"
		OR Country = "Ethiopia"
		OR Country = "Gabon"
		OR Country = "Gambia"
		OR Country = "Ghana"
		OR Country = "Guinea"
		OR Country = "Guinea-Bissau"
		OR Country = "Kenya"
		OR Country = "Lesotho"
		OR Country = "Liberia"
		OR Country = "Libya"
		OR Country = "Madagascar"
		OR Country = "Malawi"
		OR Country = "Mali"
		OR Country = "Mauritania"
		OR Country = "Mauritius"
		OR Country = "Morocco"
		OR Country = "Mozambique"
		OR Country = "Namibia"
		OR Country = "Niger"
		OR Country = "Nigeria"
		OR Country = "Rwanda"
		OR Country = "Sao Tome and Principe"
		OR Country = "Senegal"
		OR Country = "Seychelles"
		OR Country = "Sierra Leone"
		OR Country = "Somalia"
		OR Country = "South Africa"
		OR Country = "South Sudan"
		OR Country = "Sudan"
		OR Country = "Tanzania"
		OR Country = "Togo"
		OR Country = "Tunisia"
		OR Country = "Uganda"
		OR Country = "Zambia"
		OR Country = "Zimbabwe")]]
	end

	if (args.defunct == 'true') then
		where = where .. ' AND Status="defunct"'
		fields = fields .. ',Closed,Closed__precision'
	else
		where = where .. ' AND (Status="operating" OR Status="standing but not operating" OR Status="in storage" OR Status="under construction")'
	end
	if (args.startdate) then
		where = where .. ' AND Opened > ' .. args.startdate
	end
	if (args.record ~= nil) then
		--if (args.record ~= 'Speed' and args.record ~= 'Opened') then
		--	where = where .. [[ AND (Category1 IS NULL OR Category1 NOT LIKE '%Shuttle%')
		--		AND (Category2 IS NULL OR Category2 NOT LIKE '%Shuttle%')
		--		AND (Category3 IS NULL OR Category3 NOT LIKE '%Shuttle%')
		--		AND (Category4 IS NULL OR Category4 NOT LIKE '%Shuttle%')]]
		--end
		where = where .. ' AND ' .. args.record .. ' IS NOT NULL'
		if (args.record == 'Inversions') then
			where = where .. ' AND Inversions > 0'
		end
		if (args.record == 'Opened') then
			orderBy = 'YEAR(Opened) ASC'
			fields = fields .. ',YEAR(Opened)=Ranking'
		elseif (args.record == 'Height') then
			orderBy = 'Ranking DESC, Status'
			fields = fields .. ',IF(Roller_Coasters.Units = "imperial",Roller_Coasters.Height*0.3048,Roller_Coasters.Height)=Ranking'
		elseif (args.record == 'Drop') then
			orderBy = 'Ranking DESC'
			fields = fields .. ',IF(Roller_Coasters.Units = "imperial",Roller_Coasters.Drop*0.3048,Roller_Coasters.Drop)=Ranking'
		elseif (args.record == 'Speed') then
			orderBy = 'Ranking DESC'
			fields = fields .. ',IF(Roller_Coasters.Units = "imperial",Roller_Coasters.Speed*1.609341,Roller_Coasters.Speed)=Ranking'
		elseif (args.record == 'Length') then
			orderBy = 'Ranking DESC'
			fields = fields .. ',IF(Roller_Coasters.Units = "imperial",Roller_Coasters.Length*0.3048,Roller_Coasters.Length)=Ranking'
		else
			orderBy = args.record .. 'DESC, FIELD(Status, "planned", "under construction", "operating", "under refurbishment", "standing but not operating", "in storage")'
			fields = fields .. ',' .. args.record .. '=Ranking'
		end
	end

	if (args.category ~= nil) then
		where = where .. " AND (Category1 LIKE '%" .. args.category .. "%' OR Category2 LIKE '%" .. args.category .. "%' OR Category3 LIKE '%" .. args.category .. "%' OR Category4 LIKE '%" .. args.category .. "%')"
	end

    local tableargs = {
    	where = where,
        limit = 30,
        orderBy = orderBy
    }
    return cargo.query( tables, fields, tableargs )
end

local function create_table( args )
    local mwtable = mw.html.create('table'):addClass('wikitable sortable')
    local tabledata = get_table(args)

    if (#tabledata == 0) then
    	return hatnote(	"Nothing here yet. If you know of one, [[Coasterpedia:Article_Creator|create its article]] and it will appear here.", { icon='WikimediaUI-Notice.svg' } )
    end

    local data = {{}}

    -- Build header row
    table.insert(data[1], {text = 'Rank', tag = 'th'})
    if (args.record ~= nil) then
    	table.insert(data[1], {text = (args.record == 'Track_Length' and 'Length' or args.record), tag = 'th'})
    	mw.logObject( args.record )
	end
    table.insert(data[1], {text = 'Name', tag = 'th'})
    if (args.type ~= 'Park') then
    	table.insert(data[1], {text = 'Park', tag = 'th'})
	end
    table.insert(data[1], {text = 'Location', tag = 'th'})
    table.insert(data[1], {text = 'Opened', tag = 'th'})
	if (args.defunct == 'true') then
		table.insert(data[1], {text = 'Closed', tag = 'th'})
	end
	if (args.type ~= 'Park') then
		table.insert(data[1], {text = 'Manufacturer', tag = 'th'})
	end
    table.insert(data[1], {text = 'Record held', tag = 'th'})

	-- Build table body from Cargo query results
	local rank = 0
	local rank_value = rank
	local class = nil
    for i=1,#tabledata do
    	if rank > 9 then break end --exit before starting on entry 11.
		data[i+1] = {}
		if (tabledata[i+1].Ranking) ~= nil then
		if (round(tabledata[i].Ranking,1) == round(tabledata[i+1].Ranking,1)) then --lookahead to see if subsequent entries are tied
			mw.logObject( 'test' )
			mw.logObject( round(tabledata[i+1].Ranking,1) )
			local j = 1
			if (tabledata[i+j+1].Ranking) ~= nil then
				while (round(tabledata[i+j].Ranking,1) == round(tabledata[i+j+1].Ranking,1)) do
					j = j + 1
					mw.logObject( j )
				end
			end

		end
		end
		if (tabledata[i].Status) == "standing but not operating" then
			rank_value = "*"
			class = "rankings-notoperating"
		elseif (tabledata[i].Status) == "under construction" then
			rank_value="**"
			class = "rankings-underconstruction"
		elseif (tabledata[i].Status) == "in storage" then
			rank_value="^"
			class = "rankings-notoperating"
		else
			rank = rank + 1
			rank_value=ordinal_numbers(rank)
			if (rank == 1) then
				class = "rankings-current" --Current record holder
			else
				class= nil
			end
		end
		table_insert{field=data[i+1],text=rank_value,class=class,tag='th'}
		if (args.record ~= nil) then
			local measurement
			if (args.record == 'Height' or args.record == 'Length' or args.record == 'Track_Length') then
				measurement = ' metres'
			elseif (args.record == 'Speed') then
				measurement = ' km/h'
			elseif (args.record == 'Angle') then
				measurement = '°'
			else
				measurement = ''
			end

			table_insert{field=data[i+1],text=tostring(round(tabledata[i].Ranking,1)) .. measurement,class=class}
		end

		-- Generate name link using name field and page title as page title can often include location
		table_insert{field=data[i+1],text = '[[' .. tabledata[i]._pageTitle .. '|' .. tabledata[i].Name .. ']]',class=class}
		if (args.type ~= 'Park') then
			if (tabledata[i].Park == nil and tabledata[i].Owner == nil) then
				table.insert(data[i+1], tableUtils.unknown())
			elseif (tabledata[i].Park == nil and tabledata[i].Owner ~= nil) then
				table_insert{field=data[i+1],text=tabledata[i].Owner,class=class}
			else
				table_insert{field=data[i+1],text=tabledata[i].Park,class=class}
			end
		end
		table_insert{field=data[i+1],text='<div class="flag-icon" style="display:inline-block; padding:0">[[File:'.. tabledata[i].Country .. '.svg|link='.. tabledata[i].Country .. '|27px]] '.. tabledata[i].Country .. '</div>',class=class}
		if (tabledata[i].Opened == nil) then
			table.insert(data[i+1], tableUtils.unknown())
		else
			table_insert{field=data[i+1],text=cargoUtils.format_date(tabledata[i].Opened, tabledata[i].Opened__precision),class=class}
		end
		if (args.defunct == 'true') then
			if (tabledata[i].Closed == nil) then
				table.insert(data[i+1], tableUtils.unknown())
			else
				table_insert{field=data[i+1],text=cargoUtils.format_date(tabledata[i].Closed, tabledata[i].Closed__precision),class=class}
			end
		end
		if (args.type ~= 'Park') then
			if (tabledata[i].Manufacturer == nil) then
				table.insert(data[i+1], tableUtils.unknown())
			else
				table_insert{field=data[i+1],text=tabledata[i].Manufacturer,class=class}
			end
		end
		local Record_Holders = cargo.query( 'Record_Holders', '_pageTitle,Material,Record,Continent,Duration', {where='_pageTitle="' .. tabledata[i]._pageTitle .. '" AND Record="' .. args.record .. '" AND Complete_Circuit_Only="yes" AND Continent IS null'})
		if (Record_Holders[1] ~= nil) then
    		if (Record_Holders[1].Duration ~= nil) then
    			table_insert{field=data[i+1],text=Record_Holders[1].Duration,class=class}
    		else
			table.insert(data[i+1], tableUtils.unknown())
    		end
		else
			table.insert(data[i+1], tableUtils.unknown())
		end
    end

    tables._table(mwtable, data)
	return tostring(mwtable)
end

function p.render_page( frame )
	local args = getArgs(frame)
	local htmlOutput = mw.html.create('div')
	htmlOutput:newline()
	htmlOutput:wikitext(frame:expandTemplate{ title = 'Rankings key'})
	htmlOutput:newline()
	htmlOutput:wikitext("This table comes from the ride articles. To change a row, edit that ride's article.")
	htmlOutput:wikitext(create_table({ type = 'Coaster', defunct = 'false', record = args.record, category = args.category, continent = args.continent}))
	return htmlOutput
end

return p
