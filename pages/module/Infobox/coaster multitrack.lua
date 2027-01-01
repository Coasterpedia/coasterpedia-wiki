require('strict')

local values     = require('Module:Infobox/values')

local Coaster = {}
local common     = require('Module:Infobox/common')
local cargoUtils = require('Module:CargoUtils')

local metatable   = {}
local methodtable = {}
metatable.__index = methodtable

local MAX_TRACKS = 4

-- The per-track stats that make a track real. A track NAME is deliberately not
-- among them: an unnamed track carrying stats counts, a named one without does
-- not (and does not earn a section either).
local TRACK_STATS = {
    'height', 'diff_elevation', 'drop', 'length', 'speed',
    'inversions', 'rider_inversions', 'angle', 'bank_angle',
    'duration', 'g-force',
}

-- Where each per-track stat is stored, as the single-track infobox stores it.
-- Roller_Coasters declares one column per stat, not one per track, so a
-- multitrack coaster stores ONE value per stat: its largest track's (see
-- storingTracks). Before this, the field name came from the row's label --
-- "Height" for every track -- so the last track's value won, blank or not:
-- Battlestar Galactica's empty |height2= wiped its 42.7 m and it fell off
-- every height ranking. "Elevation change" and "Steepest drop" derived
-- columns the table does not have, so neither was ever stored at all.
local TRACK_FIELD = {
    height = 'Height', diff_elevation = 'Diff_Elevation', drop = 'Tallest_Drop',
    length = 'Track_Length', speed = 'Speed', inversions = 'Track_Inversions',
    rider_inversions = 'Rider_Inversions', angle = 'Angle', bank_angle = 'Bank_Angle',
    duration = 'Duration', ['g-force'] = 'GForce',
}

-- Coaster_Tracks: one row per track, so each track's own figures survive where
-- Roller_Coasters keeps only the largest (DR-010 §12.25). Declared by this
-- module's own template, the only one that writes it: Template:Infobox coaster
-- multitrack already spends its one #cargo_attach on Roller_Coasters, and a
-- template can attach to one table only. Written only when two or more tracks
-- show; a lone track is the coaster's own row. The stat columns keep
-- Roller_Coasters' names, so a reader maps both the same way.
local TRACK_TABLE = 'Coaster_Tracks'

local TRACK_TYPES = {
    Height = 'Float', Height_Metric = 'Float', Diff_Elevation = 'Float', Diff_Elevation_Metric = 'Float',
    Tallest_Drop = 'Float', Tallest_Drop_Metric = 'Float', Track_Length = 'Float', Track_Length_Metric = 'Float',
    Speed = 'Float', Speed_Metric = 'Float', Track_Inversions = 'Integer', Rider_Inversions = 'Integer',
    Angle = 'Float', Bank_Angle = 'Float', Duration = 'Wikitext string', GForce = 'Float',
}

-- The schema, in declaration order: shared by the declare and the tests.
local function trackFields()
    local fields = {
        { field = 'Ordering', type = 'Integer' },
        { field = 'Name',     type = 'Wikitext string' },
        { field = 'Units',    type = 'Wikitext string' },
    }
    for _, stat in ipairs(TRACK_STATS) do
        local field = TRACK_FIELD[stat]
        table.insert(fields, { field = field, type = TRACK_TYPES[field] })
        if TRACK_TYPES[field .. '_Metric'] then
            table.insert(fields, { field = field .. '_Metric', type = 'Float' })
        end
    end
    return fields
end

-- Track-count categories, keyed by count. Only counts with a real category tree
-- are listed; anything outside it simply adds no category. Counts above
-- MAX_TRACKS are reachable only through an explicit |tracks=.
local TRACK_COUNT_WORDS = {
    [2] = 'Twin', [3] = 'Triple', [4] = 'Quad', [6] = 'Sextuple',
}

local config = {
    placeholder_image = 'Amusement Park Placeholder.svg',
}

local DESCRIPTION =
    'An infobox for adding information on multitrack roller coaster articles.'

local function makeInfobox(frame, withCargo)
    return require('Module:Infobox/typed'):new({
        frame            = frame,
        placeholderImage = config.placeholder_image,
        typeMark         = 'coaster',
        description      = DESCRIPTION,
        cargo            = withCargo and { table = 'Roller_Coasters', noDeclare = true } or nil,
    })
end



