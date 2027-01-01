require('strict')

local Park = {}
local common     = require('Module:Infobox/common')
local cargoUtils = require('Module:CargoUtils')
local maps       = require('Module:Maps')
local ParkRoster = require('Module:ParkRoster')
local details    = require('Module:Details')

local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local config = {
    placeholder_image = 'Amusement Park Placeholder.svg',
}

local DESCRIPTION = 'An infobox for adding information on amusement park articles.'

local function makeInfobox(frame, withCargo)
    return require('Module:Infobox/typed'):new({
        frame            = frame,
        placeholderImage = config.placeholder_image,
        typeMark         = 'park',
        description      = DESCRIPTION,
        cargo            = withCargo and { table = 'Amusement_Parks' } or nil,
    })
end

--- The location subtitle: Location, then state and country as links. Location
--- holds neither (migration/rebuild-2026-10.md B1).
local function buildLocationSubtitle(frameArgs)
    local location = frameArgs['location']
    if location == nil then return nil end
    if location == 'ship' then return 'Cruise Ship' end

    local state   = frameArgs['state']
    local country = frameArgs['country']

    if state ~= nil then
        location = location .. ', ' .. require('Module:Country handler').stateLink(state)
    end
    if country ~= nil then
        location = location .. ', [[' .. country .. ']]'
    end
    return location
end

-- ============================================================
-- Attractions not on the map
-- ============================================================

-- The type word beside each row, and the --t-type-* fill that goes with it.
local MAP_GAP_TYPE = {
    Roller_Coasters = { word = 'Coaster',     mark = 'coaster' },
    Rides           = { word = 'Ride',        mark = 'ride' },
    Water_Slides    = { word = 'Water slide', mark = 'slide' },
}

-- Which attractions count is Module:Infobox/common's, shared with the
-- attraction infobox's own Add coordinates.
local isMapGapStatus = common.isMapGapStatus
local isShip         = common.isShip

--- A–Z by name, a leading "The" ignored, the way the park's tables read.
local function byName(a, b)
    local ka = a.name:lower():gsub('^the%s+', '')
    local kb = b.name:lower():gsub('^the%s+', '')
    if ka ~= kb then return ka < kb end
    return a.page < b.page
end

--- The attractions standing here with no coordinate, from the roster's current
--- rows: those common.wantsCoordinates takes (live, at a park, outdoors, not on
--- a ship). A row whose Park links here can still be travelling or in storage.
--- Indoor attractions are left out, counted or not: pinning inside a building
--- is a job for the few with floor plans.
--- A page with several rows (a second infobox) is one attraction, located if
--- any of its rows is.
---@return table[] gaps  { page, name, word, mark }, sorted by name
---@return number total  the attractions the gaps are counted out of
function Park._mapGaps(rows)
    local byPage, order = {}, {}
    for _, row in ipairs(rows) do
        if row.present and row.page and common.wantsCoordinates(row) then
            local entry = byPage[row.page]
            if not entry then
                local kind = MAP_GAP_TYPE[row.source] or MAP_GAP_TYPE.Rides
                entry = {
                    page = row.page,
                    name = cargoUtils.cleanName(row.name) or row.page,
                    word = kind.word,
                    mark = kind.mark,
                }
                byPage[row.page] = entry
                table.insert(order, entry)
            end
            if row.lat and row.lon then entry.located = true end
        end
    end
    local gaps = {}
    for _, entry in ipairs(order) do
        if not entry.located then table.insert(gaps, entry) end
    end
    table.sort(gaps, byName)
    return gaps, #order
end

local function median(values)
    table.sort(values)
    local n = #values
    if n % 2 == 1 then return values[(n + 1) / 2] end
    return (values[n / 2] + values[n / 2 + 1]) / 2
end

--- Google Maps on satellite at `center` ({ lat, lon }), else a search for `query`.
function Park._googleMapsUrl(center, query)
    if center then
        return string.format(
            'https://www.google.com/maps/@?api=1&map_action=map&center=%.6f,%.6f&zoom=18&basemap=satellite',
            center.lat, center.lon)
    end
    return 'https://www.google.com/maps/search/?api=1&query=' .. mw.uri.encode(query, 'QUERY')
end

