--[[
    Module:Infobox/product/common — shared surface of the three product infoboxes
    (§3.1 of the project 2 design). Class is structural: each class module passes
    its key and gets the right tables back.
]]

require('strict')

local Common     = {}
local maps       = require('Module:Maps')
local schema     = require('Module:ProductSchema')
local cargoUtils = require('Module:CargoUtils')
local cargo      = mw.ext.cargo

-- Which table belongs to which class lives in Module:ProductSchema, so the
-- modules that need it without needing an infobox -- Module:ProductImage,
-- Module:AttractionsByProduct -- can read it without requiring this one.
local CLASSES = schema.CLASSES

Common.STATUS_VALUES = { 'in production', 'discontinued', 'cancelled' }

--- Every title that reaches this product page -- itself plus the redirects
--- pointing at it.
---
--- A page move does not rewrite the articles that cite the page: an attraction
--- built to a since-renamed product still names the old title in its Product
--- field, so under the new title alone the unit counts read zero, the map comes
--- back empty and there is no installation photo to borrow. One Cargo read, so
--- the three of them share the answer.
function Common.pageTitles()
    return cargoUtils.findAllTitlesForPage(mw.title.getCurrentTitle().text)
end

function Common.makeProduct(frame, class, withCargo, description)
    local box = require('Module:Infobox/typed'):new({
        frame       = frame,
        description = description,
        cargo       = withCargo and { table = CLASSES[class].product } or nil,
    })
    -- The synthesised base-variant row (§4.3) is written from THIS template but
    -- declared by the variant template, so without an attach Cargo's Recreate
    -- data never walks product pages for the variant table — and the 558 of 911
    -- products with no explicit variant block would lose their only row.
    -- It goes on the product instance because makeVariant's output is discarded
    -- (§10.7); an attach emitted there would be discarded with it.
    if withCargo then box:attachTable(CLASSES[class].variant) end
    return box
end

--- The synthesised base-variant row (§4.3). The variant template declares this
--- table, so this instance must not.
function Common.makeVariant(frame, class, withCargo, description)
    return require('Module:Infobox/typed'):new({
        frame       = frame,
        description = description,
        cargo       = withCargo
            and { table = CLASSES[class].variant, noDeclare = true } or nil,
    })
end

--- Derived on every variant row, base or named (§6.3).
function Common.storeParentProduct(infobox)
    infobox:storeField({ cargoField = 'Parent_Product', cargoType = 'Page',
        value = mw.title.getCurrentTitle().prefixedText })
end

function Common.storeMetadata(infobox)
    local tdV = require('Module:Infobox/values')
    infobox:storeField({ param = 'units', cargoField = 'Units', label = 'Units',
        description     = 'Unit system: "imperial" for US, "metric" elsewhere.',
        suggested       = true,
        suggestedvalues = tdV.units,
        strictValues    = true,
        default         = 'metric' })
end

--- A photo of one of the product's own installations, for a product page that
--- sets no |image= of its own. Module:ProductImage picks which installation, and
--- the manufacturer card grid asks it the same question, so the two surfaces
--- agree. Display-only: renderImage stores the manual value, not this one.
---
--- A function, so a product with its own image pays for no query at all. Article
--- namespace only — a documentation or sandbox page is not a product, and asking
--- would cost two Cargo reads to learn so.
local function borrowFromInstallation(class, titles)
    return function()
        if mw.title.getCurrentTitle().namespace ~= 0 then return nil end
        local ok, productImage = pcall(require, 'Module:ProductImage')
        if not ok then return nil end
        local got, found = pcall(productImage.forProducts,
            { titles = titles, tables = { CLASSES[class].attraction } })
        if not got or found == nil then return nil end
        -- The page's own title first, so a renamed product borrows from the
        -- installations already citing the new name and falls back to the ones
        -- still citing an old one, rather than picking by row order.
        local entry = found[mw.title.getCurrentTitle().text]
        if entry == nil then
            for _, title in ipairs(titles) do
                if found[title] ~= nil then entry = found[title] break end
            end
        end
        if entry == nil then return nil end
        return entry.file, productImage.caption(entry)
    end
end

--- The three §3.1 image slots, as a list of handles for the top of the content
--- column. Each drains its own caption and payload entries, so the caller places
--- these rather than relying on `entries` — the product infoboxes pass explicit
--- content to renderInfobox, which clears them.
--- `titles` is every title that reaches this product page. Absent (the
--- templatedata pass, which renders outside the article namespace), the image
--- slot simply borrows nothing.
function Common.renderImages(infobox, class, titles)
    return {
        infobox:renderImage({
            param               = 'image',
            cargoField          = 'Image',
            description         = 'Image of the product. Filename only, no File: prefix.'
                .. ' Left empty, the infobox borrows a photo from one of the'
                .. " product's installations.",
            caption_param       = 'caption',
            caption_label       = 'Image caption',
            caption_description = 'Caption displayed under the image.',
            suggested           = true,
            caption_suggested   = true,
            fallback            = class and titles
                and borrowFromInstallation(class, titles) or nil,
        }),
        infobox:renderImage({
            param = 'image2', cargoField = 'Image2', label = 'Image 2',
            description = 'Additional image. Filename only, no File: prefix.' }),
        infobox:renderImage({
            param = 'image3', cargoField = 'Image3', label = 'Image 3',
            description = 'Third image. Filename only, no File: prefix.' }),
    }
