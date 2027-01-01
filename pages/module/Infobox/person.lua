require('strict')

local Person = {}
local maps       = require('Module:Maps')
local cargoUtils = require('Module:CargoUtils')

local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local DESCRIPTION = 'An infobox for adding information on notable people '
    .. 'associated with the attractions industry.'

local function makeInfobox(frame, withCargo)
    return require('Module:Infobox/typed'):new({
        frame              = frame,
        displayPlaceholder = false,
        description        = DESCRIPTION,
        cargo              = withCargo and { table = 'People' } or nil,
    })
end

local function buildLocationSubtitle(location, state, country)
    if state ~= nil and location ~= nil then
        location = location:gsub(', ' .. cargoUtils.escapePattern(state), '')
        location = location .. ', ' .. require('Module:Country handler').stateLink(state)
    end
    if country ~= nil then
        if location ~= nil then
            location = location:gsub(', ' .. cargoUtils.escapePattern(country), '')
            location = location .. ', [[' .. country .. ']]'
        end
    end
    return location
end

-- ============================================================
-- populateInfobox
-- ============================================================

function methodtable.populateInfobox(self, infobox)
    local tdV = require('Module:Infobox/values')

    -- ── Images ─────────────────────────────────────────────────────────────
    infobox:renderImage({
        param               = 'image',
        caption_param       = 'caption',
        cargoField          = 'Image',
        caption_label       = 'Image caption',
        description         = 'Image of the person. Filename only, no File: prefix.',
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
    local location = infobox:getParam('location')
    local state     = infobox:getParam('state')
    local country   = infobox:getParam('country')
    local locationSubtitle = buildLocationSubtitle(location, state, country)
    local badge
    if country ~= nil then
        badge = '[[File:' .. country .. '.svg|link=' .. country .. '|alt=' .. country .. '|45px]]'
    end

    infobox:renderHeader({
        param          = 'name',
        description    = 'Full name of the person.',
        required       = true,
        subtitle       = locationSubtitle,
        badge          = badge,
        location_param = 'location',
        state_param    = 'state',
        country_param  = 'country',
    })

    infobox:renderLogo({ param='logo',
        description='Personal or company logo associated with this person. '
            .. 'Filename only, no File: prefix.' })

    -- ── Details section ───────────────────────────────────────────────────
    infobox:renderSection({
        col     = 2,
        content = {
            infobox:renderItem({ param='nationality', cargoField='Nationality',
                description='Nationality of the person (e.g. "American").' }),
            infobox:renderItem({ param='company', cargoField='Company',
                description='Company the person is associated with. Include a wikilink.' }),
            infobox:renderDate({ param='born', cargoField='Born',
                description='Date of birth.', suggested=true }),
            infobox:renderDate({ param='died', cargoField='Died',
                description='Date of death.' }),
            infobox:renderItem({ param='active', label='Years active',
                cargoField='Years_Active',
                description='Period the person was active in the industry '
                    .. '(e.g. a date range).' }),
            infobox:renderItem({ param='knownfor', label='Known for',
                cargoField='Known_For',
                description='Attractions or achievements the person is known for.' }),
        },
    })

    -- ── Map ─────────────────────────────────────────────────────────────────
    -- No status split: renderData returns each point's own status and
    -- Gadget:AtlasMap's infobox map lets the reader filter on it. The layers
    -- that remain are the two SOURCES of points, which is what a layer means
    -- here now that it no longer picks a pin.
    -- Every title that reaches this page: a person credited under a former name
    -- is the same designer, and matched on the current title alone the map
    -- comes back empty.
    local titles = cargoUtils.findAllTitlesForPage(mw.title.getCurrentTitle().text)
    infobox:renderMap({
        content = maps.renderData(self.currentFrame, {
		    match = { { columns = { 'Designer' }, values = titles } },
		    layers = {
		        {
		            tables = {
		                { name = 'Roller_Coasters' },
		                { name = 'Rides' },
		                { name = 'Water_Slides' },
		            },
		        },
		        {
		            tables = {
		                { name = 'Roller_Coasters' },
		                { name = 'Rides' },
		                { name = 'Water_Slides' },
		            },
		            pastLocation = true,
		        },
		    },
        }),
    })
end

-- ============================================================
-- setShortDescription / setFrame / new / main / templatedata
-- ============================================================

function methodtable.setShortDescription(self)
    self.currentFrame:callParserFunction('SHORTDESC', 'Person')
end

function methodtable.setFrame(self, frame)
    self.currentFrame = frame
    self.frameArgs    = require('Module:Arguments').getArgs(frame)
end

function Person.new(self)
    local instance = { categories = {} }
    setmetatable(instance, metatable)
    return instance
end

function Person.main(frame)
    local instance = Person:new()
    instance:setFrame(frame)
    instance:setShortDescription()
    local infobox = makeInfobox(frame, true)
    instance:populateInfobox(infobox)
    return infobox:renderInfobox() .. table.concat(instance.categories)
end

function Person.templatedata(frame)
    local instance = Person:new()
    instance:setFrame(frame)
    local infobox = makeInfobox(frame, false)
    instance:populateInfobox(infobox)
    return frame:extensionTag({ name = 'templatedata', content = infobox:templatedata() })
end

return Person
