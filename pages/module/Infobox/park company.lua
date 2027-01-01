require('strict')

local ParkCompany = {}
local cargo      = mw.ext.cargo
local maps       = require('Module:Maps')
local cargoUtils = require('Module:CargoUtils')

local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local config = {
    cruiseOperator = false,
}

local DESCRIPTION = 'An infobox for adding information on amusement park owner/operator articles.'

local function makeInfobox(frame, withCargo)
    return require('Module:Infobox/typed'):new({
        frame              = frame,
        displayPlaceholder = false,
        description        = DESCRIPTION,
        cargo              = withCargo and { table = 'Park_Companies' } or nil,
    })
end

local function get_link(page, params, titles, name)
    local query = {}
    for _, param in ipairs(params) do
        table.insert(query, param[1] .. '=' .. mw.uri.encode(param[2], 'QUERY'))
    end
    for _, title in ipairs(titles) do
        table.insert(query, 'owner=' .. mw.uri.encode(title, 'QUERY'))
    end
    local url = 'https://coasterpedia.net/wiki/' .. mw.uri.encode(page, 'WIKI')
        .. '?' .. table.concat(query, '&')
    return '<span class="plainlinks">[' .. url .. ' ' .. name .. ']</span>'
end

local function get_location(city, country)
    if country == nil then return nil end
    if city == nil then return '[[' .. country .. ']]' end
    return city .. ', [[' .. country .. ']]'
end

-- ============================================================
-- Aggregate stat query functions
-- ============================================================
local function companyMatch(columns, titles, prefix)
    local parts = {}
    for _, column in ipairs(columns) do
        local col = (prefix or '') .. column
        table.insert(parts, cargoUtils.buildWikilinkMatchClause(col, titles))
        for _, title in ipairs(titles) do
            table.insert(parts, col .. ' = "' .. cargoUtils.escapeSql(title) .. '"')
        end
    end
    return '(' .. table.concat(parts, ' OR ') .. ')'
end

local OWNER_COLUMNS = { 'Owner', 'Operator' }

local function get_current_parks(titles)
    local tables = 'Amusement_Parks'
    local fields = 'COUNT(DISTINCT _pageID)=Count'
    local where = companyMatch(OWNER_COLUMNS, titles) .. ' AND (Status != "defunct" AND LOWER(Status) != "[[defunct]]" AND Status NOT LIKE "[[defunct|%") AND UCASE(Country) != "SHIP" AND _pageNamespace = 0'
    local query = cargo.query(tables, fields, { where = where })
    return mw.language.getContentLanguage():formatNum(tonumber(query[1].Count))
end

local function get_former_parks_HistoryTable(titles)
    local tables = 'History,Amusement_Parks'
    local fields = 'COUNT(DISTINCT History._pageID)=Count'
    local where = '(History.Type="owner" OR History.Type="operator") AND ' .. companyMatch({ 'Name' }, titles, 'History.') .. ' AND History.Position > 1 AND UCASE(Amusement_Parks.Country) != "SHIP" AND History._pageNamespace = 0'
    local query = cargo.query(tables, fields, { where = where, join = 'History._pageID = Amusement_Parks._pageID' })
    return tonumber(query[1].Count) or 0
end

local function get_former_parks_ParksTable(titles)
    local tables = 'Amusement_Parks'
    local fields = 'COUNT(DISTINCT _pageID)=Count'
    local where = companyMatch(OWNER_COLUMNS, titles) .. ' AND (Status = "defunct" OR LOWER(Status) = "[[defunct]]" OR Status LIKE "[[defunct|%") AND UCASE(Country) != "SHIP" AND _pageNamespace = 0'
    local query = cargo.query(tables, fields, { where = where })
    return tonumber(query[1].Count) or 0
end

local function get_defunct_current_parks_also_in_history(titles)
    local tables = 'History,Amusement_Parks'
    local fields = 'COUNT(DISTINCT History._pageID)=Count'
    local isDefunct = '(Amusement_Parks.Status = "defunct" OR LOWER(Amusement_Parks.Status) = "[[defunct]]" OR Amusement_Parks.Status LIKE "[[defunct|%")'
    local ownerMatch = companyMatch(OWNER_COLUMNS, titles, 'Amusement_Parks.')
    local where = '(History.Type="owner" OR History.Type="operator") AND ' .. companyMatch({ 'Name' }, titles, 'History.') .. ' AND History.Position > 1 AND UCASE(Amusement_Parks.Country) != "SHIP" AND History._pageNamespace = 0 AND ' .. isDefunct .. ' AND ' .. ownerMatch
    local query = cargo.query(tables, fields, { where = where, join = 'History._pageID = Amusement_Parks._pageID' })
    return tonumber(query[1].Count) or 0
