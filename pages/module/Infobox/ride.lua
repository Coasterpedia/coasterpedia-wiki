require('strict')

local Ride = {}
local common     = require('Module:Infobox/common')
local cargoUtils = require('Module:CargoUtils')
local maps       = require('Module:Maps')

local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local config = {
    placeholder_image = 'Amusement Park Placeholder.svg',
}

local DESCRIPTION = 'An infobox for adding information on ride articles.'

-- The extra recorded locations a travelling ride can carry, declared once:
-- renderCoord takes them as `additional`, and the map reads the same list so
-- the two can never drift to different numbers of slots.
local ADDITIONAL_COORDS = {
    { lat_param='coord2_lat', long_param='coord2_long' },
    { lat_param='coord3_lat', long_param='coord3_long' },
    { lat_param='coord4_lat', long_param='coord4_long' },
    { lat_param='coord5_lat', long_param='coord5_long' },
    { lat_param='coord6_lat', long_param='coord6_long' },
}

-- The primary plus the additional ones, as plain param names for the map.
local COORD_PARAMS = { { lat='coord_lat', long='coord_long' } }
for _, pair in ipairs(ADDITIONAL_COORDS) do
    table.insert(COORD_PARAMS, { lat = pair.lat_param, long = pair.long_param })
end

local function makeInfobox(frame, withCargo)
    return require('Module:Infobox/typed'):new({
        frame            = frame,
        placeholderImage = config.placeholder_image,
        typeMark         = 'ride',
        description      = DESCRIPTION,
        cargo            = withCargo and { table = 'Rides' } or nil,
    })
end

-- ============================================================
-- populateInfobox — all render calls; builds infobox content
-- and registers TemplateData params as side effects.
-- ============================================================

