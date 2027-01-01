require('strict')

local Past = {}
local common = require('Module:Infobox/common')

local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local config = {
    placeholder_image = 'Amusement Park Placeholder.svg',
}

local DESCRIPTION =
    'An infobox for a past/historical location of a ride that has relocated between parks.'

local function makeInfobox(frame, withCargo, title)
    return require('Module:Infobox/typed'):new({
        frame            = frame,
        placeholderImage = config.placeholder_image,
        collapsible      = true,
        title            = title,
        description      = DESCRIPTION,
        cargo            = withCargo and { table = 'Roller_Coaster_Past_Locations' } or nil,
    })
end

-- ============================================================
-- computeHeader — title + reworked location display string.
-- Mirrors the original module's combined badge/header/location logic.
-- Must run on self.frameArgs (raw args), since the title is needed before
-- the typed infobox instance exists.
-- Returns: title (string), locationDisplay (string|nil)
-- ============================================================

function methodtable.computeHeader(self)
    local country  = self.frameArgs['country']
    local location = self.frameArgs['location']
    if location == 'ship' then location = 'Cruise Ship' end

    -- Location holds neither state nor country (migration/rebuild-2026-10.md
    -- B1); both are added here.
    if self.frameArgs['state'] ~= nil and location ~= nil then
        location = location .. ', '
            .. require('Module:Country handler').stateLink(self.frameArgs['state'])
    end

    local badge
    if country ~= nil then
        if location ~= nil then
            location = location .. ', [[' .. country .. ']]'
        end
        badge = '[[File:' .. country .. '.svg|link=' .. country .. '|alt=' .. country .. '|25px]]'
    end

    -- |operator= is a deprecated alias for |owner=; read both so an unmigrated
    -- article still gets its header.
    local owner = self.frameArgs['owner'] or self.frameArgs['operator']

    -- A travelling stint's showman is often written into park= with its country
    -- after it, which the header drops. Whether it travels is Module:Travelling's
    -- rule (DR-006).
    local travelling = require('Module:Travelling').classify(
        self.frameArgs['park'], owner, self.frameArgs['location']).kind == 'travelling'

    -- All this so it won't blow up if owner or park are unknown.
    local header
    if badge ~= nil then
        if self.frameArgs['park'] ~= nil then
            if travelling then
                header = badge .. string.gsub(self.frameArgs['park'], ' %(' .. country .. '%)', '')
            else
                header = badge .. self.frameArgs['park']
            end
        elseif owner ~= nil then
            header = badge .. owner
        else
            header = badge .. 'Unknown'
        end
    elseif self.frameArgs['park'] ~= nil then
        if self.frameArgs['location'] == 'Travelling' and country ~= nil then
            header = string.gsub(self.frameArgs['park'], ' %(' .. country .. '%)', '')
        else
            header = self.frameArgs['park']
        end
    elseif owner ~= nil then
        header = owner
    else
        header = 'Unknown'
    end

    return header, location
end

-- ============================================================
-- populateInfobox
-- ============================================================