-- ============================================================
-- deriveTracks — which tracks earn a section, and how many
-- ============================================================
-- `get(param)` returns a raw parameter value or nil, so the same rule answers
-- from an infobox instance (populateInfobox) and from frameArgs (setCategories,
-- which runs before the infobox exists). One rule ⇒ the sections rendered, the
-- count stored in Cargo and the track-count category can never disagree.
local function deriveTracks(get)
    local shown, count = {}, 0
    for i = 1, MAX_TRACKS do
        local suf     = i == 1 and '' or tostring(i)
        local isShown = i == 1
        if not isShown then
            for _, p in ipairs(TRACK_STATS) do
                if get(p .. suf) ~= nil then
                    isShown = true
                    break
                end
            end
        end
        shown[i] = isShown
        if isShown then count = count + 1 end
    end
    return shown, count
end

-- The count to describe this coaster by: an explicit |tracks= if the editor
-- gave a usable one, else the derived count. The override never changes what
-- renders — only what is claimed.
local function trackCount(get)
    local _, derived = deriveTracks(get)
    return tonumber(get('tracks') or '') or derived
end

-- ============================================================
-- storingTracks — which track's row stores each stat
-- ============================================================
-- The track with the largest figure, so a duelling coaster ranks by its
-- tallest, longest, fastest side; ties and duration go to the lower-numbered
-- track. A stat no track fills stays with track 1, which stores the blank.
-- Every track shares |units=, so raw figures compare directly.
local function storingTracks(get, shown)
    local function number(v)
        if v == nil then return nil end
        return tonumber((tostring(v):gsub('[,%s]', '')))
    end
    local out = {}
    for _, stat in ipairs(TRACK_STATS) do
        local best, bestValue = 1, number(get(stat))
        if stat ~= 'duration' then
            for i = 2, MAX_TRACKS do
                local v = shown[i] and number(get(stat .. tostring(i)))
                if v and (bestValue == nil or v > bestValue) then best, bestValue = i, v end
            end
        end
        out[stat] = best
    end
    return out
end

-- ============================================================
-- renderTrackSection — builds one numbered track section
-- ============================================================
-- row:     this track's Coaster_Tracks row, or nil when none is stored
-- num:     track number (1-based)
-- suf:     param/cargoField suffix ('' for track 1, '2' for track 2, etc.)
-- title:   display title for the section
-- docMode: documenting rather than rendering — see populateInfobox. TemplateData
--          is flat, so the section title is no longer there to say which track a
--          row belongs to and each label has to name its own track.
local function renderTrackSection(infobox, num, suf, title, docMode, storing, row)
    local trackTypeParam = 'track' .. num .. '_type'

    local function lbl(text)
        return docMode and (text .. ' (track ' .. num .. ')') or text
    end

    local invLabel = infobox:getParam('rider_inversions' .. suf) ~= nil
        and 'Track inversions' or 'Inversions'

    infobox:renderSection({
        title   = title,
        col     = 3,
        content = {
            infobox:renderLength({ param='height' .. suf, label = lbl('Height'),
                cargoField = TRACK_FIELD.height, storeCargo = storing.height == num, childRow = row,
		        description='Maximum height from ground level in feet (US) or metres.',
		        example='200', metric=true, suggested=true }),
		    infobox:renderLength({ param='diff_elevation' .. suf, label=lbl('Elevation change'),
		        cargoField = TRACK_FIELD.diff_elevation, storeCargo = storing.diff_elevation == num, childRow = row,
		        description='Height difference between highest and lowest point.',
		        metric=true }),
			infobox:renderLength({ param='drop' .. suf, label=lbl('Tallest drop'),
		        cargoField = TRACK_FIELD.drop, storeCargo = storing.drop == num, childRow = row,
		        description='Height of the tallest drop in feet (US) or metres.',
		        metric=true, suggested=true }),
		    infobox:renderLength({ param='length' .. suf, label=lbl('Track length'),
		        cargoField = TRACK_FIELD.length, storeCargo = storing.length == num, childRow = row,
		        description='Total track length in feet (US) or metres.',
		        metric=true, suggested=true }),
		    infobox:renderSpeed({ param='speed' .. suf, label=lbl('Speed'),
		        cargoField = TRACK_FIELD.speed, storeCargo = storing.speed == num, childRow = row,
		        description='Top speed in mph (US) or km/h.',
		        metric=true, suggested=true }),
		    -- inversions: label adapts when rider_inversions is also set
		    infobox:renderInteger({ label=lbl(invLabel),
		        param='inversions' .. suf,
		        cargoField = TRACK_FIELD.inversions, storeCargo = storing.inversions == num, childRow = row,
		        allowZero=true,
		        suggested=true,
		        description='Number of track inversions (loops, corkscrews, etc.).' }),
		    infobox:renderInteger({ label=lbl('Rider inversions'),
		        param='rider_inversions' .. suf,
		    	cargoField = TRACK_FIELD.rider_inversions, storeCargo = storing.rider_inversions == num, childRow = row,
		        allowZero=true, suggested=true,
		        description='Number of inversions a rider experiences when different to track inversions.' }),
		    infobox:renderFloat({ param='angle' .. suf, label=lbl('Steepest drop'),
		        cargoField = TRACK_FIELD.angle, storeCargo = storing.angle == num, childRow = row,
		        unit='°', suggested=true,
		        description='Angle of the steepest descent in degrees.' }),
		    infobox:renderFloat({ param='bank_angle' .. suf, label=lbl('Bank angle'),
		        cargoField = TRACK_FIELD.bank_angle, storeCargo = storing.bank_angle == num, childRow = row,
		        unit='°', description='Maximum bank angle in degrees.' }),
		    infobox:renderItem({ param='duration' .. suf, label = lbl('Duration'),
		        cargoField = TRACK_FIELD.duration, storeCargo = storing.duration == num, childRow = row,
		        class='infobox__item--numeric',
		        description='Ride duration (e.g. 2:30).', suggested=true }),
		    infobox:renderFloat({ param='g-force' .. suf, label=lbl('G-force'),
		        cargoField = TRACK_FIELD['g-force'], storeCargo = storing['g-force'] == num, childRow = row,
		        unit=" ''g''", description='G-force rating of the coaster.' })
        },
    })
