--[[
    Module:Infobox/product variant — one shared module behind
    {{Infobox coaster product variant}}, {{Infobox ride product variant}} and
    {{Infobox water slide product variant}}.

    A variant is a catalogued configuration of a product, and the specs live here
    rather than on the product (§4.1). Declared on the product page and nowhere
    else: Parent_Product is derived, never a param (§6.3).

    Cards render collapsed under the main infobox, {{Infobox past}}-style. Order
    is meaningless — the comparison table sorts by Group then Variant_Name — so
    there is no counter and no Ordering column.
]]

require('strict')

local Variant = {}
local common  = require('Module:Infobox/product/common')
local schema  = require('Module:ProductSchema')
local cargo   = mw.ext.cargo

local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local DESCRIPTIONS = {
    coaster = 'A configuration of a coaster product, with its own specifications.'
        .. ' Place on the product page, directly after the main infobox.',
    ride = 'A configuration of a ride product, with its own specifications.'
        .. ' Place on the product page, directly after the main infobox.',
    ['water slide'] = 'A configuration of a water slide product, with its own'
        .. ' specifications. Place on the product page, directly after the main infobox.',
}

local ORPHAN_CATEGORY =
    '[[Category:Product variants on a page with no product infobox]]'

-- ── Collapsed-card title ─────────────────────────────────────────────────────

--- The name alone; the comparison table carries the figures.
local function computeTitle(args)
    return args['name'] or 'Base configuration'
end

-- ── Fields ───────────────────────────────────────────────────────────────────

--- §4.1, shared by all three classes.
local function sharedItems(infobox)
    return {
        -- Cargo rejects "Group" — SQL keyword. The param keeps the plain name.
        infobox:renderItem({ param = 'group', label = 'Group',
            cargoField = 'Variant_Group',
            description = 'Optional heading this variant is listed under in the'
                .. ' comparison table.' }),
        infobox:renderDate({ param = 'introduced', label = 'Introduced',
            cargoField = 'Introduced',
            description = 'When this configuration was first offered, if it differs'
                .. ' from the product.' }),
        infobox:renderDate({ param = 'discontinued', label = 'Discontinued',
            cargoField = 'Discontinued',
            description = 'When this configuration stopped being offered, if it'
                .. ' differs from the product.' }),
        infobox:renderInteger({ param = 'riders/hour', label = 'Riders per hour',
            cargoField = 'Riders_Hour', suggested = true,
            description = 'Number of riders per hour.' }),
        infobox:renderItem({ param = 'capacity', label = 'Capacity',
            cargoField = 'Capacity', suggested = true,
            description = 'Guests per ride cycle.' }),
        infobox:renderLength({ param = 'height', label = 'Height',
            cargoField = 'Height', metric = true, suggested = true,
            description = 'Maximum height from ground level in feet (US) or metres.' }),
        infobox:renderDimensions({
            param1 = 'dimension1', param2 = 'dimension2',
            label  = 'Area',
            label1 = 'Length of plot', label2 = 'Breadth of plot',
            description1 = 'Length of the plot in feet (US) or metres.',
            description2 = 'Breadth of the plot in feet (US) or metres.',
            field1 = 'Dimension1', field2 = 'Dimension2' }),
        infobox:renderItem({ param = 'duration', label = 'Duration',
            cargoField = 'Duration', class = 'infobox__item--numeric',
            description = 'Ride duration (e.g. 2:30).' }),
        infobox:renderItem({ param = 'cost', label = 'Cost', cargoField = 'Cost',
            description = 'Cost of this configuration.' }),
        infobox:renderItem({ param = 'power', label = 'Power', cargoField = 'Power',
            description = 'Electrical supply this configuration requires.' }),
    }
end

--- §4.2, per class.
local CLASS_ITEMS = {}

