--[[
    Module:Infobox/ride product — {{Infobox ride product}}.

    Declares Ride_Products and writes one synthesised base-variant row into
    Ride_Product_Variants (§4.3).

    `type` is single-valued here, unlike the other two classes: a Frisbee product
    is a Frisbee (§3.3).
]]

require('strict')

local Ride   = {}
local common = require('Module:Infobox/product/common')
local values = require('Module:Infobox/values')
local cargoUtils = require('Module:CargoUtils')

local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local CLASS    = 'ride'
local SUBTITLE = 'Ride product'

local DESCRIPTION = 'An infobox for flat ride and other ride product articles.'

local RESTRAINT_VALUES = values.restraints

local SPEC_PARAMS = { 'riders/train', 'cabins', 'diameter', 'track_length',
    'length', 'speed', 'sweep' }

local function specItems(infobox, storeCargo)
    local items = common.sharedSpecItems(infobox, storeCargo)
    local extra = {
        infobox:renderInteger({ param = 'riders/train', label = 'Riders per train',
            cargoField = 'Riders_Train', storeCargo = storeCargo, suggested = true,
            description = 'Number of guests per train or gondola.' }),
        infobox:renderInteger({ param = 'cabins', label = 'Cabins',
            cargoField = 'Cabins', storeCargo = storeCargo,
            description = 'Number of cabins.' }),
        infobox:renderLength({ param = 'diameter', label = 'Diameter',
            cargoField = 'Diameter', storeCargo = storeCargo,
            metric = true, suggested = true,
            description = 'Diameter of the ride in feet (US) or metres.' }),
        infobox:renderLength({ param = 'track_length', label = 'Track length',
            cargoField = 'Track_Length', storeCargo = storeCargo,
            aliases = { 'length' }, metric = true,
            description = 'Length of track in feet (US) or metres, if it runs on one.' }),
        infobox:renderSpeed({ param = 'speed', label = 'Speed',
            cargoField = 'Speed', storeCargo = storeCargo, metric = true,
            description = 'Top speed in mph (US) or km/h.' }),
        infobox:renderFloat({ param = 'sweep', label = 'Sweep',
            cargoField = 'Sweep', storeCargo = storeCargo,
            description = 'Length of the arm or boom in feet (US) or metres.' }),
    }
    for _, item in ipairs(extra) do table.insert(items, item) end
    return items
end

--- §3.3. One type, one dropdown, no slots — but linked like the attraction's.
local function productItems(infobox)
    local rawType = infobox:getParam('type')
    return {
        infobox:renderItem({ param = 'type', label = 'Type',
            value = cargoUtils.linkValue(rawType),
            cargoField = 'Type', suggested = true,
            description = 'The kind of ride this product is.' }),
        infobox:renderCategories({ label = 'Restraints', paramBase = 'restraints',
            count = 3, cargoField = 'Restraints',
            suggestedvalues = RESTRAINT_VALUES, strictValues = true, suggested = true,
            description = 'Restraint systems offered.' }),
    }
end

local function populate(infobox, specTarget, variantCount, titles)
    common.storeMetadata(infobox)
    -- Images, then the header: renderImage and renderHeader each return a
    -- handle, and the explicit-content renderInfobox below resolves them in
    -- place rather than from `entries`.
    local topContent = {
        common.renderImages(infobox, CLASS, titles),
        common.renderHeader(infobox, SUBTITLE, "Disk'O"),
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

    -- Rides categorise by type: "Frisbee products".
    local rideType = cargoUtils.categoryText(self.frameArgs['type'])
    if rideType then
        table.insert(cats, string.format('[[Category:%s products]]', rideType))
    end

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

function Ride.new(self)
    local instance = { categories = {} }
    setmetatable(instance, metatable)
    return instance
end

function Ride.main(frame)
    local instance = Ride:new()
    instance:setFrame(frame)
    instance.variantCount = common.namedVariantCount(CLASS)
    instance:setShortDescription()
    local html = instance:getInfobox()
    instance:setCategories()
    return html .. table.concat(instance.categories)
end

function Ride.templatedata(frame)
    local instance = Ride:new()
    instance:setFrame(frame)
    local infobox = common.makeProduct(frame, CLASS, false, DESCRIPTION)
    populate(infobox, infobox, nil)
    return frame:extensionTag({ name = 'templatedata', content = infobox:templatedata() })
end

return Ride
