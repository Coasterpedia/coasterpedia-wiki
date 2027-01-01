require('strict')

local Manufacturer = {}
local maps       = require('Module:Maps')
local schema     = require('Module:ProductSchema')
local cargoUtils = require('Module:CargoUtils')
local cargo      = mw.ext.cargo

local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local DESCRIPTION = 'An infobox for adding information on attraction manufacturer articles.'

local function makeInfobox(frame, withCargo)
    return require('Module:Infobox/typed'):new({
        frame              = frame,
        displayPlaceholder = false,
        description        = DESCRIPTION,
        cargo              = withCargo and { table = 'Manufacturers' } or nil,
    })
end

local function buildLocationSubtitle(headquarters, country)
    if country == nil then return headquarters end
    if headquarters == nil then return nil end
    local location = headquarters:gsub(', ' .. cargoUtils.escapePattern(country), '')
    return location .. ', [[' .. country .. ']]'
end

--- One section per product class, in the order Module:ProductsByManufacturer
--- renders its card grid further down the page. `browser` is the page hosting
--- that class's {{AttractionBrowser}}.
local PRODUCT_SECTIONS = {
    { class = 'coaster',     title = 'Coaster products on Coasterpedia',
      browser = 'Coasters' },
    { class = 'ride',        title = 'Ride products on Coasterpedia',
      browser = 'Rides' },
    { class = 'water slide', title = 'Water slide products on Coasterpedia',
      browser = 'Water slides' },
}

--- The attraction browser, opened on this manufacturer -- the same trick
--- Module:Infobox/park company plays with its property counts. `manufacturer`
--- is the browser's own arg key, and its list clause matches a bare value, a
--- `[[title]]` and either piped form, so it can only ever be a superset of what
--- the figure counted: the link never lands on fewer attractions than it
--- promises.
---
--- The query is spelled out rather than handed to mw.uri.new: one key repeated
--- is how the browser reads several values for one filter, and a query table
--- cannot say that.
local function browserLink(page, titles, label)
    local query = {}
    for _, title in ipairs(titles) do
        table.insert(query, 'manufacturer=' .. mw.uri.encode(title, 'QUERY'))
    end
    local url = 'https://coasterpedia.net/wiki/' .. mw.uri.encode(page, 'WIKI')
        .. '?' .. table.concat(query, '&')
    return '<span class="plainlinks">[' .. url .. ' ' .. label .. ']</span>'
end

--- Products of one class crediting this manufacturer, counted by status. The
--- match is per-wikilink rather than an equality test, because Manufacturer is
--- a wikitext string that may name several companies -- the same rule
--- Module:ProductsByManufacturer matches on, so the two surfaces cannot
--- disagree. Status is lowercased and summed rather than trusted as a group
--- key: it is a free string, and "In production" is the same answer as
--- "in production".
---
--- @return table<string, number>  lowercased status -> count
local function productCounts(class, titles)
    local clause = cargoUtils.buildWikilinkMatchClause('Manufacturer', titles)
    if clause == nil then return {} end
    local rows = cargo.query(schema.CLASSES[class].product,
        'Status=S,COUNT(DISTINCT _pageID)=N', {
            where   = clause .. ' AND _pageNamespace = 0',
            groupBy = 'Status',
            limit   = 100,
        })
    local lang, counts = mw.language.getContentLanguage(), {}
    for _, row in ipairs(rows) do
        local status = lang:lc(row.S or '')
        counts[status] = (counts[status] or 0) + (tonumber(row.N) or 0)
    end
    return counts
end

