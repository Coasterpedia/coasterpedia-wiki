require('strict')

--[[
    Module:Infobox/water slide
    ===================================
    Water slide infobox migrated to Module:Infobox/typed.
    Cargo table: Water_Slides
]]

local WaterSlide = {}
local common     = require('Module:Infobox/common')
local cargoUtils = require('Module:CargoUtils')
local values     = require('Module:Infobox/values')

local metatable   = {}
local methodtable = {}

--- Raw slot values for a numbered param, bare name = slot 1 (§3.5). Gaps
--- collapse: an empty slot 1 with slot 2 set yields one value, and nothing
--- renumbers. Callers apply their own cleaning — a product slot resolves through
--- cargoUtils, a class slot is matched as typed.
local function slotValues(frameArgs, base, count)
    local out = {}
    for i = 1, count do
        local raw = frameArgs[base .. i]
        if i == 1 and raw == nil then raw = frameArgs[base] end
        if raw ~= nil then table.insert(out, raw) end
    end
    return out
end

-- Component slots
local MAX_COMPONENTS = 10
local COMPONENT_TABLE = 'Water_Slide_Components'
-- Class slots (§10.6), matching the product-side capability list in §3.4.
local MAX_CLASSES    = 4
metatable.__index = methodtable

local config = {
    placeholder_image = 'Amusement Park Placeholder.svg',
}

local DESCRIPTION = 'An infobox for adding information on water slide articles.'

local function makeInfobox(frame, withCargo)
    return require('Module:Infobox/typed'):new({
        frame            = frame,
        placeholderImage = config.placeholder_image,
        typeMark         = 'slide',
        description      = DESCRIPTION,
        cargo            = withCargo and { table = 'Water_Slides' } or nil,
    })
end

-- ============================================================
-- populateInfobox
-- ============================================================