--- Where to open Google Maps: the park's own coordinate, else the middle of the
--- attractions already placed here, else nil (search by name instead).
local function mapCenter(parkLat, parkLon, rows)
    if parkLat and parkLon then return { lat = parkLat, lon = parkLon } end
    local lats, lons = {}, {}
    for _, row in ipairs(rows) do
        if row.present and row.lat and row.lon then
            table.insert(lats, row.lat)
            table.insert(lons, row.lon)
        end
    end
    if #lats == 0 then return nil end
    return { lat = median(lats), lon = median(lons) }
end

--- The page's own attractions already on the map, as { name, lat, lon }, for
--- Gadget:CoordPicker to draw beside the one being placed. The infobox map's
--- payload has them too, but AtlasMap's Vue mount replaces it before any click.
local function placedPoints(rows)
    local points, seen = {}, {}
    for _, row in ipairs(rows) do
        if row.present and row.page and row.lat and row.lon and not seen[row.page] then
            seen[row.page] = true
            table.insert(points, { cargoUtils.cleanName(row.name) or row.page, row.lat, row.lon })
        end
    end
    return points
end

--- Hidden JSON the picker reads, escaped as Module:Maps escapes its payload:
--- nowiki for the parser, quotes put back, read through .textContent.
local function pickerPayload(park, center, rows)
    local data = {
        park   = park.page,
        name   = park.name,
        query  = park.query,
        placed = placedPoints(rows),
    }
    if center then data.center = { center.lat, center.lon } end
    local json = mw.text.nowiki(mw.text.jsonEncode(data)):gsub('&#34;', '"')
    return mw.html.create('div')
        :addClass('infobox__mapgaps-data navigation-not-searchable')
        :attr('style', 'display:none')
        :wikitext(json)
end

local function mapGapRow(page, name, word, mark)
    local li = mw.html.create('li'):addClass('infobox__mapgaps-row')
        :attr('data-page', page)
        :attr('data-kind', mark)
    local text = li:tag('div'):addClass('infobox__mapgaps-text')
    text:tag('span'):addClass('infobox__mapgaps-name')
        :wikitext('[[' .. page .. '|' .. mw.text.nowiki(name) .. ']]')
    text:tag('span'):addClass('infobox__mapgaps-type')
        :tag('span'):addClass('infobox__mapgaps-swatch infobox__mapgaps-swatch--' .. mark):done()
        :wikitext(word)
    local title = mw.title.new(page)
    if title then
        li:tag('span'):addClass('infobox__mapgaps-edit plainlinks')
            :wikitext('[' .. title:fullUrl('action=edit') .. ' Edit]')
    end
    return li
end