CLASS_ITEMS.coaster = function(infobox)
    return {
        infobox:renderInteger({ param = 'riders/train', label = 'Riders per train',
            cargoField = 'Riders_Train', suggested = true,
            description = 'Number of guests per train.' }),
        infobox:renderLength({ param = 'track_length', label = 'Track length',
            cargoField = 'Track_Length', aliases = { 'length' },
            metric = true, suggested = true,
            description = 'Length of track in feet (US) or metres.' }),
        infobox:renderSpeed({ param = 'speed', label = 'Speed',
            cargoField = 'Speed', metric = true, suggested = true,
            description = 'Top speed in mph (US) or km/h.' }),
        infobox:renderLength({ param = 'drop', label = 'Tallest drop',
            cargoField = 'Drop_Height', metric = true,
            description = 'Height of the tallest drop in feet (US) or metres.' }),
        infobox:renderInteger({ param = 'track_inversions', label = 'Track inversions',
            cargoField = 'Track_Inversions', aliases = { 'inversions' },
            allowZero = true, description = 'Number of track inversions.' }),
        infobox:renderInteger({ param = 'rider_inversions', label = 'Rider inversions',
            cargoField = 'Rider_Inversions', allowZero = true,
            description = 'Number of inversions a rider experiences, when it differs.' }),
        infobox:renderFloat({ param = 'angle', label = 'Steepest drop',
            cargoField = 'Angle', unit = '°',
            description = 'Angle of the steepest descent in degrees.' }),
        infobox:renderFloat({ param = 'bank_angle', label = 'Bank angle',
            cargoField = 'Bank_Angle', unit = '°',
            description = 'Maximum bank angle in degrees.' }),
        infobox:renderFloat({ param = 'g-force', label = 'G-force',
            cargoField = 'GForce', unit = " ''g''",
            description = 'G-force rating of the coaster.' }),
    }
end

CLASS_ITEMS.ride = function(infobox)
    return {
        infobox:renderInteger({ param = 'riders/train', label = 'Riders per train',
            cargoField = 'Riders_Train', suggested = true,
            description = 'Number of guests per train or gondola.' }),
        infobox:renderInteger({ param = 'cabins', label = 'Cabins',
            cargoField = 'Cabins', description = 'Number of cabins.' }),
        infobox:renderLength({ param = 'diameter', label = 'Diameter',
            cargoField = 'Diameter', metric = true, suggested = true,
            description = 'Diameter of the ride in feet (US) or metres.' }),
        -- Tracked rides have one: the Disk'O Coaster variants are 92 m.
        infobox:renderLength({ param = 'track_length', label = 'Track length',
            cargoField = 'Track_Length', aliases = { 'length' }, metric = true,
            description = 'Length of track in feet (US) or metres, if it runs on one.' }),
        infobox:renderSpeed({ param = 'speed', label = 'Speed',
            cargoField = 'Speed', metric = true,
            description = 'Top speed in mph (US) or km/h.' }),
        infobox:renderFloat({ param = 'sweep', label = 'Sweep',
            cargoField = 'Sweep',
            description = 'Length of the arm or boom in feet (US) or metres.' }),
    }
end

CLASS_ITEMS['water slide'] = function(infobox)
    return {
        infobox:renderInteger({ param = 'number_of_slides', label = 'Number of slides',
            cargoField = 'Number_Of_Slides', suggested = true,
            description = 'Number of parallel slides in this configuration.' }),
        -- ProSlide sizes its bowls and funnels by it: a TORNADO 24 is 24 ft across.
        infobox:renderLength({ param = 'diameter', label = 'Diameter',
            cargoField = 'Diameter', metric = true,
            description = 'Diameter of the bowl, funnel or other round feature in feet (US) or metres.' }),
        infobox:renderLength({ param = 'length', label = 'Length',
            cargoField = 'Length', metric = true, suggested = true,
            description = 'Total length of the slide in feet (US) or metres.' }),
        infobox:renderLength({ param = 'drop', label = 'Tallest drop',
            cargoField = 'Drop_Height', metric = true,
            description = 'Height of the tallest drop in feet (US) or metres.' }),
        infobox:renderLength({ param = 'diff_elevation', label = 'Elevation change',
            cargoField = 'Diff_Elevation',
            description = 'Difference between the start and end elevation.' }),
        infobox:renderFloat({ param = 'angle', label = 'Steepest drop',
            cargoField = 'Angle', unit = '°',
            description = 'Angle of the steepest descent in degrees.' }),
        infobox:renderWeight({ param = 'max_weight', label = 'Maximum rider weight',
            cargoField = 'Max_Weight',
            description = 'Maximum rider weight in pounds (US) or kilograms.' }),
        infobox:renderWeight({ param = 'max_weight_per_tube',
            label = 'Maximum weight per tube',
            cargoField = 'Max_Weight_Per_Tube',
            description = 'Maximum combined weight per tube in lb (US) or kg.' }),
        infobox:renderCategories({ label = 'Riders per tube', paramBase = 'riders/tube',
            count = 3, cargoField = 'Riders_Tube', cargoType = 'List (#) of Integer',
            description = 'Rider counts the tube is offered in. One per slot.' }),
    }
