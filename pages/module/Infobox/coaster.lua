require('strict')

local values     = require('Module:Infobox/values')

local Coaster = {}
local common     = require('Module:Infobox/common')
local cargoUtils = require('Module:CargoUtils')

local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local config = {
    placeholder_image = 'Amusement Park Placeholder.svg',
}

local DESCRIPTION = 'An infobox for adding information on roller coaster articles.'

local function makeInfobox(frame, withCargo)
    return require('Module:Infobox/typed'):new({
        frame            = frame,
        placeholderImage = config.placeholder_image,
        typeMark         = 'coaster',
        description      = DESCRIPTION,
        cargo            = withCargo and { table = 'Roller_Coasters' } or nil,
    })
end


-- Track-count categories, keyed by count. Only counts with a real category tree
-- are listed; anything outside it adds no category. Kept in step with the same
-- table in Module:Infobox/coaster multitrack, which derives its count from the
-- track sections it renders.
local TRACK_COUNT_WORDS = {
    [2] = 'Twin', [3] = 'Triple', [4] = 'Quad', [6] = 'Sextuple',
}


-- ============================================================
-- populateInfobox
-- ============================================================

function methodtable.populateInfobox(self, infobox)
    local tdV = require('Module:Infobox/values')

    local function has(key) return infobox:getParam(key) ~= nil end

    -- ── Name history ───────────────────────────────────────────────────────
    -- Numbered oldest first, so the highest-numbered name is the one the coaster
    -- carries now; it feeds the header, Name, Name_sortKey and the image
    -- wizard's subject. registerHistory owns the TemplateData for the whole
    -- family, which is what keeps |name= working as an alias of |name1=.
    -- Deliberately no cargoField: renderHeader stores Name itself as a String,
    -- and registerHistory would redeclare Roller_Coasters.Name as a Wikitext string.
    self.nameHistory  = common.getHistoryData(self.frameArgs, 'name')
    local nameCurrent = common.currentHistoryValue(self.nameHistory)
    infobox:registerHistory({ paramBase='name', maxCount=5, example='Steel Vengeance' })

    -- ── Images ─────────────────────────────────────────────────────────────
    infobox:renderImage({
        param               = 'image',
        caption_param       = 'caption',
        cargoField          = 'Image',
        caption_label       = 'Image caption',
        description         = 'Image of the coaster. Filename only, no File: prefix.',
        caption_description = 'Caption displayed under the image.',
        example             = 'Steel Vengeance (Cedar Point) 11.jpg',
        suggested           = true,
        caption_suggested   = true,
        showPlaceholder     = false,
        -- What a photo dropped on this slot depicts: the page is the ride,
        -- the park param is the park. Free classification — the template
        -- being this one IS the answer to the wizard's Type question.
        subject_kind        = 'coaster',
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
        param = 'image2', cargoField = 'Image2',
        label = 'Image 2', description = 'Additional image.',
    })
    infobox:renderImage({
        param = 'image3', cargoField = 'Image3', label = 'Image 3',
        description = 'Third image. Filename only, no File: prefix.',
    })

    -- class: roller / powered / alpine — stored for Cargo and categories.
    -- Not displayed as a separate row; drives the Type pill and setCategories.
    infobox:storeField({ param='class', cargoField='Class',
        label='Class',
        description='Coaster class: "roller", "powered", or "alpine".',
        suggested=true,
        suggestedvalues={'roller', 'powered', 'alpine'},
        default='roller',
        strictValues=true })
    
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
        status_description     = 'Current status of the coaster.',
        status_suggestedvalues = {
            'operating', 'defunct', 'under construction',
            'under refurbishment', 'standing but not operating',
            'in storage', 'planned', 'cancelled', 'unknown',
        },
    })

    -- ── Logo ───────────────────────────────────────────────────────────────
    infobox:renderLogo({ param='logo', example='Cedar Point logo.png',
        description='Logo of the coaster. Filename only, no File: prefix.' })
    
    -- ── Coordinates ────────────────────────────────────────────────────────
    infobox:renderCoord({
        lat_param  = 'coord_lat',
        long_param = 'coord_long',
        lat_label  = 'Coordinates (latitude)',
        long_label = 'Coordinates (longitude)',
        suggested  = true,
        cargoField = 'Coord',
        primary    = true,
        -- With none, Add coordinates in the chip's place (Gadget:CoordPicker).
        mapGap     = { mark = 'coaster', word = 'Coaster', name = nameCurrent },
    })

    -- ── Hero tier ───────────────────────────────────────────────────────────
    -- Reads the resolved height/speed/length/inversions/angle/g-force/opened
    -- projections; fills 4 slots top-down in this priority order, skipping any
    -- the article lacks. Order/icons are per-consumer and changeable here.
    -- record= names the Module:RankingsRegistry record a cell can be badged with.
    infobox:renderHeroTier({ tiers = {
        heroSlots = 4,
        hero = {
            { key='height',     icon='TI-Mountain.svg',          alt='Height',        suffix='tall',       record='coaster-height' },
            { key='speed',      icon='TI-Gauge.svg',             alt='Speed',                              record='coaster-speed' },
            { key='length',     icon='TI-Arrows-horizontal.svg', alt='Length',        suffix='long',       record='coaster-length' },
            { key='inversions', icon='TI-Rotate.svg',            alt='Inversions',    suffix='inversions', record='coaster-inversions' },
            { key='angle',      icon='TI-Angle.svg',             alt='Steepest drop', heroUnit='drop',     valueSuffix = '°', record='coaster-angle' },
            { key='g-force',    icon='TI-Letter-g.svg',          alt='G-Force',       heroUnit='g-force',  record='coaster-gforce' },
            { key='opened',     icon='TI-Calendar-event.svg',    alt='Opened',        heroUnit='opened',   record='coaster-oldest' },
            -- tracks is categorical, not distributional: no Coaster_Distribution
            -- axis, a pinned score instead, and never promoted below two.
            { key='tracks',     icon='TI-Track.svg',             alt='Tracks',        heroUnit='tracks', minValue=2, score=800 },
        },
    } })

    -- ── Dates run (opened · closed) ─────────────────────────────────────────
    -- These fields' HOME is this run (moved out of the General section); they
    -- still own their Cargo/TemplateData here. opened shows the full date in
    -- the run and the year in the hero (accepted duplication). Status left for
    -- the header pill: a state belongs beside the name, not in a run of facts.
    infobox:renderInline({ content = {
        infobox:renderOperatingDates({
            opened  = { param='opened',  label='Opened',
                description='Date the coaster first opened to the public.',
                example='May 5, 2018', suggested=true },
            closed  = { param='closed',  label='Closed',
                description='Final date the coaster operated.',
                example='October 28, 2018', suggested=true },
            opening = { param='opening', label='Opening',
                description='Planned opening date for a coaster under construction.' },
            closing = { param='closing', label='Expected closing', cargoField='Closing',
                description='Date this coaster is expected to close permanently.' },
        })
    } })

    -- ── Design run (manufacturer · product · designer) ──────────────────────
    -- Home moved out of the Design section; builder/theme/material/layout etc.
    -- remain there as the reference grid.
    infobox:renderInline({ content = {
        infobox:renderItem({ param='manufacturer',
            description='Company which manufactured the coaster. Include a wikilink.',
            example='[[Rocky Mountain Construction]]', suggested=true }),
        infobox:renderProduct({
            product_param       = 'product',
            variant_param       = 'product_variant',
            label               = 'Product',
            product_label       = 'Product',
            variant_label       = 'Product variant',
            product_description = 'Mass-produced product name. Always use a wikilink.',
            variant_description = 'Subcategory of the product.',
            product_suggested   = true,
            product_example     = '[[Hybrid RMC (RMC product)|Hybrid RMC]]',
        })
    } })
    
    -- ── Design section (hardcoded col=2 matching editorial convention) ──────
    -- Type pills: class + category1-6. Material is Track material's row.
    local types = common.storeCoasterTypes(infobox)
    local typeCats = {}
    local classLink = values.coasterClassLinks[has('class') and infobox:getParam('class') or 'roller']
    if classLink then table.insert(typeCats, classLink) end
    for _, v in ipairs(types) do table.insert(typeCats, cargoUtils.linkValue(v)) end

    local layoutVal     = infobox:getParam('layout')
    local layoutDisplay = layoutVal and values.layoutLinks[layoutVal] or nil
    
    local catCols = #types >= 2 and 2 or 1

    -- tracks: every coaster has at least one, so Cargo always carries a count
    -- and an unset |tracks= stores 1. Only a multi-track coaster is worth a row,
    -- so the item is built unconditionally (Cargo + TemplateData) but placed in
    -- the General section only above 1 — the same floor the hero tier applies.
    local tracksCount = tonumber(infobox:getParam('tracks') or '') or 1
    local tracksItem  = infobox:renderInteger({ param='tracks', label='Tracks',
        cargoField='Tracks', default=1,
        description='Number of tracks. Leave blank for a single-track coaster.' })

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
            -- |operator= is a deprecated alias. Beside a linked park an owner
            -- means the coaster is on loan (Module:Travelling, DR-006).
            infobox:renderItem({ param='owner', aliases={'operator'},
                label='Owner', cargoField='Owner',
                description='Company or person owning the coaster. For a travelling coaster, '
                    .. 'the showman; at a park, only when on loan from someone else.',
                suggested=true }),
            infobox:renderItem({ param='soundtrack',
                description='Official soundtrack information.', suggested=true }),
            infobox:renderItem({ param='replaced',
                description='Coaster which previously occupied the same plot of land.',
                suggested=true }),
            infobox:renderItem({ param='replacement',
                description='Coaster installed after this attraction was removed.',
                suggested=true }),
            infobox:renderItem({ param='construction',
                label='Onsite construction',
                description='Company that handled onsite assembly.',
                example='[[RCS GmbH]]' }),
            infobox:renderItem({ param='cost',
	            description='Cost of building the attraction.',
	            example='$30,000,000', suggested=true }),
            infobox:renderItem({ param='builder',
                description='Use instead of manufacturer when more appropriate.',
                suggested=true }),
            infobox:renderItem({ param='designer',
	            description='Engineers and designers involved in the project.',
	            example='[[Alan Schilke]]', suggested=true }),
            infobox:renderItem({ param='theme', 
            	label='Theme',
                description='The theme of the ride.', 
                suggested = true,
                example = 'Haunted mansion' }),
            infobox:renderItem({ param='theme_manufacturer', 
            	label='Theme manufacturer',
                description='Company which designed and built the theming.', 
                suggested = true }),
            infobox:renderItem({ param='animatronics',
                description='Number or description of animatronic figures.',
                suggested=true }),
            infobox:renderItem({ param='track_material', label='Track material',
                cargoField='Track_Material', cargoType='String',
                description='What the track is made of. Mixed for a mixed track such as Topper or Titan track.',
                suggested=true, strictValues=true, suggestedvalues=values.material }),
            infobox:renderItem({ param='support_material', label='Support material',
                cargoField='Support_Material', cargoType='String',
                description='What the supporting structure is made of. Only use when different to track material.',
                strictValues=true, suggestedvalues=values.material }),
            tracksCount > 1 and tracksItem or '',
            -- layout: stored raw; display uses LAYOUT_LINKS map.
    		infobox:renderItem({ value=layoutDisplay, 
    			param='layout',
    			cargoField='Layout',
		        label='Layout',
		        description='Track layout of the coaster, if it follows a named pattern.',
		        suggestedvalues = values.layoutValues 
    		}),
            infobox:renderItem({ param='lift/launch', label='Propulsion',
                cargoField='Lift_Launch',
                description='Propulsion method: chain lift, launch system, or similar.',
                example='[[Chain lift]]', suggested=true }),
            infobox:renderCategories({
                label       = 'Type',
                values      = typeCats,
                storeCargo  = false,
                colspan     = catCols,
            }),
        },
    })

    -- ── Specifications section ──────────────────────────────────────────────
    -- inversions conditional label: if rider_inversions set, relabel as Track inversions
    local invLabel = has('rider_inversions') and 'Track inversions' or 'Inversions'
    
    -- ── Metadata-only fields ───────────────────────────────────────────────
    infobox:storeField({ param='units',    cargoField='Units',
        label='Units',
        description='Unit system used in the infobox. US coasters use imperial; all others use metric.',
        suggested=true, suggestedvalues=tdV.units, example='imperial',
        strictValues=true, default='metric' })

    local ridersTrainItem = infobox:renderInteger({ param='riders/train',
        label='Riders per train', cargoField='Riders_Train',
        description='Number of guests per train.', suggested=true })
    -- Numbered slots, bare |restraints= as the first, stored as a list.
    local restraintsItem = infobox:renderCategories({ paramBase='restraints', count=2,
        label='Restraints', cargoField='Restraints',
        description='Restraint system. A second slot for a car carrying two, such as a hamster wheel\'s spinning and fixed seats.',
        suggested=true, strictValues=true, suggestedvalues = values.restraints })
        
    infobox:renderSection({
        autoColumns = true,
        title       = 'Specifications<span id="units-dummy"></span>',
        content     = {
            infobox:renderItem({ param='serialnumber', label='Serial number',
                cargoField='Serial_Number',
                description='Serial number of the attraction.', example='145' }),
            infobox:renderDimensions({
                param1       = 'dimension1', param2       = 'dimension2',
                label        = 'Area',
                label1       = 'Length of plot', label2 = 'Breadth of plot',
                description1 = 'Length of the plot in feet (US) or metres.',
                description2 = 'Breadth of the plot in feet (US) or metres.',
                suggested1   = true, suggested2 = true,
                field1       = 'Dimension1', field2 = 'Dimension2',
            }),
            has('train_manufacturer') and '' or ridersTrainItem,
            has('train_manufacturer') and '' or restraintsItem,
            infobox:renderInteger({ param='riders/hour', label='Riders per hour',
                cargoField='Riders_Hour',
                description='Number of riders per hour.', suggested=true }),
            infobox:renderLength({ param='height',
                description='Maximum height from ground level in feet (US) or metres.',
                example='200', metric=true, suggested=true }),
            infobox:renderLength({ param='diff_elevation', label='Elevation change',
                cargoField='Diff_Elevation',
                description='Height difference between highest and lowest point.',
                metric=true }),
            infobox:renderLength({ param='drop', label='Tallest drop',
                cargoField='Tallest_Drop',
                description='Height of the tallest drop in feet (US) or metres.',
                metric=true, suggested=true }),
            infobox:renderLength({ param='length', label='Track length',
                description='Total track length in feet (US) or metres.',
                metric=true, suggested=true }),
            infobox:renderSpeed({ param='speed',
                description='Top speed in mph (US) or km/h.',
                metric=true, suggested=true }),
            -- inversions: label adapts when rider_inversions is also set
            infobox:renderInteger({ label=invLabel, 
                param='inversions',
                cargoField='Track_Inversions', 
                allowZero=true, 
                suggested=true,
                description='Number of track inversions (loops, corkscrews, etc.).' }),
            infobox:renderInteger({ param='rider_inversions', 
            cargoField='Rider_Inversions',
                allowZero=true, suggested=true,
                description='Number of inversions a rider experiences when different to track inversions.' }),
            infobox:renderFloat({ param='angle', label='Steepest drop', cargoField='Angle',
                unit='°', suggested=true,
                description='Angle of the steepest descent in degrees.' }),
            infobox:renderFloat({ param='bank_angle', label='Bank angle', cargoField='Bank_Angle',
                unit='°', description='Maximum bank angle in degrees.' }),
            infobox:renderItem({ param='duration', class='infobox__item--numeric',
                description='Ride duration (e.g. 2:30).', suggested=true }),
            infobox:renderFloat({ param='g-force', label='G-force', cargoField='GForce',
                unit=" ''g''", description='G-force rating of the coaster.' }),
        },
    })

    -- ── Rolling Stock section (only when train_manufacturer is set) ──────────
    infobox:renderSection({
        title   = 'Rolling stock',
        col     = 2,
        content = {
        	infobox:renderItem({ param='train_manufacturer', label='Manufacturer',
                cargoField='Train_Manufacturer',
                description='Manufacturer of the rolling stock, when different from the coaster manufacturer.' }),
            has('train_manufacturer') and ridersTrainItem or '',
            has('train_manufacturer') and restraintsItem or '',
        },
    })

    -- ── Restrictions ───────────────────────────────────────────────────────
    infobox:renderRestrictions()

    -- ── History ────────────────────────────────────────────────────────────
    -- Names only, and no tabber: for a travelling coaster the operators over time
    -- are already told by its past-location infoboxes, so Names would be the
    -- only tab. renderHistory returns nil for a single name — it still writes
    -- the Cargo row — so an unrenamed coaster gets no section at all.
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
        description='YouTube video ID for a video of the coaster.',
        example='dQw4w9WgXcQ', suggested=true })
    infobox:renderVideo({ param='video2', cargoField='Video2',
        label='Video 2', description='YouTube video ID for a second video.' })
    infobox:renderVideo({ param='video3', cargoField='Video3',
        label='Video 3', description='YouTube video ID for a third video.' })
    infobox:renderVideoSection()