--- Attractions crediting this manufacturer, whatever they were built to. Not
--- the sum of the product cards further down the page: an attraction that names
--- no product still counts here, so this is the population the infobox map
--- plots (bar the handful the map picks up through Builder and Designer -- one
--- coaster in 365 for Vekoma). Manufacturer is a wikitext string that may name
--- several companies, so the match is per-wikilink, as on the product side.
local function installationCount(class, titles)
    local clause = cargoUtils.buildWikilinkMatchClause('Manufacturer', titles)
    if clause == nil then return nil end
    local rows = cargo.query(schema.CLASSES[class].attraction,
        'COUNT(DISTINCT _pageID)=N', {
            where = clause .. ' AND _pageNamespace = 0',
        })
    return tonumber(rows[1] and rows[1].N) or 0
end

--- nil for zero, so an absent count renders no row at all rather than a "0" --
--- the rule the product infobox uses for its installation counts.
local function formatCount(n)
    if n == nil or n == 0 then return nil end
    return mw.language.getContentLanguage():formatNum(n)
end

--- A class this manufacturer has nothing in renders nothing: all three items
--- come back empty and an empty section is dropped. Statuses outside the two
--- are deliberately not counted -- `cancelled` is a product that was never
--- built.
local function renderProductSection(infobox, section, titles)
    local counts = productCounts(section.class, titles)
    local installations = formatCount(installationCount(section.class, titles))
    if installations ~= nil then
        installations = browserLink(section.browser, titles, installations)
    end
    infobox:renderSection({
        title   = section.title,
        content = {
            infobox:renderItem({ label = 'In production', storeCargo = false,
                data = formatCount(counts['in production']) }),
            infobox:renderItem({ label = 'Discontinued', storeCargo = false,
                data = formatCount(counts['discontinued']) }),
            infobox:renderItem({ label = 'Installations', storeCargo = false,
                data = installations }),
        },
        col = 3,
    })
end

-- ============================================================
-- populateInfobox
-- ============================================================