end

local function get_history_parks_still_currently_owned(titles)
    local histRows = cargo.query('History', '_pageTitle', {
        where   = '(Type="owner" OR Type="operator") AND ' .. companyMatch({ 'Name' }, titles) .. ' AND Position > 1 AND _pageNamespace = 0',
        groupBy = '_pageTitle',
        limit   = 5000,
    })
    if #histRows == 0 then return 0 end
    local escaped = {}
    for _, row in ipairs(histRows) do
        table.insert(escaped, "'" .. row._pageTitle:gsub("'", "''") .. "'")
    end
    local notDefunct = '(Status != "defunct" AND LOWER(Status) != "[[defunct]]" AND Status NOT LIKE "[[defunct|%")'
    local ownerMatch = companyMatch(OWNER_COLUMNS, titles)
    local r = cargo.query('Amusement_Parks', 'COUNT(DISTINCT _pageID)=Count', {
        where = '_pageTitle IN (' .. table.concat(escaped, ',') .. ') AND ' .. notDefunct .. ' AND ' .. ownerMatch .. ' AND UCASE(Country) != "SHIP" AND _pageNamespace = 0'
    })
    return tonumber((r[1] or {}).Count or 0)
end

local function get_current_ships(titles)
    local tables = 'Amusement_Parks'
    local fields = 'COUNT(DISTINCT _pageID)=Count'
    local where = companyMatch(OWNER_COLUMNS, titles) .. ' AND (Status != "defunct" AND LOWER(Status) != "[[defunct]]" AND Status NOT LIKE "[[defunct|%") AND UCASE(Country) = "SHIP" AND _pageNamespace = 0'
    local query = cargo.query(tables, fields, { where = where })
    return mw.language.getContentLanguage():formatNum(tonumber(query[1].Count))
end

local function get_former_ships_HistoryTable(titles)
    local tables = 'History,Amusement_Parks'
    local fields = 'COUNT(DISTINCT History._pageID)=Count'
    local where = '(History.Type="owner" OR History.Type="operator") AND ' .. companyMatch({ 'Name' }, titles, 'History.') .. ' AND History.Position > 1 AND UCASE(Amusement_Parks.Country) = "SHIP" AND History._pageNamespace = 0'
    local query = cargo.query(tables, fields, { where = where, join = 'History._pageID = Amusement_Parks._pageID' })
    return tonumber(query[1].Count) or 0
end

local function get_former_ships_ParksTable(titles)
    local tables = 'Amusement_Parks'
    local fields = 'COUNT(DISTINCT _pageID)=Count'
    local where = companyMatch(OWNER_COLUMNS, titles) .. ' AND (Status = "defunct" OR LOWER(Status) = "[[defunct]]" OR Status LIKE "[[defunct|%") AND UCASE(Country) = "SHIP" AND _pageNamespace = 0'
    local query = cargo.query(tables, fields, { where = where })
    return tonumber(query[1].Count) or 0
end

local function get_current_standalone_coasters(titles)
    local tables = 'Roller_Coasters'
    local fields = 'COUNT(DISTINCT _pageID)=Count'
    local where = companyMatch({ 'Owner' }, titles) .. ' AND (Status != "defunct" AND LOWER(Status) != "[[defunct]]" AND Status NOT LIKE "[[defunct|%") AND UCASE(Country) != "SHIP" AND _pageNamespace = 0'
    local query = cargo.query(tables, fields, { where = where })
    return mw.language.getContentLanguage():formatNum(tonumber(query[1].Count))
end

local function get_current_standalone_rides(titles)
    local tables = 'Rides'
    local fields = 'COUNT(DISTINCT _pageID)=Count'
    local where = companyMatch({ 'Owner' }, titles) .. ' AND (Status != "defunct" AND LOWER(Status) != "[[defunct]]" AND Status NOT LIKE "[[defunct|%") AND UCASE(Country) != "SHIP" AND _pageNamespace = 0'
    local query = cargo.query(tables, fields, { where = where })
    return mw.language.getContentLanguage():formatNum(tonumber(query[1].Count))
end

local function get_former_standalone_coasters(titles)
    local tables = 'Roller_Coasters'
    local fields = 'COUNT(DISTINCT _pageID)=Count'
    local where = companyMatch({ 'Owner' }, titles) .. ' AND (Status = "defunct" OR LOWER(Status) = "[[defunct]]" OR Status LIKE "[[defunct|%") AND UCASE(Country) != "SHIP" AND _pageNamespace = 0'
    local query = cargo.query(tables, fields, { where = where })
    return mw.language.getContentLanguage():formatNum(tonumber(query[1].Count))