end

--- Name_sortKey is derived by renderHeader. `status` is not a header pill here —
--- it is a Details row, as on the water slide attraction (Common.identityItems).
function Common.renderHeader(infobox, subtitle, example)
    local html = infobox:renderHeader({
        param       = 'name',
        description = 'Name of the product as it appears in the page title.',
        example     = example,
        required    = true,
        subtitle    = subtitle,
    })
    infobox:renderLogo({ param = 'logo',
        description = 'Manufacturer logo. Filename only, no File: prefix.' })
    return html
end

--- §3.1 identity and provenance, in display order.
function Common.identityItems(infobox)
    return {
        infobox:renderStatus({
            param           = 'status',
            description     = 'Current status of the product range.',
            required        = true,
            suggested       = true,
            suggestedvalues = Common.STATUS_VALUES,
            strictValues    = true,
        }),
        infobox:renderItem({ param = 'manufacturer', label = 'Manufacturer',
            cargoField = 'Manufacturer', suggested = true,
            description = 'Company which manufactures the product. Include a wikilink.' }),
        infobox:renderItem({ param = 'designer', label = 'Designer',
            cargoField = 'Designer',
            description = 'Engineers and designers involved in the product.' }),
        infobox:renderDate({ param = 'introduced', label = 'Introduced',
            cargoField = 'Introduced', suggested = true,
            description = 'First appearance of the product range.' }),
        infobox:renderDate({ param = 'discontinued', label = 'Discontinued',
            cargoField = 'Discontinued',
            description = 'Date the product stopped being offered.' }),
    }
end

--- §4.1 spec params shared by all three classes. `storeCargo = false` gives the
--- display-only copy rendered in the product infobox when there are no variants.
function Common.sharedSpecItems(infobox, storeCargo)
    return {
        infobox:renderInteger({ param = 'riders/hour', label = 'Riders per hour',
            cargoField = 'Riders_Hour', storeCargo = storeCargo,
            description = 'Number of riders per hour.', suggested = true }),
        infobox:renderItem({ param = 'capacity', label = 'Capacity',
            cargoField = 'Capacity', storeCargo = storeCargo, suggested = true,
            description = 'Guests per ride cycle.' }),
        infobox:renderLength({ param = 'height', label = 'Height',
            cargoField = 'Height', storeCargo = storeCargo,
            metric = true, suggested = true,
            description = 'Maximum height from ground level in feet (US) or metres.' }),
        infobox:renderDimensions({
            param1 = 'dimension1', param2 = 'dimension2',
            label  = 'Area',
            label1 = 'Length of plot', label2 = 'Breadth of plot',
            description1 = 'Length of the plot in feet (US) or metres.',
            description2 = 'Breadth of the plot in feet (US) or metres.',
            suggested1 = true, suggested2 = true,
            field1 = 'Dimension1', field2 = 'Dimension2',
            storeCargo = storeCargo }),
        infobox:renderItem({ param = 'duration', label = 'Duration',
            cargoField = 'Duration', storeCargo = storeCargo,
            class = 'infobox__item--numeric', suggested = true,
            description = 'Ride duration (e.g. 2:30).' }),
        infobox:renderItem({ param = 'cost', label = 'Cost',
            cargoField = 'Cost', storeCargo = storeCargo, suggested = true }),
        infobox:renderItem({ param = 'power', label = 'Power',
            cargoField = 'Power', storeCargo = storeCargo,
            description = 'Electrical supply the product requires.' }),
    }
end

--- The §4.1 base spec params, for the leftover check. Class modules add their own.
Common.SHARED_SPEC_PARAMS = {
    'riders/hour', 'capacity', 'height', 'dimension1', 'dimension2',
    'duration', 'cost', 'power',
}

function Common.statusCategories(cats, status)
    if status == nil then return end
    local lc = mw.language.getContentLanguage():lc(status)
    if lc == 'in production' then
        table.insert(cats, '[[Category:Products in production]]')
    elseif lc == 'discontinued' then
        table.insert(cats, '[[Category:Discontinued products]]')
    end
end