end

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
    infobox:registerHistory({ paramBase='name', maxCount=5, example='Gemini' })

    -- ── Images ─────────────────────────────────────────────────────────────
    infobox:renderImage({
        param               = 'image',
        caption_param       = 'caption',
        cargoField          = 'Image',
        caption_label       = 'Image caption',
        description         = 'Image of the coaster. Filename only, no File: prefix.',
        caption_description = 'Caption displayed under the image.',
        example             = 'Gemini (Cedar Point) 01.jpg',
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
    -- Not displayed as a row; drives the Type pill and setCategories.
    infobox:storeField({ param='class', cargoField='Class',
        label='Class',
        description='Coaster class: "roller", "powered", or "alpine".',
        required=true, suggested=true,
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

    infobox:renderLogo({ param='logo', example='Cedar Point logo.png',
        description='Logo of the coaster. Filename only, no File: prefix.' })

    -- ── Coordinates ────────────────────────────────────────────────────────
    infobox:renderCoord({
        lat_param  = 'coord_lat',
        long_param = 'coord_long',
        lat_label  = 'Coordinates (latitude)',
        long_label = 'Coordinates (longitude)',
        cargoField = 'Coord',
        suggested  = true,
        primary    = true,
        -- With none, Add coordinates in the chip's place (Gadget:CoordPicker).
        mapGap     = { mark = 'coaster', word = 'Coaster', name = nameCurrent },
    })
    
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
    
      -- ── Design section ──────────────────────────────────────────────────────

    -- Type pills: class (with default 'roller') + category1-6, as the coaster's.
    local types = common.storeCoasterTypes(infobox)
    local typeCats = {}
    local classLink = values.coasterClassLinks[has('class') and infobox:getParam('class') or 'roller']
    if classLink then table.insert(typeCats, classLink) end
    for _, v in ipairs(types) do table.insert(typeCats, cargoUtils.linkValue(v)) end

    -- Dynamic colspan for type pills based on how many types are set.
    local catCols = #types >= 1 and 2 or 1

    -- Layout: param+value combined mode — param for TemplateData+Cargo, value for wikilinked display.
    local layoutVal     = infobox:getParam('layout')
    local layoutDisplay = layoutVal and values.layoutLinks[layoutVal] or nil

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
                suggested=true,
                example='Haunted mansion' }),
            infobox:renderItem({ param='theme_manufacturer',
                label='Theme manufacturer',
                description='Company which designed and built the theming.',
                suggested=true }),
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
            infobox:renderItem({
                param           = 'layout',
                value           = layoutDisplay,
                cargoField      = 'Layout',
                label           = 'Layout',
                description     = 'Track layout of the coaster, if it follows a named pattern.',
                suggestedvalues = values.layoutValues,
            }),
            -- Numbered slots, bare |restraints= as the first, stored as a list
            -- like the coaster's.
            infobox:renderCategories({ paramBase='restraints', count=2,
                label='Restraints', cargoField='Restraints',
                description='Restraint system. A second slot for a car carrying two, such as a hamster wheel\'s spinning and fixed seats.',
                suggested=true, strictValues=true, suggestedvalues=values.restraints }),
            infobox:renderItem({ param='lift/launch', label='Propulsion',
                cargoField='Lift_Launch',
                description='Propulsion method: chain lift, launch system, or similar.',
                example='[[Chain lift]]', suggested=true }),
            -- riders/hour is a global capacity stat (not per-track)
            infobox:renderInteger({ param='riders/hour', label='Riders per hour',
                cargoField='Riders_Hour',
                description='Number of riders per hour.', suggested=true }),
            infobox:renderCategories({
                label      = 'Type',
                values     = typeCats,
                storeCargo = false,
                colspan    = catCols,
            }),
        },
    })

    -- ── Metadata-only fields ───────────────────────────────────────────────
    infobox:storeField({ param='units', cargoField='Units',
        label='Units',
        description='Unit system used in the infobox. US coasters use imperial; all others use metric.',
        suggested=true, suggestedvalues=tdV.units, example='imperial',
        strictValues=true, default='metric' })

    -- ── Track name/type TemplateData params ────────────────────────────────
    for i = 1, MAX_TRACKS do
        infobox:storeField({ param='track'..i..'_name', 
            label='Track '..i..' name',
            description='Display name for track '..i..'. Defaults to "Track '..i..'".', suggested=true, storeCargo = false })
        infobox:storeField({ param='track'..i..'_type',
            label='Track '..i..' type',
            description='Type category for track '..i..'.', storeCargo = false })
    end

    -- ── Track sections ──────────────────────────────────────────────────────
    -- Track 1 always renders; tracks 2+ must carry data of their own. Resolved
    -- up front (see deriveTracks) so the same answer drives the sections below,
    -- the Cargo count and the track-count category.
    local trackShown, derivedTracks =
        deriveTracks(function(p) return infobox:getParam(p) end)

    -- Tracks: the count this template exists to describe, filling the same
    -- Cargo field the single-track infobox defaults to 1. Derived by default;
    -- an explicit |tracks= wins, for a coaster with more tracks than there are
    -- documented stats to fill them (or more than MAX_TRACKS sections). Stored
    -- and validated but never placed, so no row renders — the track sections
    -- themselves are the display.
    infobox:renderInteger({ param='tracks', label='Tracks', cargoField='Tracks',
        default=derivedTracks,
        description='Number of tracks. Leave blank to count the track sections below.' })

    -- Documenting: every track section is built regardless, because a section
    -- that never renders never registers its params and they would be missing
    -- from TemplateData entirely. Nothing is displayed in this mode, so building
    -- the unused ones costs only the registration itself.
    local storing = storingTracks(function(p) return infobox:getParam(p) end, trackShown)
    for i = 1, MAX_TRACKS do
        if trackShown[i] or self.docMode then
            local suf   = i == 1 and '' or tostring(i)
            local name  = infobox:getParam('track'..i..'_name')
            local title = name or ('Track ' .. i)
            -- Ordering is the track's number on the page, so a gap (tracks 1
            -- and 3) keeps the numbers the infobox shows.
            local row
            if trackShown[i] and derivedTracks > 1 then
                row = { Ordering = tostring(i), Name = name, Units = infobox:getParam('units') or 'metric' }
                infobox:addChildRow(TRACK_TABLE, row)
            end
            renderTrackSection(infobox, i, suf, title, self.docMode, storing, row)
        end
    end

    -- ── Rolling Stock section ───────────────────────────────────────────────
    -- Renders when train_manufacturer is set; collapses to empty otherwise.
    infobox:renderSection({
        title   = 'Rolling stock',
        col     = 2,
        content = {
            infobox:renderItem({ param='train_manufacturer', label='Manufacturer',
                cargoField='Train_Manufacturer',
                description='Manufacturer of the rolling stock, when different from the coaster manufacturer.' }),
            infobox:renderInteger({ param='riders/train',
		        label='Riders per train', cargoField='Riders_Train',
		        description='Number of guests per train.', suggested=true })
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
-- setCategories, setShortDescription, setFrame, new, main, templatedata
-- (identical to coaster sandbox — same category tree)
-- ============================================================

function methodtable.setCategories(self)
    if config.set_categories == false
            or mw.title.getCurrentTitle().namespace ~= 0 then
        return
    end
    local classKey
    if     self.frameArgs['class'] == 'alpine'  then classKey = 'alpine'
    elseif self.frameArgs['class'] == 'powered' then classKey = 'powered'
    else                                              classKey = 'roller'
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
                local suffix = state == 'Georgia' and ' (state)' or ''
                table.insert(self.categories, string.format(
                    '[[Category:%s coasters in %s%s]]', classKey, state, suffix))
            else
                table.insert(self.categories, string.format(
                    '[[Category:%s coasters in the United States]]', classKey))
            end
        elseif country == 'ship' then
            table.insert(self.categories, string.format(
                '[[Category:%s coasters on ships]]', classKey))
        else
            local ch = require('Module:Country handler').country
            table.insert(self.categories, string.format(
                '[[Category:%s coasters in %s]]', classKey, ch(country)))
        end
    end
    if self.frameArgs['manufacturer'] then
        local clean = cargoUtils.cleanParameter(self.frameArgs['manufacturer'])
        if clean then
            table.insert(self.categories, string.format(
                '[[Category:%s coasters manufactured by %s]]', classKey, clean))
        end
    end
    if self.frameArgs['product'] then
        local clean = cargoUtils.cleanParameter(self.frameArgs['product'])
        if clean and mw.title.new(clean, 14).exists ~= false then
            table.insert(self.categories, string.format('[[Category:%s]]', clean))
        end
    end
    common.addCoasterTypeCategories(self.categories, self.frameArgs, classKey)
    if self.frameArgs['layout'] then
        local layout = self.frameArgs['layout']
        local art    = (layout == 'Oval' or layout == 'Accelerator') and 'an' or 'a'
        table.insert(self.categories, string.format(
            '[[Category:%s coasters with %s %s layout]]', classKey, art, layout))
    end

    -- Track count: same rule as the sections and the Cargo field.
    local word = TRACK_COUNT_WORDS[trackCount(function(p) return self.frameArgs[p] end)]
    if word then
        table.insert(self.categories, string.format(
            '[[Category:%s %s coasters]]', word, classKey))
    end
end

function methodtable.setShortDescription(self)
    local shortdesc = 'Coaster'
    local country   = self.frameArgs['country']
    if country then
        if country == 'USA' and self.frameArgs['state'] then
            shortdesc = shortdesc .. string.format(' in %s, USA', self.frameArgs['state'])
        elseif country == 'ship' then
            shortdesc = 'Coaster onboard a cruise ship'
        else
            shortdesc = shortdesc .. string.format(' in %s', country)
        end
    end
    self.currentFrame:callParserFunction('SHORTDESC', shortdesc)
end

function methodtable.setFrame(self, frame)
    self.currentFrame = frame
    self.frameArgs    = require('Module:Arguments').getArgs(frame)
end

function Coaster.new(self)
    local instance = { categories = {}, docMode = false }
    setmetatable(instance, metatable)
    return instance
end

-- Coaster_Tracks' #cargo_declare, on the template's own page only: a /doc or
-- sandbox page showing an example has another parent, and a second declaration
-- would claim the table for it.
local function trackDeclare(frame)
    local here = mw.title.getCurrentTitle()
    if here.namespace ~= 10 then return '' end
    local parent = frame:getParent()
    if not parent or parent:getTitle() ~= here.prefixedText then return '' end
    return require('Module:Infobox/typed').declareTable(frame, TRACK_TABLE, trackFields())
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
    return infobox:renderInfobox() .. table.concat(instance.categories) .. trackDeclare(frame)
end

function Coaster.templatedata(frame)
    local instance = Coaster:new()
    instance.docMode = true
    instance:setFrame(frame)
    local infobox = makeInfobox(frame, false)
    instance:populateInfobox(infobox)
    return frame:extensionTag({ name='templatedata', content=infobox:templatedata() })
end

-- For the harness: the schema the declare writes.
Coaster._trackFields = trackFields

return Coaster