end

local function get_former_standalone_rides(titles)
    local tables = 'Rides'
    local fields = 'COUNT(DISTINCT _pageID)=Count'
    local where = companyMatch({ 'Owner' }, titles) .. ' AND (Status = "defunct" OR LOWER(Status) = "[[defunct]]" OR Status LIKE "[[defunct|%") AND UCASE(Country) != "SHIP" AND _pageNamespace = 0'
    local query = cargo.query(tables, fields, { where = where })
    return mw.language.getContentLanguage():formatNum(tonumber(query[1].Count))
end

-- ============================================================
-- populateInfobox
-- ============================================================

function methodtable.populateInfobox(self, infobox)
    -- ── Header ─────────────────────────────────────────────────────────────
    local country     = infobox:getParam('country')
    local headquarters = infobox:getParam('headquarters')
    local badge
    if country ~= nil then
        badge = '[[File:' .. country .. '.svg|link=' .. country .. '|alt=' .. country .. '|45px]]'
    end

    infobox:renderHeader({
        param       = 'name',
        description = 'Name of the company.',
        required    = true,
        subtitle    = get_location(headquarters, country),
        badge       = badge,
    })

    infobox:storeField({ param='headquarters', cargoField='Headquarters',
        label='Headquarters',
        description='City/area where the company is headquartered. '
            .. 'Combined with |country= to build the header subtitle.' })
    -- The same list the attraction and park infoboxes offer: the flag badge
    -- is keyed off this value, so a free-typed variant silently loses it.
    infobox:storeField({ param='country', cargoField='Country',
        label='Country',
        suggestedvalues=require('Module:Infobox/values').country,
        description='Country where the company is headquartered. '
            .. 'Drives the header flag badge.' })

    infobox:renderLogo({ param='logo',
        description='Company logo. Filename only, no File: prefix.' })

    -- ── Details section ───────────────────────────────────────────────────
    infobox:renderSection({
        col     = 2,
        content = {
        	infobox:renderStatus({
                param           = 'status',
                required        = true,
                description     = 'Current status of the company.',
                suggested       = true,
                suggestedvalues = { 'active', 'defunct', 'unknown' },
                strictValues    = true,
            }),
            infobox:renderDate({ param='established', cargoField='Established',
                description='Date the company was established.', suggested=true }),
            infobox:renderDate({ param='closed', cargoField='Closed',
                description='Date the company ceased operating.' }),
            infobox:renderItem({ param='predecessor', cargoField='Predecessor',
                description='Company this one succeeded.' }),
            infobox:renderItem({ param='successor', cargoField='Successor',
                description='Company that succeeded this one.' }),
            infobox:renderItem({ param='website', cargoField='Website',
                description='Official website. Use an external link: '
                    .. '[https://example.com example.com].',
                colspan=2 }),
        },
    })

    -- ── Aggregate stat sections ─────────────────────────────────────────────
    local titles = cargoUtils.findAllTitlesForPage(mw.title.getCurrentTitle().text)

    local currentParks      = get_current_parks(titles)
    local currentShips      = get_current_ships(titles)
    local currentStandalone = get_current_standalone_coasters(titles) + get_current_standalone_rides(titles)
    local history_former        = tonumber(get_former_parks_HistoryTable(titles)) or 0
    local history_still_current = get_history_parks_still_currently_owned(titles)
    local defunct_current       = get_former_parks_ParksTable(titles)
    local overlap                = get_defunct_current_parks_also_in_history(titles)
    local former_parks_count    = (history_former - history_still_current) + defunct_current - overlap
    local former_ships_count    = (tonumber(get_former_ships_HistoryTable(titles)) or 0) + get_former_ships_ParksTable(titles)
    local formerStandalone      = get_former_standalone_coasters(titles) + get_former_standalone_rides(titles)

    if currentParks ~= '0' or former_parks_count ~= 0 or (currentShips == '0' and former_ships_count == 0) then
        local nonDefunctStatuses = 'operating,standing but not operating,under construction,cancelled,planned,under refurbishment,in storage'
        local sectionTable = {
            infobox:renderItem({
                label = 'Current',
                data  = get_link('Parks', { { 'owner_history', 'current' }, { 'status', nonDefunctStatuses } }, titles, currentParks),
                row = true, spacebetween = true, storeCargo = false,
            }),
            infobox:renderItem({
                label = 'Former',
                data  = get_link('Parks', { { 'owner_history', 'formerly' } }, titles, former_parks_count),
                row = true, spacebetween = true, storeCargo = false,
            }),
        }
        infobox:renderSection({
            title = 'Properties on Coasterpedia',
            content = sectionTable,
        })
    end

    if currentShips ~= '0' or former_ships_count ~= 0 then
        config.cruiseOperator = true
        local nonDefunctStatuses = 'operating,standing but not operating,under construction,cancelled,planned,under refurbishment,in storage'
        local sectionShipTable = {
            infobox:renderItem({
                label = 'Current',
                data  = get_link('Parks', { { 'owner_history', 'current' }, { 'status', nonDefunctStatuses }, { 'country', 'ship' } }, titles, currentShips),
                row = true, spacebetween = true, storeCargo = false,
            }),
            infobox:renderItem({
                label = 'Former',
                data  = get_link('Parks', { { 'owner_history', 'formerly' }, { 'country', 'ship' } }, titles, former_ships_count),
                row = true, spacebetween = true, storeCargo = false,
            }),
        }
        infobox:renderSection({
            title = 'Ships on Coasterpedia',
            content = sectionShipTable,
        })
    end

    -- ── Map ─────────────────────────────────────────────────────────────────
    local historyMatch = function (positionIsFirst)
        return { table = 'History', match = {
            { columns = { 'Name' }, values = titles },
            { columns = { 'Type' }, values = { 'owner', 'operator' } },
            { columns = { 'Position' }, values = { '1' }, negate = not positionIsFirst },
        } }
    end
    infobox:renderMap({
        content = maps.renderData(self.currentFrame, {
            -- Three in five park articles record no coordinate, and none of a
            -- mid-sized operator's parks needs to for the map to vanish
            -- entirely. attractionFallback places those parks at the middle of
            -- the rides standing in them, which is the honest answer at the
            -- zoom this map is read at.
            attractionFallback = true,
            -- Current / Everything, not Operating / Everything: the toggle has
            -- to divide the pins the way the counts above it divide the parks,
            -- or the map contradicts the infobox it sits in. "Current" there is
            -- a park the company runs that is not defunct -- under construction
            -- and standing but not operating are both still current -- and a
            -- park it used to run is Former whatever the park's own status
            -- says, which is what the historic flag on the layers below
            -- carries.
            lifecycle = 'current',
            match = {
                { columns = { 'Owner' },    values = titles },
                { columns = { 'Park' },     isNull = true },
                { columns = { 'Location' }, values = { 'Travelling', 'Traveling' }, negate = true },
            },
            layers = {
                {
                    tables = { { name = 'Amusement_Parks' } },
                    join   = historyMatch(true),
                },
                {
                    tables   = { { name = 'Amusement_Parks' } },
                    join     = historyMatch(false),
                    historic = true,
                },
                {
                    tables = {
                        { name = 'Roller_Coasters' },
                        { name = 'Rides' },
                    },
                },
            },
        }),
    })