function methodtable.populateInfobox(self, infobox)
    local tdV = require('Module:Infobox/values')

    local function has(key) return infobox:getParam(key) ~= nil end

    -- ── Name history ───────────────────────────────────────────────────────
    -- Numbered oldest first, so the highest-numbered name is the one the water slide
    -- carries now; it feeds the header, Name, Name_sortKey and the image
    -- wizard's subject. registerHistory owns the TemplateData for the whole
    -- family, which is what keeps |name= working as an alias of |name1=.
    -- Deliberately no cargoField: renderHeader stores Name itself as a String,
    -- and registerHistory would redeclare Water_Slides.Name as a Wikitext string.
    self.nameHistory  = common.getHistoryData(self.frameArgs, 'name')
    local nameCurrent = common.currentHistoryValue(self.nameHistory)
    infobox:registerHistory({ paramBase='name', maxCount=5, example='AquaDunk' })

    -- ── Images ─────────────────────────────────────────────────────────────
    infobox:renderImage({
        param               = 'image',
        caption_param       = 'caption',
        cargoField          = 'Image',
        caption_label       = 'Image caption',
        description         = 'Image of the slide. Filename only, no File: prefix.',
        caption_description = 'Caption displayed under the image.',
        example             = 'AquaDunk (Disney Cruise Line) 01.jpg',
        suggested           = true,
        caption_suggested   = true,
        showPlaceholder     = false,
        -- What a photo dropped on this slot depicts: the page is the ride,
        -- the park param is the park. Free classification — the template
        -- being this one IS the answer to the wizard's Type question.
        subject_kind        = 'water slide',
        subject_name        = nameCurrent,
        subject_park_param  = 'park',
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
        location_param = 'location',
        state_param    = 'state',
        country_param  = 'country',
        -- Status is the header's pill, not a row: the outline is what tells a
        -- state from the type rule above, which shares its hue family.
        status_param           = 'status',
        status_required        = true,
        status_suggested       = true,
        status_description     = 'Current status of the slide.',
        status_suggestedvalues = {
            'operating', 'defunct', 'under construction',
            'under refurbishment', 'standing but not operating',
            'in storage', 'planned', 'cancelled', 'unknown',
        },
    })

    -- ── Logo ───────────────────────────────────────────────────────────────
    infobox:renderLogo({ param='logo', example='Schlitterbahn logo.png',
        description='Logo of the slide. Filename only, no File: prefix.' })
    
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
        mapGap     = { mark = 'slide', word = 'Water slide', name = nameCurrent },
    })

    -- ── Metadata-only fields ───────────────────────────────────────────────
    infobox:storeField({ param='units',    cargoField='Units',
        label='Units',
        description='Unit system used in the infobox. US slides use imperial; all others use metric.',
        suggested=true, suggestedvalues=tdV.units, example='metric',
        strictValues=true, default='metric' })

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
                description='Date the slide first opened to the public.',
                example='July 19, 2018', suggested=true }),
            infobox:renderDate({ param='closed',  label='Closed',
                description='Final date the slide operated.',
                example='July 19, 2018', suggested=true }),
            infobox:renderDate({ param='opening', label='Opening',
                description='Planned opening date for a slide under construction.' }),
            infobox:renderDate({ param='closing', label='Expected closing',
                cargoField='Closing',
                description='Date this slide is expected to close permanently.' }),
            infobox:renderItem({ param='environment', label='Environment',
                description='Whether the slide is indoors, outdoors, or mixed.',
                suggested=true,
                suggestedvalues={'Indoors', 'Outdoors', 'Mixed'},
                strictValues=true }),
            infobox:renderItem({ param='soundtrack',
                description='Official soundtrack information.', suggested=true }),
            infobox:renderItem({ param='replaced',
                description='Slide which previously occupied the same plot of land.',
                suggested=true }),
            infobox:renderItem({ param='replacement',
                description='Slide installed after this attraction was removed.',
                suggested=true }),
            infobox:renderItem({ param='cost',
                description='Cost of building the attraction.',
                example='$5,000,000', suggested=true }),
        },
    })

    -- ── Specifications section ──────────────────────────────────────────────
    local catCols = 1
    if has('category2') then
    	catCols = 2
    end
    if has('category4') then
    	catCols = 3
	end

    infobox:renderSection({
        autoColumns = true,
        title       = 'Specifications<span id="units-dummy"></span>',
        content     = {
            infobox:renderItem({ param='manufacturer',
                description='Company which manufactured the slide. Include a wikilink.',
                example='[[ProSlide Technology]]', suggested=true }),
            infobox:renderItem({ param='builder',
                description='Use instead of manufacturer when more appropriate.',
                suggested=true }),
            infobox:renderItem({ param='designer',
                description='Engineers and designers involved in the project.',
                suggested=true }),
            infobox:renderItem({ param='theme_manufacturer', label='Theme manufacturer',
                description='Company which designed and built the theming.' }),
            infobox:renderItem({ param='animatronics',
                description='Number or description of animatronic figures.',
                suggested=true }),
            infobox:renderItem({ param='construction',
                label='Onsite construction',
                description='Company that handled onsite assembly.' }),
            -- A slide is commonly assembled from several products, each with its
            -- own variant (§10.2). Slot 1 is aliased to the bare |product= and
            -- |product_variant=, so the single-product common case is unchanged.
            infobox:renderProduct({
                product_param       = 'product',
                variant_param       = 'product_variant',
                count               = MAX_COMPONENTS,
                componentTable      = COMPONENT_TABLE,
                label               = 'Product',
                product_label       = 'Product',
                variant_label       = 'Product variant',
                product_description = 'Mass-produced product name. Always use a wikilink.'
                    .. ' A slide built from several products takes one per slot.',
                variant_description = 'Subcategory of the product, qualifying the product'
                    .. ' in the same numbered slot.',
                product_suggested   = true,
                product_example     = '[[TurboTWISTER (ProSlide product)|TurboTWISTER]]',
            }),
            -- A list (§10.6): a single flume can take several ride vehicles, so
            -- Class is multi-valued whether or not the slide has components.
            -- `Multi` stays a legal value until the pages still using it are
            -- converted by hand.
            infobox:renderCategories({ paramBase='class', label='Class',
                count=MAX_CLASSES, cargoField='Class',
                description='Slide class: Body, Mat, Tube or Sled. A slide taking'
                    .. ' more than one goes in more than one slot.',
                suggested=true,
                suggestedvalues={'Body', 'Mat', 'Tube', 'Sled'},
                strictValues=true }),
            infobox:renderItem({ param='containment', label='Containment',
                description='Whether the flume is Enclosed, Open, or Partially enclosed.',
                suggested=true,
                suggestedvalues={'Enclosed', 'Open', 'Partially enclosed'},
                strictValues=true }),
            infobox:renderItem({ param='exit', label='Exit',
                cargoField='Exit_Type',
                description='Exit method: Pool or Runout.',
                suggested=true,
                suggestedvalues={'Pool', 'Runout'},
                strictValues=true }),
            infobox:renderInteger({ param='number_of_slides', label='Number of slides',
                description='Number of identical lanes or slides operating at this location.',
                cargoField='Number_Of_Slides' }),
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
            infobox:renderItem({ param='riders/hour', label='Riders per hour',
                cargoField='Riders_Hour', suggested=true,
                description='Number of riders per hour.' }),
            infobox:renderItem({ param='riders/tube', label='Riders per tube',
                cargoField='Riders_Tube', suggested=true,
                description='Number of riders per tube.' }),
            infobox:renderLength({ param='height',
                description='Maximum height from ground level in feet (US) or metres.',
                metric=true, suggested=true }),
            infobox:renderLength({ param='diff_elevation', label='Elevation change',
                cargoField='Diff_Elevation',
                description='Height difference between highest and lowest point.',
                metric=true, suggested=true }),
            infobox:renderLength({ param='drop', label='Tallest drop',
                cargoField='Drop_Height',
                description='Tallest single drop in feet (US) or metres.',
                metric=true }),
            infobox:renderLength({ param='length', label='Length',
                description='Total length of the slide in feet (US) or metres.',
                metric=true, suggested=true }),
            -- linkValues: the slide types are the same vocabulary the water
            -- slide product infobox already links, and every member of it is a
            -- page or a redirect into Coasterpedia:Guide to water slides. A
            -- value the editor already wikilinked is left alone. The same list
            -- fills the dropdown here, and stays open — no strictValues, so an
            -- unlisted type is content rather than an error.
            infobox:renderCategories({
                label       = 'Category',
                paramBase   = 'category',
                count       = 6,
                description = 'Generic type of the slide (e.g. Bowl, Racer, Water Coaster).',
                suggested   = true,
                suggestedvalues = values.waterSlideTypes,
                linkValues  = true,
                colspan     = catCols,
            }),
        },
    })

    -- ── Restrictions ───────────────────────────────────────────────────────
    infobox:renderRestrictions({
        additional = {
            weight = {
                { param      = 'max_weight_per_tube',
                  label      = 'Maximum weight per tube',
                  cargoField = 'Max_Weight_Per_Tube',
                  description = 'Maximum combined weight per tube in lb (US) or kg.' },
            },
        },
    })

    -- ── History ────────────────────────────────────────────────────────────
    -- Names only, and no tabber: for a travelling water slide the operators over time
    -- are already told by its past-location infoboxes, so Names would be the
    -- only tab. renderHistory returns nil for a single name — it still writes
    -- the Cargo row — so an unrenamed water slide gets no section at all.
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
            class       = 'infobox__section--hasBackground infobox__history',
            content     = nameHistoryHTML,
        })
    end

    -- ── Video ──────────────────────────────────────────────────────────────
    infobox:renderVideo({ param='video',  cargoField='Video',
        label='Video',
        description='YouTube video ID for a video of the slide.',
        example='i3V63P1dkCY', suggested=true })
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

    table.insert(self.categories, '[[Category:Water slides by name]]')

    -- Every status the dropdown offers is categorised. Some class/status
    -- combinations have no category page yet; they redlink, and that list is
    -- the worklist for creating them.
    common.addStatusCategories(self.categories, self.frameArgs['status'], {
        operating                      = 'Operating water slides',
        ['under construction']         = 'Under construction water slides',
        ['under refurbishment']        = 'Water slides under refurbishment',
        ['standing but not operating'] = 'Standing but not operating water slides',
        -- Dismantled, not Stored: Stored water slides has never existed.
        ['in storage']                 = 'Dismantled water slides',
        planned                        = 'Planned water slides',
        cancelled                      = 'Cancelled water slides',
        defunct                        = 'Defunct water slides',
        unknown                        = 'Water slides whose status is unknown',
    })

    local country = self.frameArgs['country']
    if country then
        if country == 'USA' then
            local state = self.frameArgs['state']
            if state then
                if state == 'Georgia' then
                    table.insert(self.categories,
                        '[[Category:Water slides in Georgia (state)]]')
                else
                    table.insert(self.categories, string.format(
                        '[[Category:Water slides in %s]]', state))
                end
            else
                table.insert(self.categories,
                    '[[Category:Water slides in the United States]]')
            end
        elseif country == 'ship' then
            table.insert(self.categories, '[[Category:Water slides on ships]]')
        else
            local countryHandler = require('Module:Country handler').country
            table.insert(self.categories, string.format(
                '[[Category:Water slides in %s]]', countryHandler(country)))
        end
    end

    if self.frameArgs['manufacturer'] ~= nil then
        local clean = cargoUtils.cleanParameter(self.frameArgs['manufacturer'])
        if clean ~= nil then
            table.insert(self.categories, string.format(
                '[[Category:Water slides manufactured by %s]]', clean))
        end
    end

    -- One category per component, not slot 1 only (§10.5).
    for _, raw in ipairs(slotValues(self.frameArgs, 'product', MAX_COMPONENTS)) do
        local clean = cargoUtils.cleanParameter(raw)
        if clean ~= nil and mw.title.new(clean, 14).exists ~= false then
            table.insert(self.categories, string.format('[[Category:%s]]', clean))
        end
    end

    for i = 1, 6 do
        local cat = cargoUtils.categoryText(self.frameArgs['category' .. i])
        if cat ~= nil then
            table.insert(self.categories, string.format(
                '[[Category:%s water slides]]', cat))
        end
    end

    -- A body-and-tube slide lands in both categories (§10.6). `Multi` keeps its
    -- own category until the pages still using it are converted by hand — that
    -- category is the worklist, and it empties exactly when Multi can retire.
    local classMap = {
        Body  = 'Body water slides',
        Mat   = 'Mat water slides',
        Multi = 'Multi water slides',
        Sled  = 'Sled water slides',
        Tube  = 'Tube water slides',
    }
    for _, class in ipairs(slotValues(self.frameArgs, 'class', MAX_CLASSES)) do
        if classMap[class] then
            table.insert(self.categories,
                string.format('[[Category:%s]]', classMap[class]))
        end
    end

    local env = self.frameArgs['environment']
    if env ~= nil then
        local envMap = {
            Indoors  = 'Indoors water slides',
            Outdoors = 'Outdoors water slides',
            Mixed    = 'Mixed water slides',
        }
        if envMap[env] then
            table.insert(self.categories,
                string.format('[[Category:%s]]', envMap[env]))
        end
    end

    local containment = self.frameArgs['containment']
    if containment ~= nil then
        local cMap = {
            Enclosed             = 'Enclosed water slides',
            Open                 = 'Open water slides',
            ['Partially enclosed'] = 'Partially enclosed water slides',
        }
        if cMap[containment] then
            table.insert(self.categories,
                string.format('[[Category:%s]]', cMap[containment]))
        end
    end

    local exit = self.frameArgs['exit']
    if exit ~= nil then
        local exitMap = {
            Pool   = 'Pool exit water slides',
            Runout = 'Runout exit water slides',
        }
        if exitMap[exit] then
            table.insert(self.categories,
                string.format('[[Category:%s]]', exitMap[exit]))
        end
    end
