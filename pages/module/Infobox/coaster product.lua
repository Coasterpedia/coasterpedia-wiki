--[[
    Module:Infobox/coaster product — {{Infobox coaster product}}.

    Declares Roller_Coaster_Products and writes one synthesised base-variant row
    into Roller_Coaster_Product_Variants (§4.3). Class is structural: powered and
    alpine coaster products live here under `class`, mirroring Roller_Coasters.

    The base spec renders in this infobox only while the page declares no named
    variants; from the first one, the comparison table is the only spec surface
    (§5.1). It is stored either way.
]]

require('strict')

local Coaster = {}
local common     = require('Module:Infobox/product/common')
local values     = require('Module:Infobox/values')

local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local CLASS = 'coaster'

local DESCRIPTION =
    'An infobox for roller coaster, powered coaster and alpine coaster product articles.'

local CLASS_VALUES = { 'roller', 'powered', 'alpine' }

local SUBTITLES = {
    roller  = 'Roller coaster product',
    powered = 'Powered coaster product',
    alpine  = 'Alpine coaster product',
}

local MATERIALS = { 'Steel', 'Wooden' }


local SPEC_PARAMS = {
    'riders/train', 'track_length', 'length', 'speed', 'drop', 'track_inversions',
    'inversions', 'rider_inversions', 'angle', 'bank_angle', 'g-force',
}

local RESTRAINT_VALUES = values.restraints

--- Base spec params live on whichever instance is passed: the variant instance
--- (which stores them) or the product instance (display copy, storeCargo=false).
local function specItems(infobox, storeCargo)
    local items = common.sharedSpecItems(infobox, storeCargo)
    local extra = {
        infobox:renderInteger({ param = 'riders/train', label = 'Riders per train',
            cargoField = 'Riders_Train', storeCargo = storeCargo,
            description = 'Number of guests per train.', suggested = true }),
        infobox:renderLength({ param = 'track_length', label = 'Track length',
            cargoField = 'Track_Length', storeCargo = storeCargo,
            aliases = { 'length' }, metric = true, suggested = true,
            description = 'Length of track in feet (US) or metres.' }),
        infobox:renderSpeed({ param = 'speed', label = 'Speed',
            cargoField = 'Speed', storeCargo = storeCargo,
            metric = true, suggested = true,
            description = 'Top speed in mph (US) or km/h.' }),
        infobox:renderLength({ param = 'drop', label = 'Tallest drop',
            cargoField = 'Drop_Height', storeCargo = storeCargo, metric = true,
            description = 'Height of the tallest drop in feet (US) or metres.' }),
        infobox:renderInteger({ param = 'track_inversions', label = 'Track inversions',
            cargoField = 'Track_Inversions', storeCargo = storeCargo,
            aliases = { 'inversions' }, allowZero = true, suggested = true,
            description = 'Number of track inversions (loops, corkscrews, etc.).' }),
        infobox:renderInteger({ param = 'rider_inversions', label = 'Rider inversions',
            cargoField = 'Rider_Inversions', storeCargo = storeCargo, allowZero = true,
            description = 'Number of inversions a rider experiences, when it differs.' }),
        infobox:renderFloat({ param = 'angle', label = 'Steepest drop',
            cargoField = 'Angle', storeCargo = storeCargo, unit = '°',
            description = 'Angle of the steepest descent in degrees.' }),
        infobox:renderFloat({ param = 'bank_angle', label = 'Bank angle',
            cargoField = 'Bank_Angle', storeCargo = storeCargo, unit = '°',
            description = 'Maximum bank angle in degrees.' }),
        infobox:renderFloat({ param = 'g-force', label = 'G-force',
            cargoField = 'GForce', storeCargo = storeCargo, unit = " ''g''",
            description = 'G-force rating of the coaster.' }),
    }
    for _, item in ipairs(extra) do table.insert(items, item) end
    return items
end