--- §4.3: a base spec left behind on a product that now has named variants. It is
--- still stored; this only flags it for a human.
function Common.flagLeftoverBaseSpec(cats, frameArgs, variantCount, extraParams)
    if (variantCount or 0) == 0 then return end
    for _, list in ipairs({ Common.SHARED_SPEC_PARAMS, extraParams or {} }) do
        for _, param in ipairs(list) do
            if frameArgs[param] ~= nil then
                table.insert(cats,
                    '[[Category:Product infoboxes with a base spec and named variants]]')
                return
            end
        end
    end
end

--- Named variants declared on this page. nil on an unsaved page, where the read
--- back has no _pageID to match (Module:Navplate/Park does the same).
--- The nameless base row is excluded — it is not a configuration an editor chose.
function Common.namedVariantCount(class)
    local id = mw.title.getCurrentTitle().id
    if id == 0 then return nil end
    local result = cargo.query(CLASSES[class].variant, 'COUNT(*)=N', {
        where = '_pageID = ' .. id .. ' AND Variant_Name IS NOT NULL',
    })
    return tonumber(result[1] and result[1].N) or 0
end

--- Installation counts, from Module:Counts over a product scope: one query for
--- all three figures. The scope matches the whole link target -- a prefix match
--- makes "Volare" collect the attractions citing "Volare II" -- over every title
--- in `titles`, so an attraction built to a since-renamed product still counts.
---
--- The bundling is this infobox's question, not Module:Status's lifecycle
--- groups: a unit "under construction" includes one only planned, and "closed"
--- includes one standing but not operating (DR-004 §11). Public so the variant
--- table splits each variant's units the same way.
Common.UNIT_BUCKETS = {
    { label = 'Operational',        statuses = { 'operating' } },
    { label = 'Under construction', statuses = { 'under construction', 'planned' } },
    { label = 'Closed',             statuses = { 'in storage', 'unknown', 'defunct', 'standing but not operating' } },
}

function Common.unitsSection(infobox, class, titles)
    local page  = mw.title.getCurrentTitle().text
    local Counts = require('Module:Counts')
    local scope = require('Module:Scope').new({ product = page }):withTitles(page, titles)
    local row   = Counts.forScope(scope, { tables = { CLASSES[class].attraction } })[1]
        or { byStatus = {} }

    local items = {}
    for _, bucket in ipairs(Common.UNIT_BUCKETS) do
        local n = Counts.sum(row, bucket.statuses)
        table.insert(items, infobox:renderItem({ label = bucket.label, storeCargo = false,
            data = n > 0 and mw.language.getContentLanguage():formatNum(n) or nil }))
    end
    return infobox:renderSection({
        title   = 'Units on Coasterpedia',
        content = items,
        col = 3,
    }, true)
end

--- Every installation of this product, on Gadget:AtlasMap's infobox map.
---
--- The three status-coloured layers are two layers now, and neither picks a
--- pin: renderData returns each point's own status and the gadget lets the
--- reader filter on it, which also stops the map spending the reserved
--- lifecycle colours on something that is not a lifecycle. What remains is the
--- two SOURCES of points -- the attraction table, and the past locations of the
--- rows in it -- which is what a layer means here now.
---
--- The old spec's status lists were also not exhaustive: a planned or unknown
--- installation matched neither, so it was silently off the map. One unfiltered
--- layer carries them.
---
--- renderData returns '' for a product with nothing mapped, and renderMap and
--- renderColumn both skip empty content, so such a page loses the map panel
--- outright rather than showing an empty grey box.
---
--- parkFallback places the installations that have no coordinate at their
--- park's, flagged so the tooltip says so. A product is a scope where that is
--- the right trade: the map answers "where has this been built", which a park
--- centre answers, rather than "where exactly does this ride stand".
function Common.mapColumn(infobox, frame, class, titles)
    local attraction = CLASSES[class].attraction
    local tables = { { name = attraction } }
    return infobox:renderColumn({
        narrow  = true,
        content = infobox:renderMap({
            content = maps.renderData(frame, {
                -- `list` for water slides only: their Product is a Cargo list
                -- field (§10.4) and takes HOLDS, where the other two take LIKE.
                match  = { { columns = { 'Product' }, values = titles,
                             list = schema.productIsList(attraction) } },
                -- An installation with no coordinate of its own is drawn at
                -- its park. An indoor coaster has no point to record -- it is
                -- inside a building -- and without this every one of them was
                -- off the product's map, which for an indoor product read as
                -- "this has never been built".
                parkFallback = true,
                layers = {
                    { tables = tables },
                    -- The stint's own Product is never set -- a past location
                    -- records where a thing stood, not what it is -- so the
                    -- match stays on the BASE table (no matchStint), which is
                    -- where Product lives.
                    { tables = tables, pastLocation = true },
                },
            }),
        }),
    })
end

return Common