function methodtable.populateInfobox(self, infobox)
    local tdV = require('Module:Infobox/values')

    -- Recompute the reworked location display (cheap, deterministic;
    -- the title was already derived from this same logic before the
    -- infobox instance was created).
    local _, locationDisplay = self:computeHeader()

    -- ── Name history ─────────────────────────────────────────────────────
    -- Same numbered family as the main infobox, scoped to this location: the
    -- highest-numbered name is the one the ride carried when it LEFT here, and
    -- that is what Name stores. An article with only |name= produces exactly
    -- one dateless spell, so its stored Name is unchanged by this.
    self.nameHistory  = common.getHistoryData(self.frameArgs, 'name')
    local nameCurrent = common.currentHistoryValue(self.nameHistory)
    infobox:registerHistory({ paramBase='name', maxCount=5, example='Mean Streak',
        lastLabel='the name it left here with' })

    -- The rows go inline. This infobox is itself collapsed by default, so
    -- renderHistory's own section wrapper would be a collapse inside a
    -- collapse; 'items' hands back the bare rows instead. nil for a single
    -- name, in which case the plain Name row below stands in its place.
    local nameHistoryHTML = infobox:renderHistory({
        history = self.nameHistory, type = 'name',
        layout  = 'items',
        locationOrdering = tonumber(self.frameArgs['Ordering']),
    })

    -- Name stores whatever shape the display takes below — registerHistory
    -- already owns the params, so this is a value-only write like Ordering.
    -- Keeping it out of the display row is what stops the multi-name case from
    -- silently dropping Name from Cargo.
    infobox:storeField({ value=nameCurrent, cargoField='Name' })

    -- ── Display rows ─────────────────────────────────────────────────────
    local contents = {
        nameHistoryHTML
            or infobox:renderItem({ value=nameCurrent, label='Name',
                storeCargo=false }),
        -- |operator= is a deprecated alias, matching the coaster infobox. Beside
        -- a linked park an owner means the ride was there on loan.
        infobox:renderItem({ param='owner', aliases={'operator'},
            cargoField='Owner', label='Owner',
            description='Company or person owning the ride at this location. For a travelling '
                .. 'spell, the showman; at a park, only when on loan from someone else.',
            suggested=true }),
        -- location: combined param+value — raw param stored to Cargo,
        -- reworked wikilinked string used for display.
        infobox:renderItem({
            param       = 'location',
            value       = locationDisplay,
            cargoField  = 'Location',
            label       = 'Location',
            description = 'Location at this past park, excluding state (US) and country '
                .. '(added automatically from |state= and |country=).',
            suggested   = true,
        }),
    }

    -- ── Metadata-only fields (stored, never displayed as a row) ────────────
    -- suggestedvalues come from the same shared lists the coaster infobox's
    -- header uses, so the country/state pickers match across templates.
    infobox:storeField({ param='country', cargoField='Country',
        label='Country',
        description='Country this past location was in. Drives the header flag badge.',
        suggested=true, suggestedvalues=tdV.country })
    infobox:storeField({ param='state', cargoField='State',
        label='State',
        description='US state this past location was in.',
        suggested=true, suggestedvalues=tdV.state })
    infobox:storeField({ param='park', cargoField='Park',
        label='Park',
        description='Park at this past location. Include a wikilink. '
            .. 'Drives the infobox title.',
        suggested=true })

    -- Where the stint was, decided by Module:Travelling (DR-006) and stored, as
    -- the attraction infoboxes do for the current location.
    local where = require('Module:Travelling').classify(self.frameArgs['park'],
        self.frameArgs['owner'] or self.frameArgs['operator'], self.frameArgs['location'])
    infobox:storeField({ value=where.kind, cargoField='LocationKind', cargoType='String' })
    infobox:storeField({ value=where.onLoan and '1' or '0', cargoField='OnLoan', cargoType='Boolean' })
    infobox:storeField({ value=self.frameArgs['Ordering'], cargoField='Ordering', cargoType = 'Integer' })

    -- Coordinates: typed renderCoord stores PastCoord to Cargo and registers
    -- TemplateData for both lat/long params. primary=false because this is a
    -- past location — it must not set the live map indicator.
    infobox:renderCoord({
        lat_param  = 'coord_lat',
        long_param = 'coord_long',
        lat_label  = 'Coordinates (latitude)',
        long_label = 'Coordinates (longitude)',
        cargoField = 'PastCoord',
        suggested  = true,
        primary    = false,
    })
    local lat, long = infobox:getParam('coord_lat'), infobox:getParam('coord_long')
    local coordDisplay
    if lat ~= nil and long ~= nil then
        coordDisplay = require('Module:Coordinates')._coord(
            { string.format('%.6f', lat), string.format('%.6f', long) })
    end
    table.insert(contents, infobox:renderItem({
        label = 'Coordinates', data = coordDisplay, storeCargo = false,
    }))

    table.insert(contents, infobox:renderParkSection({
        section_param          = 'section',
        subsection_param       = 'subsection',
        section_label          = 'Section',
        subsection_label       = 'Subsection',
        section_description    = 'Section or themed area of the park at this location.',
        subsection_description = 'Subsection within the park at this location.',
        section_suggested      = true,
    }))
    table.insert(contents, infobox:renderDate({ param='opened', cargoField='Opened',
        label='Opened', description='Date this location opened.',
        example='May 5, 2018', suggested=true }))
    table.insert(contents, infobox:renderDate({ param='closed', cargoField='Closed',
        label='Closed', description='Date this location closed.',
        example='October 28, 2018', suggested=true }))
    table.insert(contents, infobox:renderItem({ param='cost', cargoField='Cost',
        description='Cost of building the attraction at this location.',
        example='$30,000,000', suggested=true }))
    table.insert(contents, infobox:renderItem({ param='replaced', cargoField='Replaced',
        description='Ride which previously occupied the same plot of land at this location.',
        suggested=true }))
    table.insert(contents, infobox:renderItem({ param='replacement', cargoField='Replacement',
        description='Ride installed after this attraction was removed from this location.',
        suggested=true }))
    table.insert(contents, infobox:renderItem({ param='construction', cargoField='Construction',
        label='Onsite construction',
        description='Company that handled onsite assembly at this location.',
        example='[[RCS GmbH]]' }))

    infobox:renderSection({ content = contents, col = 1 })
end

-- ============================================================
-- setFrame / new / main / templatedata
-- ============================================================

function methodtable.setFrame(self, frame)
    self.currentFrame = frame
    self.frameArgs    = require('Module:Arguments').getArgs(frame)
end

function Past.new(self)
    local instance = { categories = {} }
    setmetatable(instance, metatable)
    return instance
end

function Past.main(frame)
    local instance = Past:new()
    instance:setFrame(frame)
    local title = instance:computeHeader()
    local infobox = makeInfobox(frame, true, title)
    instance:populateInfobox(infobox)
    local html = infobox:renderInfobox()
    return html .. table.concat(instance.categories)
end

function Past.templatedata(frame)
    local instance = Past:new()
    instance:setFrame(frame)
    local title = instance:computeHeader()
    local infobox = makeInfobox(frame, false, title)
    instance:populateInfobox(infobox)
    return frame:extensionTag({ name = 'templatedata', content = infobox:templatedata() })
end

return Past