function methodtable.populateInfobox(self, infobox)
    -- ── Images ─────────────────────────────────────────────────────────────
    infobox:renderImage({
        param               = 'image',
        caption_param       = 'caption',
        cargoField          = 'Image',
        caption_label       = 'Image caption',
        description         = 'Image of the manufacturer. Filename only, no File: prefix.',
        caption_description = 'Caption displayed under the image.',
        suggested           = true,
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
    local country       = infobox:getParam('country')
    local headquarters   = infobox:getParam('headquarters')
    local locationSubtitle = buildLocationSubtitle(headquarters, country)
    local badge
    if country ~= nil then
        badge = '[[File:' .. country .. '.svg|link=' .. country .. '|alt=' .. country .. '|45px]]'
    end

    infobox:renderHeader({
        param       = 'name',
        description = 'Name of the manufacturer.',
        required    = true,
        subtitle    = locationSubtitle,
        badge       = badge
    })

    infobox:renderLogo({ param='logo',
        description='Company logo. Filename only, no File: prefix.' })

    -- headquarters: combined param+value — raw param stored to Cargo,
    -- reworked wikilinked string already consumed above for the subtitle.
    -- Storing here separately (not displayed as a row — it's in the header).
    infobox:storeField({ param='headquarters', cargoField='Headquarters',
        label='Headquarters',
        description='City/area where the manufacturer is headquartered. '
            .. 'Combined with |country= to build the header subtitle.' })
    -- The same list the attraction and park infoboxes offer: the flag badge
    -- is keyed off this value, so a free-typed variant silently loses it.
    infobox:storeField({ param='country', cargoField='Country',
        label='Country',
        suggestedvalues=require('Module:Infobox/values').country,
        description='Country where the manufacturer is headquartered. '
            .. 'Drives the header flag badge.' })

    -- ── Details section ───────────────────────────────────────────────────
    infobox:renderSection({
        autoColumns = true,
        content = {
        	infobox:renderStatus({
                param           = 'status',
                required        = true,
                description     = 'Current status of the manufacturer.',
                suggested       = true,
                suggestedvalues = { 'active', 'defunct', 'unknown' },
                strictValues    = true,
            }),
            infobox:renderDate({ param='founded', cargoField='Founded',
                description='Date the company was founded.', suggested=true }),
            infobox:renderItem({ param='operated', label='In business',
                cargoField='Operated',
                description='Period the company was in business, if different '
                    .. 'from a single founding date (e.g. a date range).' }),
            infobox:renderItem({ param='predecessor', cargoField='Predecessor',
                description='Company this manufacturer succeeded.' }),
            infobox:renderItem({ param='successor', cargoField='Successor',
                description='Company that succeeded this manufacturer.' }),
            infobox:renderItem({ param='people', label='Key people',
                cargoField='Key_People',
                description='Notable people associated with the company.',
                colspan=2 }),
            infobox:renderItem({ param='website', cargoField='Website',
                description='Official website. Use an external link: '
                    .. '[https://example.com example.com].',
                colspan=2 }),
        },
    })

    -- ── Products ────────────────────────────────────────────────────────────
    -- Redirects to this manufacturer count as citing it: a company that has
    -- been renamed or absorbed leaves products behind under the old link.
    local titles = cargoUtils.findAllTitlesForPage(mw.title.getCurrentTitle().text)
    for _, section in ipairs(PRODUCT_SECTIONS) do
        renderProductSection(infobox, section, titles)
    end

    -- ── Map ─────────────────────────────────────────────────────────────────
    -- The four status-coloured layers are one layer now: renderData returns
    -- each point's own status and Gadget:AtlasMap's infobox map lets the reader
    -- filter on it, which also drops the three pins that were spending the
    -- reserved lifecycle colours on a map where colour reads as type.
    local mapTables = {
        { name = 'Roller_Coasters' }, { name = 'Rides' }, { name = 'Water_Slides' },
    }
    infobox:renderMap({
        content = maps.renderData(self.currentFrame, {
            -- The same title set the counts used: a renamed manufacturer is
            -- credited under the old link on every attraction it built, and
            -- matched on the current title alone the map comes back empty.
            match = { { columns = { 'Manufacturer', 'Builder', 'Designer' }, values = titles } },
            layers = {
                { tables = mapTables },
                { tables = mapTables, pastLocation = true },
            },
        }),
    })
end

-- ============================================================
-- setCategories / setShortDescription / setFrame / new / main / templatedata
-- ============================================================

function methodtable.setCategories(self)
    if mw.title.getCurrentTitle().namespace ~= 0 then return end
    table.insert(self.categories, '[[Category:Manufacturers by name]]')
    local status = self.frameArgs['status']
    if status then
        local lcstatus = mw.language.getContentLanguage():lc(status)
        if lcstatus == 'in business' or lcstatus == 'active' then
            table.insert(self.categories, '[[Category:Active manufacturers]]')
        elseif lcstatus == 'defunct' then
            table.insert(self.categories, '[[Category:Defunct manufacturers]]')
        end
    end
end

function methodtable.setShortDescription(self)
    self.currentFrame:callParserFunction('SHORTDESC', 'Attractions manufacturer')
end

function methodtable.setFrame(self, frame)
    self.currentFrame = frame
    self.frameArgs    = require('Module:Arguments').getArgs(frame)
end

function Manufacturer.new(self)
    local instance = { categories = {} }
    setmetatable(instance, metatable)
    return instance
end

function Manufacturer.main(frame)
    local instance = Manufacturer:new()
    instance:setFrame(frame)
    instance:setShortDescription()
    instance:setCategories()
    local infobox = makeInfobox(frame, true)
    instance:populateInfobox(infobox)
    local html = infobox:renderInfobox()
    return html .. table.concat(instance.categories)
end

function Manufacturer.templatedata(frame)
    local instance = Manufacturer:new()
    instance:setFrame(frame)
    local infobox = makeInfobox(frame, false)
    instance:populateInfobox(infobox)
    return frame:extensionTag({ name = 'templatedata', content = infobox:templatedata() })
end

return Manufacturer