--- §3.2. Capability lists render as pills; `class` is stored but not shown as a
--- row, since it is already the subtitle.
local function productItems(infobox)
    return {
        infobox:renderCategories({ label = 'Track material', paramBase = 'track_material',
            count = 2, cargoField = 'Track_Material',
            suggestedvalues = MATERIALS, strictValues = true, suggested = true,
            description = 'Material the track is built from.' }),
        infobox:renderCategories({ label = 'Support material', paramBase = 'support_material',
            count = 2, cargoField = 'Support_Material',
            suggestedvalues = MATERIALS, strictValues = true,
            description = 'Material the supports are built from. A hybrid coaster is'
                .. ' steel track on wooden supports.' }),
        infobox:renderCategories({ label = 'Type', paramBase = 'type', count = 6,
            cargoField = 'Type', suggested = true,
            linkValues = true,
            description = 'Coaster types this product is offered as.' }),
        infobox:renderCategories({ label = 'Propulsion', paramBase = 'lift/launch',
            count = 3, cargoField = 'Lift_Launch', suggested = true,
            description = 'Propulsion methods offered: chain lift, launch system,'
                .. ' or similar.' }),
        -- param+value combined: param for TemplateData and Cargo, value for the
        -- wikilinked display. An unmapped layout falls back to the raw value.
        infobox:renderItem({ param = 'layout', label = 'Layout',
            value = values.layoutLinks[infobox:getParam('layout')],
            cargoField = 'Layout', suggestedvalues = values.layoutValues,
            description = 'Track layout, if the product follows a named pattern.' }),
        infobox:renderCategories({ label = 'Restraints', paramBase = 'restraints',
            count = 3, cargoField = 'Restraints',
            suggestedvalues = RESTRAINT_VALUES, strictValues = true, suggested = true,
            description = 'Restraint systems offered.' }),
    }
end

local function populate(infobox, specTarget, variantCount, titles)
    common.storeMetadata(infobox)

    infobox:storeField({ param = 'class', cargoField = 'Class', label = 'Class',
        description = 'Coaster class: "roller", "powered", or "alpine".',
        suggested = true, suggestedvalues = CLASS_VALUES,
        strictValues = true, default = 'roller' })

    local class = infobox:getParam('class') or 'roller'
    -- Images, then the header: renderImage and renderHeader each return a
    -- handle, and the explicit-content renderInfobox below resolves them in
    -- place rather than from `entries`.
    local topContent = {
        common.renderImages(infobox, CLASS, titles),
        common.renderHeader(infobox, SUBTITLES[class] or 'Product', 'Boomerang'),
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

    -- The spec params must register on `infobox` for TemplateData even when the
    -- section is not shown, so specTarget is this instance in the TemplateData
    -- path and the variant instance in the main one.
    -- Variant_Name is left unwritten, so the base row is NULL there and §5.2's
    -- `Variant_Name IS NOT NULL` skips it.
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
    table.insert(cats, '[[Category:Roller coaster products]]')

    common.statusCategories(cats, self.frameArgs['status'])
    common.flagLeftoverBaseSpec(cats, self.frameArgs, self.variantCount, SPEC_PARAMS)
end

function methodtable.setShortDescription(self)
    self.currentFrame:callParserFunction('SHORTDESC',
        SUBTITLES[self.frameArgs['class'] or 'roller'] or 'Product')
end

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
    instance.variantCount = common.namedVariantCount(CLASS)
    instance:setShortDescription()
    local html = instance:getInfobox()
    instance:setCategories()
    return html .. table.concat(instance.categories)
end

function Coaster.templatedata(frame)
    local instance = Coaster:new()
    instance:setFrame(frame)
    local infobox = common.makeProduct(frame, CLASS, false, DESCRIPTION)
    populate(infobox, infobox, nil)
    return frame:extensionTag({ name = 'templatedata', content = infobox:templatedata() })
end

return Coaster