end

-- ============================================================
-- setShortDescription
-- ============================================================

function methodtable.setShortDescription(self)
    local shortdesc = 'Water slide'
    local country = self.frameArgs['country']
    if country ~= nil then
        if country == 'USA' and self.frameArgs['state'] ~= nil then
            shortdesc = shortdesc
                .. string.format(' in %s, USA', self.frameArgs['state'])
        elseif country ~= 'ship' then
            shortdesc = shortdesc
                .. string.format(' in %s', country)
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

function WaterSlide.new(self)
    local instance = { categories = {} }
    setmetatable(instance, metatable)
    return instance
end

function WaterSlide.main(frame)
    local instance = WaterSlide:new()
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

--- Declares Water_Slide_Components (§10.3) from Template:Water slide components.
--- Cargo takes one #cargo_declare per template page and Template:Infobox water
--- slide already spends it on Water_Slides, so the child table needs a template
--- of its own. That template is never transcluded in an article — the infobox's
--- #cargo_attach is what keeps the rows alive across a Recreate data.
function WaterSlide.componentTable(frame)
    return require('Module:Infobox/typed').declareTable(
        frame, COMPONENT_TABLE, require('Module:Infobox/typed').componentFields())
end

function WaterSlide.templatedata(frame)
    local instance = WaterSlide:new()
    instance:setFrame(frame)
    local infobox = makeInfobox(frame, false)
    instance:populateInfobox(infobox)
    return frame:extensionTag({ name = 'templatedata', content = infobox:templatedata() })
end

return WaterSlide