end

-- ── Build ────────────────────────────────────────────────────────────────────

local function populate(infobox, class)
    common.storeParentProduct(infobox)

    infobox:storeField({ param = 'units', cargoField = 'Units', label = 'Units',
        description = 'Unit system for this block: "imperial" for US, "metric"'
            .. ' elsewhere. Set it to match the product infobox.',
        suggestedvalues = require('Module:Infobox/values').units,
        strictValues = true, default = 'metric' })

    local items = {
        infobox:renderItem({ param = 'name', label = 'Name',
            cargoField = 'Variant_Name', suggested = true,
            description = 'Name of this configuration. Leave empty only if the'
                .. ' product has a single unnamed configuration.',
            example = "Mega Disk'O (40)" }),
    }
    infobox:renderImage({ param = 'image', cargoField = 'Image',
        description = 'Image of this configuration. Filename only, no File: prefix.' })

    for _, item in ipairs(sharedItems(infobox)) do table.insert(items, item) end
    for _, item in ipairs(CLASS_ITEMS[class](infobox)) do table.insert(items, item) end

    infobox:renderSection({ content = items, col = 1 })
end

--- §6.3. Read back from the previous revision, so a page's first save flags its
--- variants until the next purge.
local function isOrphan(class)
    local id = mw.title.getCurrentTitle().id
    if id == 0 then return false end
    local result = cargo.query(schema.CLASSES[class].product, 'COUNT(*)=N', {
        where = '_pageID = ' .. id,
    })
    return (tonumber(result[1] and result[1].N) or 0) == 0
end

function methodtable.getInfobox(self, class)
    local infobox = require('Module:Infobox/typed'):new({
        frame       = self.currentFrame,
        collapsible = true,
        title       = computeTitle(self.frameArgs),
        description = DESCRIPTIONS[class],
        cargo       = { table = schema.CLASSES[class].variant },
    })
    populate(infobox, class)
    return infobox:renderInfobox()
end

function methodtable.setCategories(self, class)
    if mw.title.getCurrentTitle().namespace ~= 0 then return end
    if isOrphan(class) then table.insert(self.categories, ORPHAN_CATEGORY) end
end

function methodtable.setFrame(self, frame)
    self.currentFrame = frame
    self.frameArgs    = require('Module:Arguments').getArgs(frame)
end

function Variant.new(self)
    local instance = { categories = {} }
    setmetatable(instance, metatable)
    return instance
end

local function entry(class)
    return function(frame)
        local instance = Variant:new()
        instance:setFrame(frame)
        instance:setCategories(class)
        return instance:getInfobox(class) .. table.concat(instance.categories)
    end
end

local function templatedataEntry(class)
    return function(frame)
        local infobox = require('Module:Infobox/typed'):new({
            frame       = frame,
            collapsible = true,
            description = DESCRIPTIONS[class],
        })
        populate(infobox, class)
        return frame:extensionTag({ name = 'templatedata',
            content = infobox:templatedata() })
    end
end

Variant.coaster     = entry('coaster')
Variant.ride        = entry('ride')
Variant.waterslide  = entry('water slide')

Variant.coaster_templatedata    = templatedataEntry('coaster')
Variant.ride_templatedata       = templatedataEntry('ride')
Variant.waterslide_templatedata = templatedataEntry('water slide')

return Variant