function methodtable.populateInfobox(self, infobox)
    local tdV = require('Module:Infobox/values')

    local function has(key) return infobox:getParam(key) ~= nil end

    -- ── Name history ───────────────────────────────────────────────────────
    -- Numbered oldest first, so the highest-numbered name is the one the ride
    -- carries now; it feeds the header, Name, Name_sortKey and the image
    -- wizard's subject. registerHistory owns the TemplateData for the whole
    -- family, which is what keeps |name= working as an alias of |name1=.
    -- Deliberately no cargoField: renderHeader stores Name itself as a String,
    -- and registerHistory would redeclare Rides.Name as a Wikitext string.
    self.nameHistory  = common.getHistoryData(self.frameArgs, 'name')
    local nameCurrent = common.currentHistoryValue(self.nameHistory)
    infobox:registerHistory({ paramBase='name', maxCount=5, example="Falcon's Fury" })
    
    -- ── Images ─────────────────────────────────────────────────────────────
    infobox:renderImage({
        param               = 'image',
        caption_param       = 'caption',
        cargoField          = 'Image',
        label               = 'Image',
        caption_label       = 'Image caption',
        description         = 'Image of the ride. Filename only, no File: prefix.',
        caption_description = 'Caption displayed under the image.',
        example             = 'Boomerang (Floraland Continent Park) 03.jpg',
        caption_example     = 'The ride when known as Wave Swinger',
        suggested           = true,
        caption_suggested   = true,
        showPlaceholder     = false,
        -- What a photo dropped on this slot depicts: the page is the ride,
        -- the park param is the park. Free classification — the template
        -- being this one IS the answer to the wizard's Type question.
        subject_kind        = 'ride',
        subject_name        = nameCurrent,
        subject_park_param  = 'park',
        -- The showman/owner, for a travelling or standalone one: an in-place
        -- upload records it as the photo's operator, the same as the wizard's
        -- no-park search does. |operator= is this param's deprecated alias.
        subject_owner_param   = 'owner',
        subject_owner_aliases = { 'operator' },
        subject_location_param   = 'location',
    })
    infobox:renderImage({
        param      = 'image2', cargoField = 'Image2',
        label      = 'Image 2', description = 'Additional image.',
    })

    -- ── Header ─────────────────────────────────────────────────────────────
    infobox:renderHeader({
        title          = nameCurrent,
        required       = true,
        park_param     = 'park',
        owner_param    = 'owner',
        owner_aliases  = { 'operator' },
        location_param = 'location',
        state_param    = 'state',
        country_param  = 'country',
        -- Status is the header's pill, not a row: the outline is what tells a
        -- state from the type rule above, which shares its hue family.
        status_param           = 'status',
        status_required        = true,
        status_suggested       = true,
        status_description     = 'Current status of the ride.',
        status_suggestedvalues = {
            'operating','defunct','under construction',
            'under refurbishment','standing but not operating',
            'in storage','planned', 'cancelled','unknown',
        },
        status_strictValues    = true,
    })

    -- ── Logo — registered early for paramOrder; displayed last ─────────────
    infobox:renderLogo({
        param   = 'logo',
        label   = 'Logo',
        example = 'Alton Towers logo.png',
        description = 'Logo of the ride. Filename only, no File: prefix.',
    })

    -- ── Coordinates ────────────────────────────────────────────────────────
    infobox:renderCoord({
        lat_param  = 'coord_lat',
        long_param = 'coord_long',
        lat_label  = 'Coordinates (latitude)',
        long_label = 'Coordinates (longitude)',
        suggested  = true,
        cargoField = 'Coord',
        primary    = true,
        additional_lat_description  = 'Latitude of an additional recorded location for this ride. '
            .. 'Setting a second pair replaces the single coordinate with a map of every location.',
        additional_long_description = 'Longitude of an additional recorded location for this ride.',
        additional = ADDITIONAL_COORDS,
        -- With none, Add coordinates in the chip's place (Gadget:CoordPicker).
        mapGap     = { mark = 'ride', word = 'Ride', name = nameCurrent },
    })
    
    -- ── Metadata-only fields (Cargo + TemplateData; no display row) ────────
    infobox:storeField({ param='units',    cargoField='Units',
        description='Unit system used in the infobox. US rides use imperial; all others use metric.',
        suggested=true, suggestedvalues=tdV.units, strictValues = true, example='metric', default='metric' })

    -- ── Type: category + boolean flags ─────────────────────────────────────
    infobox:storeField({ param='category1',  cargoField='Category1',
        label='Category',
        description='Generic type of the ride.',
        example='Drop Tower', suggested=true })
    infobox:storeField({ param='indoor',     cargoField='Indoor',
        cargoType='Boolean',
        description='Set to "yes" if the ride is indoors.',
        suggestedvalues=tdV.yesno, strictValues = true })
    infobox:storeField({ param='enclosed',   cargoField='Enclosed_Ride',
        cargoType='Boolean',
        description='Set to "yes" if the ride is in a building dedicated to it.',
        suggestedvalues=tdV.yesno, strictValues = true })
    infobox:storeField({ param='dark_ride',  cargoField='Dark_Ride',
        cargoType='Boolean',
        description='Set to "yes" if this is a dark ride.',
        suggestedvalues=tdV.yesno, strictValues = true })
    infobox:storeField({ param='water',      cargoField='Water',
        cargoType='Boolean',
        description='Set to "yes" if the ride involves water.',
        suggestedvalues=tdV.yesno, strictValues = true })

    local cats = {}
    local cat1 = infobox:getParam('category1')
    if cat1                                    then table.insert(cats, cargoUtils.linkValue(cat1)) end
    if infobox:getParam('indoor')    == 'yes'  then table.insert(cats, '[[Indoor]]')         end
    if infobox:getParam('enclosed')  == 'yes'  then table.insert(cats, '[[Enclosed]]')       end
    if infobox:getParam('dark_ride') == 'yes'  then table.insert(cats, '[[Dark ride]]')      end
    if infobox:getParam('water')     == 'yes'  then table.insert(cats, 'Water')              end

    -- ── General section ─────────────────────────────────────────────────────
    infobox:renderSection({
        autoColumns = true,
        content = {
            infobox:renderParkSection({
                section_param          = 'section',
                subsection_param       = 'subsection',
                section_label          = 'Section',
                subsection_label       = 'Subsection',
                section_description    = 'Section or themed area within the park.',
                subsection_description = 'Subsection within the park.',
                section_suggested      = true,
            }),
            infobox:renderDate({ param='opened',  label='Opened',
                description='Date the ride first opened to the public.',
                example='July 19, 2018', suggested=true }),
            infobox:renderDate({ param='closed',  label='Closed',
                description='Final date the ride operated.',
                example='July 19, 2018', suggested=true }),
            infobox:renderDate({ param='opening', label='Opening',
                description='Planned opening date for a ride under construction.' }),
            infobox:renderDate({ param='closing', label='Expected closing',
                cargoField='Closing',
                description='Date this ride is expected to close permanently.' }),
            infobox:renderItem({ param='yearbuilt', label='Year built',
                description='Year of manufacture, when different from the opening year.',
                example='2012' }),
            -- |operator= is a deprecated alias. Beside a linked park an owner
            -- means the ride is on loan (Module:Travelling, DR-006).
            infobox:renderItem({ param='owner', aliases={'operator'},
                label='Owner', cargoField='Owner',
                description='Company or person owning the ride. For a travelling ride, '
                    .. 'the showman; at a park, only when on loan from someone else.',
                suggested=true }),
            infobox:renderItem({ param='soundtrack',
                description='Official soundtrack information.',
                example='Yes, by IMAscore', suggested=true }),
            infobox:renderItem({ param='replaced',
                description='Ride which previously occupied the same plot of land.',
                suggested=true }),
            infobox:renderItem({ param='replacement',
                description='Ride installed after this attraction was removed.',
                suggested=true }),
            infobox:renderItem({ param='cost',
                description='Cost of building the attraction.',
                example='$25,000,000', suggested=true }),
            infobox:renderItem({ param='manufacturer',
                description='Company which manufactured the ride. Include a wikilink.',
                example='[[Zierer]]', suggested=true }),
            infobox:renderItem({ param='builder',
                description='Use instead of manufacturer when more appropriate.',
                example='[[Martin & Vleminckx]]', suggested=true }),
            infobox:renderItem({ param='construction',
                label='Onsite construction',
                description='Company that handled onsite assembly.',
                example='[[RCS GmbH]]' }),
            infobox:renderItem({ param='designer',
                description='Engineers and designers involved in the project.',
                example='[[Werner Stengel]]', suggested=true }),
            infobox:renderItem({ param='theme_manufacturer', label='Theme manufacturer',
                description='Company which designed and built the theming.' }),
            infobox:renderItem({ param='animatronics',
                description='Number or description of animatronic figures.',
                suggested=true }),
            infobox:renderProduct({
                product_param       = 'product',
                variant_param       = 'product_variant',
                label               = 'Product',
                product_label       = 'Product',
                variant_label       = 'Product variant',
                product_description = 'Mass-produced product name. Always use a wikilink.',
                variant_description = 'Subcategory of the product. Populates the Variant column on the product article.',
                product_suggested   = true,
                variant_suggested   = true,
                product_example     = '[[Wave Swinger (Zierer product)|Wave Swinger]]',
            }),
            infobox:renderCategories({ label='Type', values=cats, storeCargo=false, colspan=#cats }),
            infobox:renderInteger({ param='number_of_rides', label='Number of rides',
                cargoField='Number_Of_Rides',
                description='Number of identical units operating at this location.' }),
            -- Numbered slots, bare |restraints= as the first, stored as a list.
            infobox:renderCategories({ paramBase='restraints', count=2,
                label='Restraints', cargoField='Restraints',
                description='Restraint system. A second slot for a car carrying two, such as a hamster wheel\'s spinning and fixed seats.',
                suggested=true, strictValues=true, suggestedvalues=tdV.restraints }),
        },
    })

    -- ── Specifications section ──────────────────────────────────────────────
    infobox:renderSection({
        autoColumns = true,
        title       = 'Specifications<span id="units-dummy"></span>',
        content     = {
            infobox:renderItem({ param='serialnumber', label='Serial number',
                description='Serial number of the attraction.', example='145' }),
            infobox:renderDimensions({
                param1       = 'dimension1', param2       = 'dimension2',
                label        = 'Area',
                label1       = 'Length of plot', label2 = 'Breadth of plot',
                description1 = 'Length of the plot in feet (US) or metres.',
                description2 = 'Breadth of the plot in feet (US) or metres.',
                suggested1   = true,  suggested2 = true,
                example1     = '62.3',
                field1       = 'Dimension1', field2 = 'Dimension2',
                colspan      = 2,
            }),
            infobox:renderItem({ param='capacity',
                description='Guests per ride cycle.',
                example='Five gondolas seating six guests each', suggested=true }),
            infobox:renderItem({ param='cabins',
                description='Number of cabins (e.g. ferris wheels).',
                example='64', suggested=true }),
            infobox:renderItem({ param='riders/hour', label='Riders per hour',
                description='Number of riders per hour.',
                example='1200', cargoField='Riders_Hour', suggested=true }),
            infobox:renderItem({ param='lift/launch', label='Propulsion',
                description='Propulsion method used by the ride.',
                example='[[Chain lift]]', cargoField='Lift_Launch', suggested=true }),
            infobox:renderLength({ param='height',
                description='Maximum height from ground level in feet (US) or metres.',
                example='456.5', metric=true, suggested=true }),
            infobox:renderLength({ param='drop',         label='Tallest drop',
                description='Tallest single drop in feet (US) or metres.',
                metric=true, suggested=true }),
            infobox:renderLength({ param='diff_elevation', label='Elevation change',
                description='Height difference between highest and lowest point.',
                cargoField='Diff_Elevation', metric=true, suggested=true }),
            infobox:renderLength({ param='track_length', label='Track length',
                description='Length of track in feet (US) or metres.',
                example='800', metric=true, suggested=true }),
            infobox:renderSpeed({  param='speed',
                description='Top speed in mph (US) or km/h.',
                metric=true, suggested=true }),
            -- metric: Diameter_Metric, held back by _cargo until Rides is rebuilt.
            infobox:renderLength({ param='diameter',
                description='Diameter of the ride in feet (US) or metres.',
                metric=true, suggested=true }),
            infobox:renderFloat({ param='g-force', label='G-force', cargoField='GForce',
                unit=" ''g''", description='G-force rating of the coaster.' }),
        },
    })

    -- ── Restrictions ───────────────────────────────────────────────────────
    infobox:renderRestrictions()

    -- ── History ────────────────────────────────────────────────────────────
    -- Names only, and no tabber: for a travelling ride the operators over time
    -- are already told by its past-location infoboxes, so Names would be the
    -- only tab. renderHistory returns nil for a single name — it still writes
    -- the Cargo row — so an unrenamed ride gets no section at all.
    local nameHistoryHTML = infobox:renderHistory({
        history = self.nameHistory, type = 'name',
        layout  = 'items',
        -- 0 = this, the current location. Past locations use their own Ordering.
        locationOrdering = 0,
    })
    if nameHistoryHTML then
        infobox:renderSection({
            title       = 'Past names',
            collapsible = true,
            open        = false,
            -- Matches the Video section below it. collapsible already adds
            -- infobox__collapsible, the generic twin of infobox__video (same
            -- margin/row-gap reset); --hasBackground is the rest of it, zeroing
            -- the content margin and collapsing the gap between two adjacent
            -- --hasBackground sections. Deliberately NOT --section--actions:
            -- that strips the content's side padding, which suits a video embed
            -- but would push the name rows flush against the infobox edge.
            class       = 'infobox__section--hasBackground infobox__history',
            content     = nameHistoryHTML,
        })
    end

    -- ── Video ──────────────────────────────────────────────────────────────
    infobox:renderVideo({ param='video',  cargoField='Video',
        label='Video',
        description='YouTube video ID for a video of the ride.',
        example='i3V63P1dkCY', suggested=true })
    infobox:renderVideo({ param='video2', cargoField='Video2',
        label='Video 2',
        description='YouTube video ID for a second video.',
        example='i3V63P1dkCY' })
    infobox:renderVideo({ param='video3', cargoField='Video3',
        label='Video 3',
        description='YouTube video ID for a third video.',
        example='i3V63P1dkCY' })
    infobox:renderVideoSection()

    -- ── Map (multiple recorded locations) ──────────────────────────────────
    -- Still only for a ride with more than one recorded location: a single
    -- point is what the Coordinates row already says, and a map of it says
    -- nothing more.
    --
    -- No Cargo query here, unlike the other infobox maps. Those ask "what else
    -- matches this page"; this one asks "where has THIS ride been", and the
    -- answer is the coord parameters the module is already holding. Querying
    -- Rides for the page's own Coord..Coord6 would be a round trip to fetch
    -- what was passed in.
    --
    -- Every location is drawn the same way, which is what the Cargo map did
    -- (one pin image for all six). None is marked historic: the extra
    -- coordinates are not a relocation trail. On the live wiki they are the two
    -- ENDS of one ride -- Cable Car (Attractiepark Slagharen), C.P. Huntington
    -- Train (Lake Compounce), Alpine Springs Express Gondola -- so a hollow
    -- "used to be here" ring would be a straight misreading of the data.
    local coordPoints = {}
    for _, pair in ipairs(COORD_PARAMS) do
        local lat = tonumber(infobox:getParam(pair.lat))
        local lon = tonumber(infobox:getParam(pair.long))
        if lat and lon then
            table.insert(coordPoints, {
                p = mw.title.getCurrentTitle().text,
                k = cargoUtils.cleanName(self.frameArgs['park'] or ''),
                t = 'ride',
                s = self.frameArgs['status']
                    and mw.language.getContentLanguage():lc(self.frameArgs['status'])
                    or nil,
                y = lat,
                x = lon,
            })
        end
    end
    if #coordPoints > 1 then
        infobox:renderMap({ content = maps.renderPoints(coordPoints) })
    end
end

-- ============================================================
-- setCategories
-- ============================================================

function methodtable.setCategories(self)
    if config.set_categories == false
            or mw.title.getCurrentTitle().namespace ~= 0 then
        return
    end

    table.insert(self.categories, '[[Category:Rides by name]]')

    -- Every status the dropdown offers is categorised. Some class/status
    -- combinations have no category page yet; they redlink, and that list is
    -- the worklist for creating them.
    common.addStatusCategories(self.categories, self.frameArgs['status'], {
        operating                      = 'Operating rides',
        ['under construction']         = 'Under construction rides',
        ['under refurbishment']        = 'Rides under refurbishment',
        ['standing but not operating'] = 'Standing but not operating rides',
        ['in storage']                 = 'Dismantled rides',
        planned                        = 'Planned rides',
        cancelled                      = 'Cancelled rides',
        defunct                        = 'Defunct rides',
        unknown                        = 'Rides whose status is unknown',
    })

    if self.frameArgs['name-former'] then
        table.insert(self.categories,
            '[[Category:Infoboxes using the "name-former" parameter]]')
    end

    local country = self.frameArgs['country']
    if country then
        if country == 'USA' then
            local state = self.frameArgs['state']
            if state then
                if state == 'Georgia' then
                    table.insert(self.categories,
                        '[[Category:Rides in Georgia (state)]]')
                else
                    table.insert(self.categories,
                        string.format('[[Category:Rides in %s]]', state))
                end
            else
                table.insert(self.categories,
                    '[[Category:Rides in the United States]]')
            end
        elseif country == 'ship' then
            table.insert(self.categories, '[[Category:Ships]]')
        else
            local countryHandler = require('Module:Country handler').country
            table.insert(self.categories,
                string.format('[[Category:Rides in %s]]',
                    countryHandler(country)))
        end
    end

    if self.frameArgs['manufacturer'] ~= nil then
        local clean = cargoUtils.cleanParameter(self.frameArgs['manufacturer'])
        if clean ~= nil then
            table.insert(self.categories,
                string.format('[[Category:Rides manufactured by %s]]', clean))
        end
    end

    if self.frameArgs['product'] ~= nil then
        local clean = cargoUtils.cleanParameter(self.frameArgs['product'])
        if clean ~= nil then
            local ns = 14
            if mw.title.new(clean, ns).exists ~= false then
                table.insert(self.categories,
                    string.format('[[Category:%s]]', clean))
            end
        end
    end
	if self.frameArgs['indoor'] == 'yes' then
        table.insert(self.categories, '[[Category:Indoor rides]]')
    end
	if self.frameArgs['enclosed'] == 'yes' then
        table.insert(self.categories, '[[Category:Enclosed rides]]')
    end
	if self.frameArgs['water'] == 'yes' then
        table.insert(self.categories, '[[Category:Water rides]]')
    end
    local cat1Text = cargoUtils.categoryText(self.frameArgs['category1'])
    if cat1Text ~= nil then
        table.insert(self.categories,
            string.format('[[Category:%s]]', cat1Text))
    else
        table.insert(self.categories,
            '[[Category:Rides with no category in the infobox]]')
    end

    local nor = self.frameArgs['number_of_rides']
    if     nor == '2' then table.insert(self.categories, '[[Category:Twin rides]]')
    elseif nor == '3' then table.insert(self.categories, '[[Category:Triple rides]]')
    elseif nor == '4' then table.insert(self.categories, '[[Category:Quadruple rides]]')
    end
end

-- ============================================================
-- setShortDescription
-- ============================================================

function methodtable.setShortDescription(self)
    local shortdesc = 'Ride'
    if self.frameArgs['country'] ~= nil then
        if self.frameArgs['country'] == 'USA'
                and self.frameArgs['state'] ~= nil then
            shortdesc = shortdesc
                .. string.format(' in %s, USA', self.frameArgs['state'])
        elseif self.frameArgs['country'] == 'ship' then
            shortdesc = 'Cruise Ship'
        else
            shortdesc = shortdesc
                .. string.format(' in %s', self.frameArgs['country'])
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

function Ride.new(self)
    local instance = { categories = {} }
    setmetatable(instance, metatable)
    return instance
end

function Ride.main(frame)
    local instance = Ride:new()
    instance:setFrame(frame)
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

--- Entry point for the template doc page:
---   {{#invoke:Infobox/ride/sandbox|templatedata}}
--- No <templatedata> wrapper needed on the doc page; this function emits
--- the full <templatedata>...</templatedata> block via frame:extensionTag(),
--- which the TemplateData extension processes during normal page parsing.
function Ride.templatedata(frame)
    local instance = Ride:new()
    instance:setFrame(frame)
    local infobox = makeInfobox(frame, false)
    instance:populateInfobox(infobox)
    local json = infobox:templatedata()
    return frame:extensionTag({ name = 'templatedata', content = json })
end

return Ride