end

-- ============================================================
-- setCategories
-- ============================================================

function methodtable.setCategories(self)
    if config.set_categories == false
            or mw.title.getCurrentTitle().namespace ~= 0 then
        return
    end

    -- Resolve class label ('roller', 'powered', or 'alpine')
    local classKey
    if self.frameArgs['class'] == 'alpine' then
        classKey = 'alpine'
    elseif self.frameArgs['class'] == 'powered' then
        classKey = 'powered'
    else
        classKey = 'roller'
    end

    table.insert(self.categories,
        string.format('[[Category:%s coasters by name]]', classKey))

    -- Every status the dropdown offers is categorised. Some class/status
    -- combinations have no category page yet; they redlink, and that list is
    -- the worklist for creating them.
    common.addStatusCategories(self.categories, self.frameArgs['status'], {
        operating                      = 'Operating '    .. classKey .. ' coasters',
        ['under construction']         = 'Under construction ' .. classKey .. ' coasters',
        ['under refurbishment']        = classKey .. ' coasters under refurbishment',
        ['standing but not operating'] = 'Standing but not operating ' .. classKey .. ' coasters',
        ['in storage']                 = 'Dismantled ' .. classKey .. ' coasters',
        planned                        = 'Planned ' .. classKey .. ' coasters',
        cancelled                      = 'Cancelled ' .. classKey .. ' coasters',
        defunct                        = 'Defunct ' .. classKey .. ' coasters',
        unknown                        = classKey .. ' coasters whose status is unknown',
    })

    local country = self.frameArgs['country']
    if country then
        if country == 'USA' then
            local state = self.frameArgs['state']
            if state then
                if state == 'Georgia' then
                    table.insert(self.categories, string.format(
                        '[[Category:%s coasters in Georgia (state)]]', classKey))
                else
                    table.insert(self.categories, string.format(
                        '[[Category:%s coasters in %s]]', classKey, state))
                end
            else
                table.insert(self.categories, string.format(
                    '[[Category:%s coasters in the United States]]', classKey))
            end
        elseif country == 'ship' then
            table.insert(self.categories, string.format(
                '[[Category:%s coasters on ships]]', classKey))
        else
            local countryHandler = require('Module:Country handler').country
            table.insert(self.categories, string.format(
                '[[Category:%s coasters in %s]]', classKey, countryHandler(country)))
        end
    end

    if self.frameArgs['manufacturer'] ~= nil then
        local clean = cargoUtils.cleanParameter(self.frameArgs['manufacturer'])
        if clean ~= nil then
            table.insert(self.categories, string.format(
                '[[Category:%s coasters manufactured by %s]]', classKey, clean))
        end
    end

    if self.frameArgs['product'] ~= nil then
        local clean = cargoUtils.cleanParameter(self.frameArgs['product'])
        if clean ~= nil and mw.title.new(clean, 14).exists ~= false then
            table.insert(self.categories, string.format('[[Category:%s]]', clean))
        end
    end

    common.addCoasterTypeCategories(self.categories, self.frameArgs, classKey)

    -- Layout category
    if self.frameArgs['layout'] ~= nil then
        local layout = self.frameArgs['layout']
        local article = (layout == 'Oval' or layout == 'Accelerator' or layout == 'Out and Back' or layout == 'L-Shaped Out and Back') and 'an' or 'a'
        table.insert(self.categories, string.format(
            '[[Category:%s coasters with %s %s layout]]', classKey, article, layout))
    end
    
    -- Track count. Unset means one track (matching the Cargo default), which
    -- has no category of its own.
    local word = TRACK_COUNT_WORDS[tonumber(self.frameArgs['tracks'] or '') or 1]
    if word then
        table.insert(self.categories, string.format(
            '[[Category:%s %s coasters]]', word, classKey))
    end
end

-- ============================================================
-- setShortDescription
-- ============================================================

function methodtable.setShortDescription(self)
    local shortdesc = 'Coaster'
    local country = self.frameArgs['country']
    if country ~= nil then
        if country == 'USA' and self.frameArgs['state'] ~= nil then
            shortdesc = shortdesc
                .. string.format(' in %s, USA', self.frameArgs['state'])
        elseif country == 'ship' then
            shortdesc = 'Coaster onboard a cruise ship'
        elseif country ~= nil then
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

function Coaster.new(self)
    local instance = { categories = {} }
    setmetatable(instance, metatable)
    return instance
end

function Coaster.main(frame)
    local instance = Coaster:new()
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

function Coaster.templatedata(frame)
    local instance = Coaster:new()
    instance:setFrame(frame)
    local infobox = makeInfobox(frame, false)
    instance:populateInfobox(infobox)
    return frame:extensionTag({ name = 'templatedata', content = infobox:templatedata() })
end

return Coaster
