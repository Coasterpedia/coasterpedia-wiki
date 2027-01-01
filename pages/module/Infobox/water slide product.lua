--[[
    Module:Infobox/water slide product — {{Infobox water slide product}}.

    Declares Water_Slide_Products and writes one synthesised base-variant row into
    Water_Slide_Product_Variants (§4.3).

    `class` here is the rider vehicle, matching the attraction's param name, and
    it is a capability list: a product offered as both Body and Tube fills two
    slots rather than taking the attraction's single-value "Multi" (§3.4).
]]

require('strict')

local Slide  = {}
local common = require('Module:Infobox/product/common')
local values = require('Module:Infobox/values')

local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local CLASS    = 'water slide'
local SUBTITLE = 'Water slide product'

local DESCRIPTION = 'An infobox for water slide product articles.'

local VEHICLE_VALUES   = { 'Body', 'Mat', 'Tube', 'Sled' }
local MATERIAL_VALUES  = { 'Plastic', 'Metal', 'Concrete', 'Other' }
local CONTAINMENT_VALUES = { 'Enclosed', 'Open', 'Partially enclosed' }

-- Shared with the water slide infobox's |category= slots, which offer the
-- same vocabulary.
local TYPE_VALUES = values.waterSlideTypes

local SPEC_PARAMS = {
    'number_of_slides', 'diameter', 'length', 'drop', 'diff_elevation', 'angle',
    'max_weight', 'max_weight_per_tube',
}

local function specItems(infobox, storeCargo)
    local items = common.sharedSpecItems(infobox, storeCargo)
    local extra = {
        infobox:renderInteger({ param = 'number_of_slides', label = 'Number of slides',
            cargoField = 'Number_Of_Slides', storeCargo = storeCargo, suggested = true,
            description = 'Number of parallel slides in this configuration.' }),
        infobox:renderLength({ param = 'diameter', label = 'Diameter',
            cargoField = 'Diameter', storeCargo = storeCargo, metric = true,
            description = 'Diameter of the bowl, funnel or other round feature in feet (US) or metres.' }),
        infobox:renderLength({ param = 'length', label = 'Length',
            cargoField = 'Length', storeCargo = storeCargo,
            metric = true, suggested = true,
            description = 'Total length of the slide in feet (US) or metres.' }),
        infobox:renderLength({ param = 'drop', label = 'Tallest drop',
            cargoField = 'Drop_Height', storeCargo = storeCargo, metric = true,
            description = 'Height of the tallest drop in feet (US) or metres.' }),
        infobox:renderLength({ param = 'diff_elevation', label = 'Elevation change',
            cargoField = 'Diff_Elevation', storeCargo = storeCargo,
            description = 'Difference between the start and end elevation.' }),
        infobox:renderFloat({ param = 'angle', label = 'Steepest drop',
            cargoField = 'Angle', storeCargo = storeCargo, unit = '°',
            description = 'Angle of the steepest descent in degrees.' }),
        infobox:renderWeight({ param = 'max_weight', label = 'Maximum rider weight',
            cargoField = 'Max_Weight', storeCargo = storeCargo,
            description = 'Maximum rider weight in pounds (US) or kilograms.' }),
        infobox:renderWeight({ param = 'max_weight_per_tube',
            label = 'Maximum weight per tube',
            cargoField = 'Max_Weight_Per_Tube', storeCargo = storeCargo,
            description = 'Maximum combined weight per tube in lb (US) or kg.' }),
    }
    for _, item in ipairs(extra) do table.insert(items, item) end
    return items
end

--- §3.4. Closed sets validate; `type` is open and only suggests.
local function productItems(infobox)
    return {
        infobox:renderCategories({ label = 'Class', paramBase = 'class', count = 4,
            cargoField = 'Class', suggestedvalues = VEHICLE_VALUES,
            strictValues = true, suggested = true,
            description = 'Rider vehicles this product is offered for, one per slot.'
                .. ' A product offered for both body and tube fills two.' }),
        infobox:renderCategories({ label = 'Type', paramBase = 'type', count = 6,
            cargoField = 'Type', suggestedvalues = TYPE_VALUES, suggested = true,
            linkValues = true,
            description = 'Slide types this product is offered as.' }),
        infobox:renderCategories({ label = 'Containment', paramBase = 'containment',
            count = 3, cargoField = 'Containment',
            suggestedvalues = CONTAINMENT_VALUES, strictValues = true, suggested = true,
            description = 'Whether the flume is enclosed, open, or partially enclosed.' }),
        infobox:renderCategories({ label = 'Slide material', paramBase = 'slide_material',
            count = 2, cargoField = 'Slide_Material',
            suggestedvalues = MATERIAL_VALUES, strictValues = true,
            description = 'Material the flume is built from.' }),
        -- Integer list, so 1/2/3-rider tubes sort and range-filter (§3.4).
        infobox:renderCategories({ label = 'Riders per tube', paramBase = 'riders/tube',
            count = 6, cargoField = 'Riders_Tube', cargoType = 'List (#) of Integer',
            description = 'Rider counts the tube is offered in. One per slot.' }),
    }