end

-- ============================================================
-- setCategories / setShortDescription / setFrame / new / main / templatedata
-- ============================================================

function methodtable.setCategories(self)
    if mw.title.getCurrentTitle().namespace ~= 0 then return end
    if config.cruiseOperator == true then
        table.insert(self.categories, '[[Category:Cruise ship operators and owners]]')
    else
        table.insert(self.categories, '[[Category:Amusement park operators and owners]]')
    end
end

function methodtable.setShortDescription(self)
    local shortdesc = 'Park operator or owner'
    local country = self.frameArgs['country']
    if country ~= nil then
        if country == 'USA' and self.frameArgs['state'] ~= nil then
            shortdesc = shortdesc .. string.format(' in %s, USA', self.frameArgs['state'])
        else
            shortdesc = shortdesc .. string.format(' in %s', country)
        end
    end
    self.currentFrame:callParserFunction('SHORTDESC', shortdesc)
end

function methodtable.setFrame(self, frame)
    self.currentFrame = frame
    self.frameArgs    = require('Module:Arguments').getArgs(frame)
end

function ParkCompany.new(self)
    local instance = { categories = {} }
    setmetatable(instance, metatable)
    return instance
end

function ParkCompany.main(frame)
    local instance = ParkCompany:new()
    instance:setFrame(frame)
    instance:setShortDescription()
    local infobox = makeInfobox(frame, true)
    instance:populateInfobox(infobox)
    local html = infobox:renderInfobox()
    instance:setCategories()
    return html .. table.concat(instance.categories)
end

function ParkCompany.templatedata(frame)
    local instance = ParkCompany:new()
    instance:setFrame(frame)
    local infobox = makeInfobox(frame, false)
    instance:populateInfobox(infobox)
    return frame:extensionTag({ name = 'templatedata', content = infobox:templatedata() })
end

return ParkCompany