--- The line under the park's map: how many of the attractions standing here
--- are missing from it, disclosing each with a link to its editor. With no map
--- at all it says so, and the park itself heads the list when it has no
--- coordinate either. '' when there is nothing to ask for.
---
--- The body is one element: Common.js measures a <details>'s last child to
--- animate it where the browser cannot interpolate to auto (DR-007 §4.6a).
---@param opts table { frame, rows, hasMap, park = { page, name, lat?, lon?, live, query } }
---@return string
function Park._mapGapLine(opts)
    local gaps, total = Park._mapGaps(opts.rows)
    local park = opts.park
    local askPark = not opts.hasMap and park.live and not (park.lat and park.lon)
    if #gaps == 0 and not askPark then return '' end

    local summary
    if opts.hasMap then
        summary = string.format("'''%d of %d''' %s %s missing coordinates",
            #gaps, total, total == 1 and 'attraction' or 'attractions',
            #gaps == 1 and "is" or "are")
    else
        summary = 'No attractions have coordinates'
    end

    -- The hint and the Edit links are the no-JS path. Gadget:CoordPicker
    -- rewrites both for a signed-in editor and opens a map picker instead.
    local center = mapCenter(park.lat, park.lon, opts.rows)
    local body = mw.html.create('div'):addClass('infobox__mapgaps-body')
    body:tag('p'):addClass('infobox__mapgaps-hint')
        :wikitext('Find each one in Google Maps, right-click it and click the numbers at '
            .. 'the top of the menu to copy them. Then edit its page and paste them into '
            .. 'the latitude and longitude.')
    body:tag('div'):addClass('infobox__mapgaps-find')
        :wikitext('[' .. Park._googleMapsUrl(center, park.query)
            .. ' Find ' .. mw.text.nowiki(park.name) .. ' in Google Maps]')
    body:node(pickerPayload(park, center, opts.rows))
    local list = body:tag('ul'):addClass('infobox__mapgaps-list')
    if askPark then
        list:node(mapGapRow(park.page, park.name, 'Park', 'park'))
    end
    for _, gap in ipairs(gaps) do
        list:node(mapGapRow(gap.page, gap.name, gap.word, gap.mark))
    end

    -- The collapsible sections' own summary and chevron, so it opens like Video.
    local summaryHtml = mw.html.create()
    summaryHtml:tag('span'):addClass('citizen-ui-icon mw-ui-icon-wikimedia-collapse')
    summaryHtml:tag('span'):addClass('infobox__mapgaps-label'):wikitext(summary)

    return details.getWikitext({
        summary = { content = tostring(summaryHtml), class = 'infobox__mapgaps-summary infobox__snippet' },
        details = { content = tostring(body), class = 'infobox__mapgaps', open = false },
    }, opts.frame)
end

--- Plain text of a location subtitle, for a search query.
local function plainLocation(text)
    if text == nil then return nil end
    return (text:gsub('%[%[[^%]|]*|([^%]]*)%]%]', '%1'):gsub('%[%[([^%]]*)%]%]', '%1'))
end

-- The collection itself now lives in Module:Infobox/common, shared with the
-- attraction and past-location infoboxes. This keeps the self.<base>History
-- shape the rest of this module reads.
function methodtable.setHistoryData(self, name)
    self[name .. 'History'] = common.getHistoryData(self.frameArgs, name)
end

-- ============================================================
-- populateInfobox
-- ============================================================

function methodtable.populateInfobox(self, infobox)
    local tdV = require('Module:Infobox/values')

    local nameCurrent     = self.nameHistory[1]     ~= nil and self.nameHistory[1].name     or nil
    local ownerCurrent    = self.ownerHistory[1]    ~= nil and self.ownerHistory[1].name    or nil
    local operatorCurrent = self.operatorHistory[1] ~= nil and self.operatorHistory[1].name or nil

    infobox:registerHistory({ paramBase='name',     maxCount=5,
        cargoField='Name',     value=nameCurrent })
    infobox:registerHistory({ paramBase='owner',    maxCount=5, required=false,
        cargoField='Owner',    value=ownerCurrent })
    infobox:registerHistory({ paramBase='operator', maxCount=5, required=false,
        cargoField='Operator', value=operatorCurrent })

    -- ── Images ─────────────────────────────────────────────────────────────
    infobox:renderImage({
        param               = 'image',
        caption_param       = 'caption',
        cargoField          = 'Image',
        caption_label       = 'Image caption',
        description         = 'Image of the park. Filename only, no File: prefix.',
        caption_description = 'Caption displayed under the image.',
        example             = 'Cedar Point aerial 2019.jpg',
        suggested           = true,
        caption_suggested   = true,
        showPlaceholder     = false,   -- the footer gallery does the asking now
        -- A photo dropped here is an establishing shot of the park itself — the
        -- page is its own subject, so there is no park param to read. The display
        -- name comes off the name history rather than a plain param, so it is
        -- passed as a value.
        subject_kind        = 'park',
        subject_name        = nameCurrent,
    })
    infobox:renderImage({
        param = 'image2', cargoField = 'Image2',
        label = 'Image 2', description = 'Additional image.',
    })
    infobox:renderImage({
        param = 'image3', cargoField = 'Image3', label = 'Image 3',
        description = 'Third image. Filename only, no File: prefix.',
    })

    -- ── Header ─────────────────────────────────────────────────────────────
    -- nameCurrent was already resolved above (for registerHistory); 'unknown'
    -- fallback applies only at display time here, not to the Cargo write.
    local locationSubtitle = buildLocationSubtitle(self.frameArgs)

    infobox:renderHeader({
        title          = nameCurrent or 'unknown',
        subtitle       = locationSubtitle,  -- explicit; overrides auto-derive
        location_param = 'location',
        state_param    = 'state',
        country_param  = 'country',
        -- Status is the header's pill, not a row: the outline is what tells a
        -- state from the type rule above, which shares its hue family.
        status_param           = 'status',
        status_required        = true,
        status_suggested       = true,
        status_description     = 'Current status of the park.',
        status_suggestedvalues = {
            'operating', 'defunct', 'under construction',
            'under refurbishment', 'standing but not operating',
            'planned', 'unknown', 'cancelled'
        },
        status_strictValues    = true,
    })

    -- ── Coordinates ────────────────────────────────────────────────────────
    infobox:renderCoord({
        lat_param  = 'coord_lat',
        long_param = 'coord_long',
        lat_label  = 'Coordinates (latitude)',
        long_label = 'Coordinates (longitude)',
        cargoField = 'Coordinates',
        suggested  = true,
        primary    = true,
    })

    -- ── Logo ───────────────────────────────────────────────────────────────
    infobox:renderLogo({ param='logo', example='Cedar Point logo.png',
        description='Logo of the park. Filename only, no File: prefix.' })

    -- ── General section ─────────────────────────────────────────────────────
    infobox:renderSection({
        col     = 2,
        content = {
            infobox:renderDate({ param='opened',  label='Opened',
                description='Date the park first opened to the public.',
                example='May 1, 1964', suggested=true }),
            infobox:renderDate({ param='closed',  label='Closed',
                description='Final date the park operated.',
                example='October 29, 2012', suggested=true }),
            infobox:renderDate({ param='opening', label='Opening',
                description='Planned opening date for a park under construction.' }),
            infobox:renderDate({ param='closing', label='Expected closing',
                cargoField='Closing',
                description='Date this park is expected to close permanently.' }),
            infobox:renderItem({ label='Owner',
                data        = ownerCurrent,
                storeCargo  = false }),
            infobox:renderItem({ label='Operator',
                data        = operatorCurrent,
                storeCargo  = false }),
            infobox:renderItem({ param='area', cargoField='Area',
                description='Total area of the park (e.g. "364 acres").',
                suggested=true }),
            infobox:renderItem({ param='operatingseason', label='Operating season',
                cargoField='Operating_Season',
                description='Operating season (e.g. "May to October").',
                suggested=true }),
            infobox:renderItem({ param='website', cargoField='Website',
                description='Official website. Use an external link: [https://example.com example.com].',
                colspan=2, suggested=true }),
        },
    })

    -- ── History tabber ─────────────────────────────────────────────────────
    -- Display only — registerHistory (above) already handled TemplateData
    -- and the current-value Cargo writes.
    local nameHTML     = infobox:renderHistory({ history=self.nameHistory,     type='name'     })
    local ownerHTML    = infobox:renderHistory({ history=self.ownerHistory,    type='owner'    })
    local operatorHTML = infobox:renderHistory({ history=self.operatorHistory, type='operator' })

    -- The <tabber> tag, not mw.ext.tabber.render: under Parsoid the Lua call
    -- leaves every link in a panel as an unreplaced <!--LINK--> placeholder, so
    -- a linked owner or operator shows as a blank row.
    local tabs = {}
    if nameHTML     then table.insert(tabs, '|-|Names='     .. nameHTML) end
    if ownerHTML    then table.insert(tabs, '|-|Owners='    .. ownerHTML) end
    if operatorHTML then table.insert(tabs, '|-|Operators=' .. operatorHTML) end

    if #tabs > 0 then
        infobox:renderSection({
            title       = 'History',
            class       = 'infobox__section--tabber',
            collapsible = true,
            open        = false,
            content     = self.currentFrame:extensionTag({
                name    = 'tabber',
                content = '\n' .. table.concat(tabs, '\n') .. '\n',
            }),
        })
    end

    -- ── Map ─────────────────────────────────────────────────────────────────
    -- No status split: renderData returns each point's own status and
    -- Gadget:AtlasMap's infobox map lets the reader filter on it. The
    -- past-location layer stays a layer of its own because its rows come from a
    -- different table.
    -- Every title that reaches this page, as Module:ParkRoster already does for
    -- the roster above: a renamed park is still the Park of every attraction in
    -- it until a bot rewrites the links, and matched on the new title alone the
    -- map comes back empty under a roster that is full.
    local pageTitle = mw.title.getCurrentTitle()
    local titles = cargoUtils.findAllTitlesForPage(pageTitle.text)
    local mapHtml = maps.renderData(self.currentFrame, {
        match = { { columns = { 'Park' }, values = titles } },
        layers = {
            {
                tables = {
                    { name = 'Roller_Coasters' },
                    { name = 'Rides' },
                    { name = 'Water_Slides' },
                },
            },
            {
                -- matchStint: the question is "what used to stand HERE", so
                -- the match is the stint's own Park. All three tables,
                -- because Roller_Coaster_Past_Locations holds every
                -- attraction type despite its name, and the kind of a
                -- relocated attraction comes from the table it joins to.
                tables = {
                    { name = 'Roller_Coasters' },
                    { name = 'Rides' },
                    { name = 'Water_Slides' },
                },
                pastLocation = true,
                matchStint   = true,
            },
        },
    })

    -- The line under the map, on articles only: a template's doc page has no
    -- roster, and would ask for its own coordinates. Not on a ship, which has
    -- no fixed place to pin.
    local gapLine = ''
    local onShip = isShip(self.frameArgs['location']) or isShip(self.frameArgs['country'])
    if pageTitle.namespace == 0 and not onShip then
        local location = plainLocation(buildLocationSubtitle(self.frameArgs))
        gapLine = Park._mapGapLine({
            frame  = self.currentFrame,
            rows   = ParkRoster.getRoster(pageTitle.text, { titles = titles, formerly = false }),
            hasMap = mapHtml ~= '',
            park   = {
                page  = pageTitle.prefixedText,
                name  = nameCurrent or pageTitle.text,
                lat   = tonumber(self.frameArgs['coord_lat']),
                lon   = tonumber(self.frameArgs['coord_long']),
                live  = isMapGapStatus(self.frameArgs['status']),
                query = location and ((nameCurrent or pageTitle.text) .. ', ' .. location)
                    or (nameCurrent or pageTitle.text),
            },
        })
    end
    infobox:renderMap({ content = mapHtml .. gapLine })
end

-- ============================================================
-- setCategories
-- ============================================================

function methodtable.setCategories(self)
    if config.set_categories == false
            or mw.title.getCurrentTitle().namespace ~= 0 then
        return
    end

    table.insert(self.categories, '[[Category:Amusement parks by name]]')

    -- Every status the dropdown offers is categorised. Some class/status
    -- combinations have no category page yet; they redlink, and that list is
    -- the worklist for creating them.
    common.addStatusCategories(self.categories, self.frameArgs['status'], {
        operating                      = 'Operating amusement parks',
        ['under construction']         = 'Under construction amusement parks',
        ['under refurbishment']        = 'Amusement parks under refurbishment',
        ['standing but not operating'] = 'Standing but not operating amusement parks',
        planned                        = 'Planned amusement parks',
        cancelled                      = 'Cancelled amusement parks',
        defunct                        = 'Defunct amusement parks',
        unknown                        = 'Amusement parks whose status is unknown',
    })

    if self.frameArgs['previousnames'] then
        table.insert(self.categories, '[[Category:Amusement parks with previousnames]]')
    end
    if self.frameArgs['name-former'] then
        table.insert(self.categories, '[[Category:Amusement parks with previousnames]]')
    end
    if self.frameArgs['generalmanager'] then
        table.insert(self.categories, '[[Category:Amusement parks with generalmanager]]')
    end
    if self.frameArgs['slogan'] then
        table.insert(self.categories, '[[Category:Amusement parks with slogan]]')
    end

    local country = self.frameArgs['country']
    if country then
        if country == 'USA' then
            local state = self.frameArgs['state']
            if state then
                if state == 'Georgia' then
                    table.insert(self.categories,
                        '[[Category:Amusement parks in Georgia (state)]]')
                else
                    table.insert(self.categories, string.format(
                        '[[Category:Amusement parks in %s]]', state))
                end
            else
                table.insert(self.categories,
                    '[[Category:Amusement parks in the United States]]')
            end
        elseif country == 'ship' then
            table.insert(self.categories, '[[Category:Ships]]')
        else
            local countryHandler = require('Module:Country handler').country
            table.insert(self.categories, string.format(
                '[[Category:Amusement parks in %s]]', countryHandler(country)))
        end
    end

    -- Owner/operator categories — current vs former, ships vs parks
    local lcstatus = self.frameArgs['status'] ~= nil
        and mw.language.getContentLanguage():lc(self.frameArgs['status']) or nil
    local isOperating = (lcstatus == 'operating' or lcstatus == 'under construction')
    local isShip      = (country == 'ship')

    local currentCo = {}
    local formerCo  = {}

    local function classify(item, isCurrent)
        if item == nil then return end
        if isCurrent then
            currentCo[#currentCo + 1] = item
        else
            formerCo[#formerCo + 1] = item
        end
    end

    -- Single owner/operator params
    classify(cargoUtils.cleanParameter(self.frameArgs['owner']),    isOperating)
    classify(cargoUtils.cleanParameter(self.frameArgs['operator']), isOperating)

    -- Numbered owner params
    for i = 50, 1, -1 do
        local item = cargoUtils.cleanParameter(self.frameArgs['owner' .. i])
        if item then
            classify(item, isOperating and self.frameArgs['owner' .. (i + 1)] == nil)
        end
    end
    -- Numbered operator params
    for i = 50, 1, -1 do
        local item = cargoUtils.cleanParameter(self.frameArgs['operator' .. i])
        if item then
            classify(item, isOperating and self.frameArgs['operator' .. (i + 1)] == nil)
        end
    end

    -- Remove any former company that also appears as current
    for _, v in ipairs(formerCo) do
        for i, w in ipairs(currentCo) do
            if w == v then table.remove(currentCo, i); break end
        end
    end

    local catPrefix = isShip and 'Ships' or 'Amusement parks'
    for _, item in ipairs(currentCo) do
        table.insert(self.categories, string.format(
            '[[Category:%s owned or operated by %s]]', catPrefix, item))
    end
    for _, item in ipairs(formerCo) do
        table.insert(self.categories, string.format(
            '[[Category:%s formerly owned or operated by %s]]', catPrefix, item))
    end
end

-- ============================================================
-- setShortDescription
-- ============================================================

function methodtable.setShortDescription(self)
    local shortdesc = 'Amusement park'
    local country = self.frameArgs['country']
    if country ~= nil then
        if country == 'USA' and self.frameArgs['state'] ~= nil then
            shortdesc = shortdesc
                .. string.format(' in %s, USA', self.frameArgs['state'])
        elseif country == 'ship' then
            shortdesc = 'Cruise Ship'
        else
            shortdesc = shortdesc .. string.format(' in %s', country)
        end
    end
    self.currentFrame:callParserFunction('SHORTDESC', shortdesc)
end

-- ============================================================
-- setFrame / new / main / templatedata
-- ============================================================

function methodtable.setFrame(self, frame)
    self.currentFrame = frame
    self.frameArgs    = require('Module:Arguments').getArgs(frame)
end

function Park.new(self)
    local instance = {
        categories       = {},
        nameHistory      = {},
        ownerHistory     = {},
        operatorHistory  = {},
    }
    setmetatable(instance, metatable)
    return instance
end

function Park.main(frame)
    local instance = Park:new()
    instance:setFrame(frame)
    instance:setHistoryData('name')
    instance:setHistoryData('owner')
    instance:setHistoryData('operator')
    instance:setShortDescription()

    local title   = mw.title.getCurrentTitle().text
    local sortKey = title:sub(1, 4) == 'The ' and title:sub(5) or title
    frame:preprocess('{{DEFAULTSORT:' .. sortKey .. '}}')

    instance:setCategories()

    local infobox = makeInfobox(frame, true)
    instance:populateInfobox(infobox)
    local html = infobox:renderInfobox()

    return html .. table.concat(instance.categories)
end

function Park.templatedata(frame)
    local instance = Park:new()
    instance:setFrame(frame)
    instance:setHistoryData('name')
    instance:setHistoryData('owner')
    instance:setHistoryData('operator')
    local infobox = makeInfobox(frame, false)
    instance:populateInfobox(infobox)
    return frame:extensionTag({ name='templatedata', content=infobox:templatedata() })
end

return Park