end

local function populate(infobox, specTarget, variantCount, titles)
    common.storeMetadata(infobox)
    -- Images, then the header: renderImage and renderHeader each return a
    -- handle, and the explicit-content renderInfobox below resolves them in
    -- place rather than from `entries`.
    local topContent = {
        common.renderImages(infobox, CLASS, titles),
        common.renderHeader(infobox, SUBTITLE, 'TWISTER'),
    }

    infobox:storeField({ cargoField = 'Variant_Count', cargoType = 'Integer',
        value = variantCount and tostring(variantCount) or nil })

    local details = {}
    for _, item in ipairs(common.identityItems(infobox)) do table.insert(details, item) end
    for _, item in ipairs(productItems(infobox)) do table.insert(details, item) end

    local sections = {
        infobox:renderSection({
            title   = 'Details<span id="units-dummy"></span>',
            content = details,
            col     = 3,
        }, true),
    }

    -- specTarget is this instance in the TemplateData path, so the spec params
    -- still register, and the variant instance in the main one, so they store to
    -- the variant table. Variant_Name is left unwritten, so the base row is NULL
    -- there and §5.2's `Variant_Name IS NOT NULL` skips it.
    if specTarget ~= infobox then
        common.storeParentProduct(specTarget)
        specItems(specTarget, true)
    end

    if variantCount == nil or variantCount == 0 then
        local specs = specItems(infobox, false)
        if variantCount == nil then
            table.insert(specs, infobox:renderItem({ label = 'Variants',
                data = 'Variant details appear once the page is saved.',
                storeCargo = false, colspan = 3 }))
        end
        table.insert(sections, infobox:renderSection({
            title   = 'Specifications<span id="units-dummy2"></span>',
            content = specs,
            col     = 3,
        }, true))
    end

    return topContent, sections
end

function methodtable.getInfobox(self)
    local frame     = self.currentFrame
    local infobox   = common.makeProduct(frame, CLASS, true, DESCRIPTION)
    local variantIb = common.makeVariant(frame, CLASS, true, DESCRIPTION)

    local titles = common.pageTitles()

    local topContent, sections = populate(infobox, variantIb, self.variantCount, titles)

    -- Stored, never displayed: the output is discarded, but renderInfobox is
    -- what flushes the row.
    variantIb:renderInfobox()

    table.insert(sections, common.unitsSection(infobox, CLASS, titles))

    local contentColumn = infobox:renderColumn({
        content = { topContent, infobox:renderColumn({ content = sections }) },
    })
    return infobox:renderInfobox({
        contentColumn, common.mapColumn(infobox, frame, CLASS, titles),
    })
end

function methodtable.setCategories(self)
    if mw.title.getCurrentTitle().namespace ~= 0 then return end
    local cats = self.categories
    table.insert(cats, '[[Category:Products by name]]')
    table.insert(cats, '[[Category:Water slide products]]')

    common.statusCategories(cats, self.frameArgs['status'])
    common.flagLeftoverBaseSpec(cats, self.frameArgs, self.variantCount, SPEC_PARAMS)
end

function methodtable.setShortDescription(self)
    self.currentFrame:callParserFunction('SHORTDESC', SUBTITLE)
end

function methodtable.setFrame(self, frame)
    self.currentFrame = frame
    self.frameArgs    = require('Module:Arguments').getArgs(frame)
end

function Slide.new(self)
    local instance = { categories = {} }
    setmetatable(instance, metatable)
    return instance
end

function Slide.main(frame)
    local instance = Slide:new()
    instance:setFrame(frame)
    instance.variantCount = common.namedVariantCount(CLASS)
    instance:setShortDescription()
    local html = instance:getInfobox()
    instance:setCategories()
    return html .. table.concat(instance.categories)
end

function Slide.templatedata(frame)
    local instance = Slide:new()
    instance:setFrame(frame)
    local infobox = common.makeProduct(frame, CLASS, false, DESCRIPTION)
    populate(infobox, infobox, nil)
    return frame:extensionTag({ name = 'templatedata', content = infobox:templatedata() })
end

return Slide
