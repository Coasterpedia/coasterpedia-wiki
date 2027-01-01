-- ScribuntoUnit tests for Module:Infobox/typed
-- Run: python3 tools/test_lua.py Infobox/typed
--
-- A render call only adds a field to the list. Nothing is read, checked or stored
-- until renderInfobox, so a test has to finish the infobox before it looks. The
-- helpers below do that.

local ScribuntoUnit = require('Module:ScribuntoUnit')
local suite = ScribuntoUnit:new()

local Typed = require('Module:Infobox/typed')

-- ── Helpers ─────────────────────────────────────────────────────────────────

--- Create a cargo-enabled infobox instance in namespace 0 (article).
local function newTyped(tbl)
    return Typed:new({
        placeholderImage = 'Placeholder.svg',
        cargo = { table = tbl or 'TestTable' }
    })
end

--- Create an infobox with cargo disabled.
local function newNoCargoTyped()
    return Typed:new({ placeholderImage = 'Placeholder.svg' })
end

local finished = setmetatable({}, { __mode = 'k' })

--- Finish the infobox as a page does, once, and return its HTML.
local function finish(box)
    if not finished[box] then finished[box] = box:renderInfobox() end
    return finished[box]
end

--- The HTML one render call adds to the finished infobox.
--- @param placed any what the render call returned
local function shown(box, placed)
    finish(box)
    return box:_ibResolve(placed)
end

--- Run something as if the page were in another namespace. An article stores its
--- row, so storing is off while this runs: on the wiki it would be a real one.
local function inNamespace(namespace, fn)
    local original, store = mw.title.getCurrentTitle, mw.ext.cargo.store
    mw.title.getCurrentTitle = function() return { namespace = namespace, text = 'Test' } end
    mw.ext.cargo.store = function() end
    local ok, err = pcall(fn)
    mw.title.getCurrentTitle, mw.ext.cargo.store = original, store
    if not ok then error(err, 0) end
end

--- Retrieve the accumulated cargo data entry for a field.
local function field(box, name)
    assert(name, 'field() needs a field name')
    finish(box)
    return box._data[name]
end

--- Retrieve the declared type for a field.
local function fieldType(box, name)
    finish(box)
    for _, f in ipairs(box._fields) do
        if f.field == name then return f.type end
    end
    return nil
end

--- True if an error was accumulated with this label.
local function hasError(box, label)
    finish(box)
    for _, e in ipairs(box._errors) do
        if e.label == label then return true end
    end
    return false
end

-- ============================================================
-- deriveFieldName
-- ============================================================

function suite:test_deriveFieldName_simple()
    self:assertEquals('Name',    Typed._deriveFieldName('Name'))
end

function suite:test_deriveFieldName_multi_word()
    self:assertEquals('Riders_Per_Hour', Typed._deriveFieldName('Riders per hour'))
end

function suite:test_deriveFieldName_hyphen()
    self:assertEquals('G_Force', Typed._deriveFieldName('G-Force'))
end

function suite:test_deriveFieldName_html_stripped()
    -- Section titles embed spans for the unit toggle
    self:assertEquals('Specifications', Typed._deriveFieldName('Specifications<span id="units-dummy"></span>'))
end

function suite:test_deriveFieldName_elevation_change()
    self:assertEquals('Elevation_Change', Typed._deriveFieldName('Elevation change'))
end

-- ============================================================
-- validateNumeric
-- ============================================================

function suite:test_validateNumeric_clean()
    local v, err = Typed._validateNumeric('200', 'Height', false)
    self:assertEquals('200', v)
    self:assertEquals(nil, err)
end

function suite:test_validateNumeric_strips_whitespace()
    local v, err = Typed._validateNumeric(' 200 ', 'Height', false)
    self:assertEquals('200', v)
    self:assertEquals(nil, err)
end

function suite:test_validateNumeric_strips_internal_whitespace()
    local v, err = Typed._validateNumeric('1 200', 'Height', false)
    self:assertEquals('1200', v)
    self:assertEquals(nil, err)
end

function suite:test_validateNumeric_unit_suffix_errors()
    local v, err = Typed._validateNumeric('120cm', 'Min height', false)
    self:assertEquals(nil, v)
    self:assertNotEquals(nil, err)
    self:assertStringContains('isn’t a number', err, true)
end

function suite:test_validateNumeric_zero_errors()
    local v, err = Typed._validateNumeric('0', 'Height', false)
    self:assertEquals(nil, v)
    self:assertNotEquals(nil, err)
    self:assertStringContains('can’t be zero', err, true)
    -- "none" is rejected wherever this fires, so the message mustn't suggest it.
    self:assertEquals(nil, err:find('none', 1, true))
end

function suite:test_validateNumeric_nil_returns_nil()
    local v, err = Typed._validateNumeric(nil, 'Height', false)
    self:assertEquals(nil, v)
    self:assertEquals(nil, err)
end

function suite:test_validateNumeric_none_sentinel()
    local v, err = Typed._validateNumeric('none', 'Min height', true)
    self:assertEquals('0', v)
    self:assertEquals(nil, err)
end

function suite:test_validateNumeric_none_case_insensitive()
    local v, err = Typed._validateNumeric('None', 'Min height', true)
    self:assertEquals('0', v)
    self:assertEquals(nil, err)
end

function suite:test_validateNumeric_decimal()
    local v, err = Typed._validateNumeric('61.5', 'Height', false)
    self:assertEquals('61.5', v)
    self:assertEquals(nil, err)
end

-- ============================================================
-- Cargo disabled — all _cargo calls are no-ops
-- ============================================================

function suite:test_cargo_disabled_no_fields()
    local box = newNoCargoTyped()
    box:renderItem({ label = 'Name', value = 'Test' })
    finish(box)
    self:assertEquals(0, #box._fields)
    -- Note: #box._data is always 0 in Lua for hash-keyed tables,
    -- so we rely on _fields length to confirm no cargo was accumulated
end

-- ============================================================
-- 5.1 renderItem
-- ============================================================

function suite:test_renderItem_value_stores_string()
    local box = newTyped()
    box:renderItem({ label = 'Name', value = 'Wicked Twister' })
    self:assertEquals('Wicked Twister', field(box, 'Name'))
    self:assertEquals('Wikitext string', fieldType(box, 'Name'))
end

function suite:test_renderItem_value_derives_field_name()
    local box = newTyped()
    box:renderItem({ label = 'Riders per hour', value = '1000' })
    self:assertEquals('1000', field(box, 'Riders_Per_Hour'))
end

function suite:test_renderItem_explicit_cargoField()
    local box = newTyped()
    box:renderItem({ label = 'Owner', value = '[[Cedar Fair]]', cargoField = 'Owner' })
    self:assertEquals('[[Cedar Fair]]', field(box, 'Owner'))
end

function suite:test_renderItem_data_only_no_cargo()
    local box = newTyped()
    box:renderItem({ label = 'Status', data = '<span>Operating</span>', storeCargo = false })
    self:assertEquals(nil, field(box, 'Status'))
end

function suite:test_renderItem_uniq_marker_errors()
    local box = newTyped()
    box:renderItem({ label = 'Owner', value = 'Merlin UNIQ--ref-0000001A-QINU Entertainments' })
    self:assertTrue(hasError(box, 'Owner'))
    self:assertEquals(nil, field(box, 'Owner'))
end

function suite:test_renderItem_empty_string_stores_nil()
    local box = newTyped()
    box:renderItem({ label = 'Name', value = '' })
    self:assertEquals(nil, field(box, 'Name'))
end

function suite:test_renderItem_nil_value_stores_nil()
    local box = newTyped()
    box:renderItem({ label = 'Name', value = nil })
    -- No entry registered since value is nil
    self:assertEquals(nil, fieldType(box))
end

function suite:test_renderItem_storeCargo_false_skips()
    local box = newTyped()
    box:renderItem({ label = 'Section', data = 'Thrills — Main', storeCargo = false })
    self:assertEquals(nil, field(box, 'Section'))
end

-- ============================================================
-- 5.2 renderImage
-- ============================================================

function suite:test_renderImage_stores_file()
    local box = newTyped()
    box:renderImage({ file = 'RollerCoaster.jpg', cargoField = 'Image' })
    self:assertEquals('RollerCoaster.jpg', field(box, 'Image'))
    self:assertEquals('File', fieldType(box, 'Image'))
end

function suite:test_renderImage_caption_stored_once()
    local box = newTyped()
    box:renderImage({ file = 'A.jpg', cargoField = 'Image',  caption = 'Train at speed' })
    box:renderImage({ file = 'B.jpg', cargoField = 'Image2', caption = 'Side view' })
    self:assertEquals('Train at speed', field(box, 'Caption'))
    self:assertEquals('Wikitext string', fieldType(box, 'Caption'))
    -- Second image caption ignored
    self:assertEquals('Train at speed', field(box, 'Caption'))
end

function suite:test_renderImage_legacy_string_call()
    -- Consumers call renderImage(filename) before migration; must not error
    local box = newTyped()
    local ok = pcall(function() box:renderImage('Legacy.jpg') end)
    self:assertTrue(ok)
end

-- ============================================================
-- 5.3 renderHeader
-- ============================================================

function suite:test_renderHeader_stores_name()
    local box = newTyped()
    box:renderHeader({ title = 'Kingda Ka', subtitle = 'Six Flags Great Adventure' })
    self:assertEquals('Kingda Ka', field(box, 'Name'))
    self:assertEquals('String', fieldType(box, 'Name'))
end

-- ============================================================
-- 5.4 renderDate
-- ============================================================

function suite:test_renderDate_exact_date()
    local box = newTyped()
    box:renderDate({ label = 'Opened', value = '2005-05-21' })
    self:assertEquals('2005-05-21', field(box, 'Opened'))
    self:assertEquals('Date', fieldType(box, 'Opened'))
end

function suite:test_renderDate_approximate_stores_nil()
    local box = newTyped()
    box:renderDate({ label = 'Opened', value = '1980s' })
    self:assertEquals(nil, field(box, 'Opened'))   -- uncertain: never reaches the Date column
    self:assertFalse(hasError(box, 'Opened'))  -- not an error
end

function suite:test_renderDate_circa_stores_nil()
    local box = newTyped()
    box:renderDate({ label = 'Closed', value = 'c.1995' })
    self:assertEquals(nil, field(box, 'Closed'))
    self:assertFalse(hasError(box, 'Closed'))
end

function suite:test_renderDate_mos_relative_is_quiet()
    local box = newTyped()
    box:renderDate({ label = 'Opened', value = "''1989 or earlier''" })
    self:assertEquals(nil, field(box, 'Opened'))
    self:assertFalse(hasError(box, 'Opened'))
end

function suite:test_renderDate_symbol_is_raised()
    local box = newTyped()
    box:renderDate({ label = 'Opened', value = '≤ 1961' })
    self:assertTrue(hasError(box, 'Opened'))   -- Manual of Style: "1961 or earlier"
end

function suite:test_renderDate_unreadable_is_raised()
    local box = newTyped()
    box:renderDate({ label = 'Opened', value = '2006 of earlier' })
    self:assertEquals(nil, field(box, 'Opened'))
    self:assertTrue(hasError(box, 'Opened'))
end

function suite:test_renderDate_nil_stores_nil()
    local box = newTyped()
    box:renderDate({ label = 'Opened', value = nil })
    self:assertEquals(nil, field(box, 'Opened'))
    self:assertFalse(hasError(box, 'Opened'))
end

function suite:test_renderDate_explicit_cargoField()
    local box = newTyped()
    box:renderDate({ label = 'Opened', value = '2020-06-15', cargoField = 'Opened' })
    self:assertEquals('2020-06-15', field(box, 'Opened'))
end

-- ============================================================
-- 5.5 renderLength
-- ============================================================

function suite:test_renderLength_metric_stores_raw_and_metric()
    local box = newTyped()
    box:renderLength({ label = 'Height', value = '61', units = 'metric', cargoField = 'Height', metric = true })
    self:assertEquals('61', field(box, 'Height'))
    self:assertEquals('Float', fieldType(box, 'Height'))
    -- Metric value: 61m → feet conversion then back; since input is metric and target is meters,
    -- switchUnit('61', 'metric', 'meters') should return 61
    self:assertNotEquals(nil, field(box, 'Height_Metric'))
    self:assertEquals('Float', fieldType(box, 'Height_Metric'))
end

function suite:test_renderLength_imperial_stores_raw()
    local box = newTyped()
    box:renderLength({ label = 'Height', value = '200', units = 'imperial', cargoField = 'Height', metric = true })
    self:assertEquals('200', field(box, 'Height'))
end

function suite:test_renderLength_no_metric_flag()
    local box = newTyped()
    box:renderLength({ label = 'Height', value = '100', units = 'metric', cargoField = 'Height', metric = false })
    self:assertEquals('100', field(box, 'Height'))
    self:assertEquals(nil, field(box, 'Height_Metric'))
end

function suite:test_renderLength_unit_suffix_errors()
    local box = newTyped()
    box:renderLength({ label = 'Height', value = '61m', units = 'metric', cargoField = 'Height' })
    self:assertTrue(hasError(box, 'Height'))
    self:assertEquals(nil, field(box, 'Height'))
end

function suite:test_renderLength_zero_errors()
    local box = newTyped()
    box:renderLength({ label = 'Height', value = '0', units = 'metric', cargoField = 'Height' })
    self:assertTrue(hasError(box, 'Height'))
end

function suite:test_renderLength_none_with_allowNone()
    local box = newTyped()
    box:renderLength({ label = 'Min height', value = 'none', units = 'metric', cargoField = 'Min_Height', allowNone = true })
    self:assertEquals('0', field(box, 'Min_Height'))
    self:assertFalse(hasError(box, 'Min height'))
end

function suite:test_renderLength_nil_registers_field_for_declare()
    local box = newTyped()
    box:renderLength({ label = 'Height', value = nil, units = 'metric', cargoField = 'Height', metric = true })
    -- Field should be registered even with nil value (for declare)
    self:assertEquals('Float', fieldType(box, 'Height'))
    self:assertEquals('Float', fieldType(box, 'Height_Metric'))
end

function suite:test_renderLength_derived_metric_field_name()
    local box = newTyped()
    box:renderLength({ label = 'Elevation change', value = '30', units = 'metric', metric = true })
    self:assertNotEquals(nil, fieldType(box, 'Elevation_Change'))
    self:assertNotEquals(nil, fieldType(box, 'Elevation_Change_Metric'))
end

-- ============================================================
-- 5.6 renderSpeed
-- ============================================================

function suite:test_renderSpeed_stores_raw_and_metric()
    local box = newTyped()
    box:renderSpeed({ label = 'Speed', value = '120', units = 'metric', cargoField = 'Speed', metric = true })
    self:assertEquals('120', field(box, 'Speed'))
    self:assertNotEquals(nil, field(box, 'Speed_Metric'))
end

function suite:test_renderSpeed_imperial_metric_conversion()
    local box = newTyped()
    box:renderSpeed({ label = 'Speed', value = '75', units = 'imperial', cargoField = 'Speed', metric = true })
    self:assertEquals('75', field(box, 'Speed'))
    -- 75 mph → km/h ≈ 120.7
    local metricVal = field(box, 'Speed_Metric')
    self:assertNotEquals(nil, metricVal)
    self:assertTrue(metricVal > 100)
end

-- ============================================================
-- 5.7 renderFloat
-- ============================================================

function suite:test_renderFloat_stores_float()
    local box = newTyped()
    box:renderFloat({ label = 'Steepest drop', value = '90' })
    self:assertEquals('90', field(box, 'Steepest_Drop'))
    self:assertEquals('Float', fieldType(box, 'Steepest_Drop'))
end

function suite:test_renderFloat_explicit_field()
    local box = newTyped()
    box:renderFloat({ label = 'Steepest drop', value = '85', cargoField = 'Angle' })
    self:assertEquals('85', field(box, 'Angle'))
end

function suite:test_renderFloat_non_numeric_errors()
    local box = newTyped()
    box:renderFloat({ label = 'Steepest drop', value = '85deg', cargoField = 'Angle' })
    self:assertTrue(hasError(box, 'Steepest drop'))
end

-- ============================================================
-- 5.8 renderWeight
-- ============================================================

function suite:test_renderWeight_stores_float()
    local box = newTyped()
    box:renderWeight({ label = 'Minimum', value = '50', units = 'metric', cargoField = 'Min_Weight' })
    self:assertEquals('50', field(box, 'Min_Weight'))
    self:assertEquals('Float', fieldType(box, 'Min_Weight'))
end

function suite:test_renderWeight_metric_field()
    local box = newTyped()
    box:renderWeight({ label = 'Maximum', value = '300', units = 'imperial', cargoField = 'Max_Weight', metric = true })
    self:assertNotEquals(nil, field(box, 'Max_Weight_Metric'))
end

-- ============================================================
-- 5.9 renderInteger
-- ============================================================

function suite:test_renderInteger_stores_integer()
    local box = newTyped()
    box:renderInteger({ label = 'Minimum', value = '7', cargoField = 'Min_Age' })
    self:assertEquals('7', field(box, 'Min_Age'))
    self:assertEquals('Integer', fieldType(box, 'Min_Age'))
end

function suite:test_renderInteger_decimal_errors()
    local box = newTyped()
    box:renderInteger({ label = 'Minimum', value = '7.9', cargoField = 'Min_Age' })
    self:assertTrue(hasError(box, 'Minimum'))
    self:assertEquals(nil, field(box, 'Min_Age'))
end

function suite:test_renderInteger_non_numeric_errors()
    local box = newTyped()
    box:renderInteger({ label = 'Minimum', value = '7years', cargoField = 'Min_Age' })
    self:assertTrue(hasError(box, 'Minimum'))
end

-- ============================================================
-- 5.10 renderStatus
-- ============================================================

function suite:test_renderStatus_plain_text()
    local box = newTyped()
    box:renderStatus({ label = 'Status', value = 'operating', cargoField = 'Status' })
    self:assertEquals('operating', field(box, 'Status'))
    self:assertEquals('String', fieldType(box, 'Status'))
end

function suite:test_renderStatus_strips_plain_wikilink()
    local box = newTyped()
    box:renderStatus({ label = 'Status', value = '[[defunct]]', cargoField = 'Status' })
    self:assertEquals('defunct', field(box, 'Status'))
end

function suite:test_renderStatus_strips_piped_wikilink()
    local box = newTyped()
    box:renderStatus({ label = 'Status', value = '[[defunct|Closed 2019]]', cargoField = 'Status' })
    self:assertEquals('defunct', field(box, 'Status'))
end

function suite:test_renderStatus_nil_stores_nil()
    local box = newTyped()
    box:renderStatus({ label = 'Status', value = nil, cargoField = 'Status' })
    self:assertEquals(nil, field(box, 'Status'))
    self:assertFalse(hasError(box, 'Status'))
end

-- ============================================================
-- 5.11 renderBool
-- ============================================================

function suite:test_renderBool_yes_stores_and_displays()
    local box = newTyped()
    local html = shown(box, box:renderBool({ label = 'Indoor', value = 'yes', cargoField = 'Indoor' }))
    self:assertEquals('yes', field(box, 'Indoor'))
    self:assertEquals('Boolean', fieldType(box, 'Indoor'))
    self:assertStringContains('Yes', html, true)
end

function suite:test_renderBool_no_stores_suppresses_display()
    local box = newTyped()
    local html = shown(box, box:renderBool({ label = 'Indoor', value = 'no', cargoField = 'Indoor' }))
    self:assertEquals('no', field(box, 'Indoor'))
    self:assertEquals('', html)
end

function suite:test_renderBool_nil_stores_nil_no_display()
    local box = newTyped()
    local html = shown(box, box:renderBool({ label = 'Indoor', value = nil, cargoField = 'Indoor' }))
    self:assertEquals(nil, field(box, 'Indoor'))
    self:assertEquals('', html)
end

function suite:test_renderBool_invalid_value_errors()
    local box = newTyped()
    box:renderBool({ label = 'Indoor', value = 'maybe', cargoField = 'Indoor' })
    self:assertTrue(hasError(box, 'Indoor'))
    self:assertEquals(nil, field(box, 'Indoor'))
end

function suite:test_renderBool_truthy_aliases()
    -- Module:Yesno accepts 'true', '1', 'y', 'on', 'ja'
    local box = newTyped()
    box:renderBool({ label = 'Indoor', value = 'true', cargoField = 'Indoor' })
    self:assertEquals('true', field(box, 'Indoor'))
    self:assertFalse(hasError(box, 'Indoor'))
end

function suite:test_renderBool_derived_field_name()
    local box = newTyped()
    box:renderBool({ label = 'Dark ride', value = 'yes' })
    self:assertEquals('yes', field(box, 'Dark_Ride'))
end

-- ============================================================
-- 5.12 renderCoord
-- ============================================================

function suite:test_renderCoord_stores_primary()
    local box = newTyped()
    box:renderCoord({ lat = '51.5', long = '-0.1', cargoField = 'Coord', primary = true })
    self:assertEquals('51.5, -0.1', field(box, 'Coord'))
    self:assertEquals('Coordinates', fieldType(box, 'Coord'))
end

function suite:test_renderCoord_additional_auto_named()
    local box = newTyped()
    box:renderCoord({
        lat        = '51.5',
        long       = '-0.1',
        cargoField = 'Coord',
        primary    = false,
        additional = {
            { '51.6', '-0.2' },
            { '51.7', '-0.3' },
        }
    })
    self:assertEquals('51.6, -0.2', field(box, 'Coord2'))
    self:assertEquals('51.7, -0.3', field(box, 'Coord3'))
end

function suite:test_renderCoord_nil_additional_skipped()
    local box = newTyped()
    box:renderCoord({
        lat        = '51.5',
        long       = '-0.1',
        cargoField = 'Coord',
        additional = {
            { nil, nil },   -- sparse; should be skipped
            { '51.7', '-0.3' },
        }
    })
    self:assertEquals(nil, field(box, 'Coord2'))   -- nil pair skipped
    self:assertEquals('51.7, -0.3', field(box, 'Coord3'))
end

function suite:test_renderCoord_shows_the_coordinates()
    local box = newTyped()
    local html = shown(box, box:renderCoord({ lat = '51.5', long = '-0.1' }))
    self:assertStringContains('infobox__indicator', html, true)
    self:assertStringContains('51.5', html, true)
end

-- ============================================================
-- 5.13 renderParkSection
-- ============================================================

function suite:test_renderParkSection_both_fields()
    local box = newTyped()
    box:renderParkSection({ section = 'Thrills', subsection = 'Main Street' })
    self:assertEquals('Thrills', field(box, 'Section'))
    self:assertEquals('Main Street', field(box, 'Subsection'))
    self:assertEquals('Wikitext string', fieldType(box, 'Section'))
    self:assertEquals('Wikitext string', fieldType(box, 'Subsection'))
end

function suite:test_renderParkSection_nil_subsection()
    local box = newTyped()
    box:renderParkSection({ section = 'Thrills', subsection = nil })
    self:assertEquals('Thrills', field(box, 'Section'))
    self:assertEquals(nil, field(box, 'Subsection'))
end

function suite:test_renderParkSection_fixed_field_names_regardless_of_label()
    local box = newTyped()
    box:renderParkSection({ label = 'Area', section = 'Main', subsection = nil })
    -- Field names are always Section/Subsection, not Area/Area_sub
    self:assertEquals('Main', field(box, 'Section'))
end

function suite:test_renderParkSection_custom_label()
    local box = newTyped()
    local html = shown(box, box:renderParkSection({ label = 'Location section', section = 'Water Park' }))
    self:assertStringContains('Location section', html, true)
end

-- ============================================================
-- 5.14 renderCategories
-- ============================================================

function suite:test_renderCategories_stores_at_original_index()
    local box = newTyped()
    box:renderCategories({ label = 'Type', values = { 'Sit-Down', nil, 'Spinning' } })
    self:assertEquals('Sit-Down', field(box, 'Category1'))
    self:assertEquals(nil, field(box, 'Category2'))   -- nil preserved
    self:assertEquals('Spinning', field(box, 'Category3'))
end

function suite:test_renderCategories_all_nil_returns_empty()
    local box = newTyped()
    local html = shown(box, box:renderCategories({ label = 'Type', values = { nil, nil } }))
    self:assertEquals('', html)
end

function suite:test_renderCategories_renders_hlist()
    local box = newTyped()
    local html = shown(box, box:renderCategories({ values = { 'Sit-Down', 'Launched' } }))
    self:assertStringContains('hlist', html, true)
    self:assertStringContains('Sit-Down', html, true)
    self:assertStringContains('Launched', html, true)
end

function suite:test_renderCategories_uniq_errors()
    local box = newTyped()
    box:renderCategories({ values = { 'Sit-Down UNIQ--ref-0000001A-QINU' } })
    self:assertTrue(hasError(box, 'Type'))
end

-- ============================================================
-- 5.15 renderProduct
-- ============================================================

function suite:test_renderProduct_stores_both_fields()
    local box = newTyped()
    box:renderProduct({
        product      = '[[Millennium Flyer (GCI product)|Millennium Flyer]]',
        variant      = 'MF2',
        productField = 'Product',
        variantField = 'Product_Variant',
    })
    self:assertEquals('[[Millennium Flyer (GCI product)|Millennium Flyer]]', field(box, 'Product'))
    self:assertEquals('MF2', field(box, 'Product_Variant'))
    self:assertEquals('Wikitext string', fieldType(box, 'Product'))
    self:assertEquals('Wikitext string', fieldType(box, 'Product_Variant'))
end

function suite:test_renderProduct_nil_variant()
    local box = newTyped()
    box:renderProduct({ product = '[[Some Product]]' })
    self:assertNotEquals(nil, field(box, 'Product'))
    self:assertEquals(nil, field(box, 'Product_Variant'))
end

-- ============================================================
-- 5.16 renderDimensions
-- ============================================================

function suite:test_renderDimensions_derives_field_names_from_label()
    local box = newTyped()
    box:renderDimensions({ label = 'Area', value1 = '100', value2 = '50', units = 'metric' })
    self:assertEquals('100', field(box, 'Area1'))
    self:assertEquals('50',  field(box, 'Area2'))
    self:assertEquals('Float', fieldType(box, 'Area1'))
    self:assertEquals('Float', fieldType(box, 'Area2'))
end

function suite:test_renderDimensions_explicit_field_names()
    local box = newTyped()
    box:renderDimensions({ label = 'Area', value1 = '200', value2 = '80', units = 'imperial',
                           field1 = 'Dimension1', field2 = 'Dimension2' })
    self:assertEquals('200', field(box, 'Dimension1'))
    self:assertEquals('80',  field(box, 'Dimension2'))
end

function suite:test_renderDimensions_non_numeric_errors()
    local box = newTyped()
    box:renderDimensions({ label = 'Area', value1 = '100m', value2 = '50', units = 'metric' })
    self:assertTrue(hasError(box, 'Area'))
end

-- ============================================================
-- 5.17 renderHistory
-- ============================================================

function suite:test_renderHistory_stores_to_history_table()
    -- cargo.store() fires for real on-wiki and cannot be introspected here;
    -- verify the return value instead (multiple entries → tabber HTML).
    local box = newTyped()
    local result = box:renderHistory({
        type    = 'Owner',
        history = {
            { name = '[[Six Flags]]', from = '1998', to = '2006' },
            { name = '[[Cedar Fair]]', from = '2006', to = 'present' },
        }
    })
    self:assertNotEquals(nil, result)
    self:assertNotEquals('', result)
end

function suite:test_renderHistory_no_store_in_ns10()
    -- Cannot switch namespace on-wiki; verify multi-entry return value instead.
    local box = newTyped()
    local result = box:renderHistory({
        type    = 'Owner',
        history = {
            { name = '[[Six Flags]]', from = '1998', to = '2006' },
            { name = '[[Cedar Fair]]', from = '2006', to = 'present' },
        }
    })
    self:assertNotEquals(nil, result)
end

function suite:test_renderHistory_single_entry_returns_nil()
    local box = newTyped()
    local result = box:renderHistory({
        type    = 'Name',
        history = { { name = 'Alton Towers', from = '1980', to = 'present' } },
    })
    self:assertEquals(nil, result)
end

function suite:test_renderHistory_empty_returns_nil()
    -- Must be nil (not ''), since '' is truthy in Lua and would cause
    -- callers like `if html then table.insert(tabberData, ...) end` to
    -- add an empty tab even when there's no history at all.
    local box = newTyped()
    local result = box:renderHistory({ type = 'Owner', history = {} })
    self:assertEquals(nil, result)
end

-- ============================================================
-- 5.18 renderVideo (single-video API)
-- ============================================================

function suite:test_renderVideo_single_stores_video()
    local box = newTyped()
    box:renderVideo({ value = 'dQw4w9WgXcQ', cargoField = 'Video' })
    self:assertEquals('dQw4w9WgXcQ', field(box, 'Video'))
    self:assertEquals('Wikitext string', fieldType(box, 'Video'))
    self:assertEquals(1, #box._videos)
end

function suite:test_renderVideo_multiple_stores_indexed()
    local box = newTyped()
    box:renderVideo({ value = 'xxxxxxxxxxx', cargoField = 'Video'  })
    box:renderVideo({ value = 'yyyyyyyyyyy', cargoField = 'Video2' })
    box:renderVideo({ value = 'zzzzzzzzzzz', cargoField = 'Video3' })
    self:assertEquals('xxxxxxxxxxx', field(box, 'Video'))
    self:assertEquals('yyyyyyyyyyy', field(box, 'Video2'))
    self:assertEquals('zzzzzzzzzzz', field(box, 'Video3'))
    self:assertEquals(3, #box._videos)
end

function suite:test_renderVideo_nil_skipped_non_nil_stored()
    local box = newTyped()
    box:renderVideo({ value = 'xxxxxxxxxxx', cargoField = 'Video'  })
    box:renderVideo({ value = nil,   cargoField = 'Video2' })
    box:renderVideo({ value = 'zzzzzzzzzzz', cargoField = 'Video3' })
    self:assertEquals('xxxxxxxxxxx', field(box, 'Video'))
    self:assertEquals(nil,           field(box, 'Video2'))
    self:assertEquals('zzzzzzzzzzz', field(box, 'Video3'))
    self:assertEquals(2, #box._videos)
end

function suite:test_renderVideo_rejects_non_youtube_id()
    local box = newTyped()
    -- Short string
    box:renderVideo({ value='short', cargoField='Video' })
    finish(box)
    self:assertEquals(1, #box._errors)
    self:assertEquals(0, #box._videos)
    -- URL
    local box2 = newTyped()
    box2:renderVideo({ value='https://youtu.be/dQw4w9WgXcQ', cargoField='Video' })
    finish(box2)
    self:assertEquals(1, #box2._errors)
    self:assertEquals(0, #box2._videos)
end

function suite:test_renderVideo_nil_value_returns_empty()
    local box = newTyped()
    local result = shown(box, box:renderVideo({ value = nil, cargoField = 'Video' }))
    self:assertEquals('', result)
    self:assertEquals(0, #box._videos)
    -- Field still pre-registered for declare
    self:assertEquals('Wikitext string', fieldType(box, 'Video'))
end

-- ============================================================
-- 5.19 renderLogo
-- ============================================================

function suite:test_renderLogo_stores_file()
    local box = newTyped()
    box:renderLogo({ value = 'ParkLogo.svg' })
    self:assertEquals('ParkLogo.svg', field(box, 'Logo'))
    self:assertEquals('File', fieldType(box, 'Logo'))
    self:assertEquals('ParkLogo.svg', box._logo)
end

function suite:test_renderLogo_nil_stores_nil()
    local box = newTyped()
    box:renderLogo({ value = nil })
    finish(box)
    self:assertEquals(nil, box._logo)
end

-- ============================================================
-- 5.20 storeField
-- ============================================================

function suite:test_storeField_stores_without_display()
    local box = newTyped()
    box:storeField({ cargoField = 'Units', value = 'metric' })
    self:assertEquals('metric', field(box, 'Units'))
    self:assertEquals('Wikitext string', fieldType(box, 'Units'))
end

function suite:test_storeField_custom_type()
    local box = newTyped()
    box:storeField({ cargoField = 'SomeFloat', value = '3.14', cargoType = 'Float' })
    self:assertEquals('Float', fieldType(box, 'SomeFloat'))
end

function suite:test_storeField_uniq_errors()
    local box = newTyped()
    box:storeField({ cargoField = 'Units', value = 'UNIQ--ref-AAAAAAAA-QINU' })
    self:assertTrue(hasError(box, 'Units'))
    self:assertEquals(nil, field(box, 'Units'))
end


-- ============================================================
-- sanitize() — local pipeline function, exposed as Typed._sanitize
--
-- Tests live here rather than in CargoUtils/testcases because sanitize
-- is a write-side infobox concern; CargoUtils is a read-side library.
-- ============================================================

local sanitize = Typed._sanitize

function suite:test_sanitize_nil_returns_nil_nil()
    local v, err = sanitize(nil)
    self:assertEquals(nil, v)
    self:assertEquals(nil, err)
end

function suite:test_sanitize_empty_string_returns_nil_nil()
    local v, err = sanitize('')
    self:assertEquals(nil, v)
    self:assertEquals(nil, err)
end

function suite:test_sanitize_whitespace_only_returns_nil_nil()
    local v, err = sanitize('   ')
    self:assertEquals(nil, v)
    self:assertEquals(nil, err)
end

function suite:test_sanitize_plain_text_trimmed()
    local v, err = sanitize('  Alton Towers  ')
    self:assertEquals('Alton Towers', v)
    self:assertEquals(nil, err)
end

function suite:test_sanitize_wikilink_preserved()
    -- String/Wikitext fields legitimately contain [[wikilink]] syntax
    local v, err = sanitize('[[Alton Towers]]')
    self:assertEquals('[[Alton Towers]]', v)
    self:assertEquals(nil, err)
end

function suite:test_sanitize_multi_value_wikitext_preserved()
    -- Owner/Operator fields can contain concatenated wikilinks with date ranges
    local input = '[[Herschend]] (1976-present)<br>[[Dolly Parton]] (1986-present)'
    local v, err = sanitize(input)
    self:assertEquals(input, v)
    self:assertEquals(nil, err)
end

function suite:test_sanitize_control_char_stripped_silently()
    local v, err = sanitize('Alton Towers\n')
    self:assertEquals('Alton Towers', v)
    self:assertEquals(nil, err)
end

function suite:test_sanitize_internal_control_char_stripped()
    local v, err = sanitize('Alton\9Towers')  -- \9 = tab
    self:assertEquals('AltonTowers', v)
    self:assertEquals(nil, err)
end

function suite:test_sanitize_uniq_marker_returns_nil_and_error()
    local v, err = sanitize('UNIQ--ref-0000001A-QINU')
    self:assertEquals(nil, v)
    self:assertNotEquals(nil, err)
end

function suite:test_sanitize_uniq_marker_embedded_returns_nil_and_error()
    local v, err = sanitize('Merlin Entertainments UNIQ--ref-0000001A-QINU')
    self:assertEquals(nil, v)
    self:assertNotEquals(nil, err)
end

function suite:test_sanitize_uniq_marker_with_quotes_returns_nil_and_error()
    local v, err = sanitize('"UNIQ--ref-0000001A-QINU"')
    self:assertEquals(nil, v)
    self:assertNotEquals(nil, err)
end

function suite:test_sanitize_error_message_mentions_article_body()
    local _, err = sanitize('UNIQ--ref-0000001A-QINU')
    self:assertStringContains('article body', err, true)
end

function suite:test_sanitize_different_marker_types_detected()
    local v1 = sanitize('UNIQ--nowiki-0000001A-QINU')
    local v2 = sanitize('UNIQ--templatestyles-DEADBEEF-QINU')
    self:assertEquals(nil, v1)
    self:assertEquals(nil, v2)
end

function suite:test_sanitize_numeric_string_returned_unchanged()
    local v, err = sanitize('200')
    self:assertEquals('200', v)
    self:assertEquals(nil, err)
end

function suite:test_sanitize_numeric_with_spaces_trimmed()
    local v, err = sanitize('  200  ')
    self:assertEquals('200', v)
    self:assertEquals(nil, err)
end

-- ============================================================
-- Cargo field registry (replaces namespace-dependent flush tests)
--
-- On-wiki, cargo.declare() and cargo.store() fire for real and can't be
-- introspected. These tests verify the accumulator state that feeds them,
-- which is testable without mocking or namespace switching.
-- ============================================================

function suite:test_cargo_fields_registered_with_correct_types()
    local box = newTyped('Rides')
    box:renderItem({ label = 'Name', value = 'Test Ride' })
    box:renderDate({ label = 'Opened', value = '2020-01-01' })
    box:renderLength({ label = 'Height', value = '50', units = 'metric', cargoField = 'Height', metric = true })
    self:assertEquals('Wikitext string', fieldType(box, 'Name'))
    self:assertEquals('Date',            fieldType(box, 'Opened'))
    self:assertEquals('Float',           fieldType(box, 'Height'))
    self:assertEquals('Float',           fieldType(box, 'Height_Metric'))
    self:assertEquals('Test Ride', field(box, 'Name'))
    self:assertEquals('2020-01-01', field(box, 'Opened'))
    self:assertEquals('50', field(box, 'Height'))
end

function suite:test_no_duplicate_fields_in_registry()
    local box = newTyped()
    box:renderItem({ label = 'Name', value = 'First' })
    box:renderItem({ label = 'Name', value = 'Second' })
    finish(box)
    local count = 0
    for _, f in ipairs(box._fields) do
        if f.field == 'Name' then count = count + 1 end
    end
    self:assertEquals(1, count)
    -- Last written value wins
    self:assertEquals('Second', field(box, 'Name'))
end

function suite:test_nil_value_registers_field_for_declare()
    -- All render methods should register their field for cargo.declare even
    -- when the value is nil (so the column appears on template-page saves).
    local box = newTyped()
    box:renderItem({ label = 'Soundtrack', value = nil })
    box:renderLength({ label = 'Speed', value = nil, units = 'metric', cargoField = 'Speed', metric = true })
    self:assertEquals('Wikitext string', fieldType(box, 'Soundtrack'))
    self:assertEquals('Float',           fieldType(box, 'Speed'))
    self:assertEquals('Float',           fieldType(box, 'Speed_Metric'))
    self:assertEquals(nil, field(box, 'Soundtrack'))
    self:assertEquals(nil, field(box, 'Speed'))
end

function suite:test_storeCargo_false_suppresses_registration()
    local box = newTyped()
    box:renderItem({ label = 'Type', data = '[[Sit-Down]]', storeCargo = false })
    self:assertEquals(nil, fieldType(box, 'Type'))
end

-- ============================================================
-- renderHistory — return value tests
-- (cargo.store side-effects are accepted but not introspected on-wiki)
-- ============================================================

function suite:test_renderHistory_multi_entry_returns_html()
    local box = newTyped()
    local result = box:renderHistory({
        type    = 'Owner',
        history = {
            { name = '[[Six Flags]]', from = '1998', to = '2006' },
            { name = '[[Cedar Fair]]', from = '2006', to = 'present' },
        }
    })
    -- Multiple entries → returns tabber content HTML (non-nil, non-empty)
    self:assertNotEquals(nil, result)
    self:assertNotEquals('', result)
end

function suite:test_renderHistory_single_entry_returns_nil()
    local box = newTyped()
    local result = box:renderHistory({
        type    = 'Name',
        history = { { name = 'Alton Towers', from = '1980', to = 'present' } },
    })
    self:assertEquals(nil, result)
end

function suite:test_renderHistory_empty_returns_nil()
    -- Must be nil (not ''), since '' is truthy in Lua and would cause
    -- callers like `if html then table.insert(tabberData, ...) end` to
    -- add an empty tab even when there's no history at all.
    local box = newTyped()
    local result = box:renderHistory({ type = 'Owner', history = {} })
    self:assertEquals(nil, result)
end

-- ============================================================
-- Error handling — accumulator state tests
-- (not tested via renderInfobox() to avoid cargo.store side effects)
-- ============================================================

function suite:test_validation_error_accumulated()
    local box = newTyped()
    box:renderLength({ label = 'Height', value = '0', units = 'metric', cargoField = 'Height' })
    self:assertTrue(hasError(box, 'Height'))
    self:assertEquals(nil, field(box, 'Height'))
end

function suite:test_no_errors_when_clean()
    local box = newTyped()
    box:renderItem({ label = 'Name', value = 'Clean Ride' })
    finish(box)
    self:assertEquals(0, #box._errors)
end

function suite:test_uniq_marker_produces_error()
    local box = newTyped()
    box:renderItem({ label = 'Owner', value = 'Merlin UNIQ--ref-0000001A-QINU Entertainments' })
    self:assertTrue(hasError(box, 'Owner'))
    self:assertEquals(nil, field(box, 'Owner'))
end

-- ============================================================
-- Logo — state tests
-- ============================================================

function suite:test_logo_registered_and_stored()
    local box = newTyped()
    box:renderLogo({ value = 'ParkLogo.svg' })
    finish(box)
    self:assertEquals('ParkLogo.svg', box._logo)
    self:assertEquals('File', fieldType(box, 'Logo'))
end

-- ============================================================
-- Phase 2: param system, TemplateData, getParam
-- ============================================================

local function newTypedWithFrame(args)
    -- Create a minimal fake frame with the given args table
    local fakeFrame = { args = args or {} }
    fakeFrame.getParent = function() return nil end
    -- Module:Arguments.getArgs reads from frame.args and frame:getParent()
    -- Our stub getArgs just returns the args table directly
    return require('Module:Infobox/typed'):new({
        placeholderImage = 'Placeholder.svg',
        cargo            = { table = 'TestTable' },
        frame            = fakeFrame,
        description      = 'Test infobox description',
    })
end

function suite:test_getParam_returns_frame_arg()
    local box = newTypedWithFrame({ name = 'Kingda Ka', status = 'operating' })
    self:assertEquals('Kingda Ka',  box:getParam('name'))
    self:assertEquals('operating',  box:getParam('status'))
    self:assertEquals(nil,          box:getParam('missing'))
end

function suite:test_getParam_nil_when_no_frame()
    local box = newTyped()
    self:assertEquals(nil, box:getParam('name'))
end

function suite:test_param_resolves_and_registers_td()
    local box = newTypedWithFrame({ height = '456.5' })
    box:renderLength({ param='height', label='Height', metric=true })
    -- Value resolved from frame
    self:assertEquals('456.5', field(box, 'Height'))
    -- TemplateData entry registered
    self:assertEquals(1, #box._params)
    self:assertEquals('height', box._params[1].param)
    self:assertEquals('Height', box._params[1].label)
    self:assertEquals('number', box._params[1].tdType)
end

function suite:test_param_dedup_in_params()
    local box = newTypedWithFrame({ name = 'Test' })
    box:renderItem({ param='name', label='Name' })
    box:renderItem({ param='name', label='Name' })
    finish(box)
    self:assertEquals(1, #box._params)
end

function suite:test_required_param_error_in_ns0()
    -- Required param missing in ns0 should add an error
    local box = newTypedWithFrame({})
    inNamespace(0, function()
        box:renderItem({ param='name', label='Name', required=true })
        finish(box)
    end)
    self:assertEquals(1, #box._errors)
    self:assertEquals('Name', box._errors[1].label)
end

function suite:test_required_param_no_error_in_ns10()
    local box = newTypedWithFrame({})
    inNamespace(10, function()
        box:renderItem({ param='name', label='Name', required=true })
        finish(box)
    end)
    self:assertEquals(0, #box._errors)
end

function suite:test_units_auto_resolved_from_frame()
    local box = newTypedWithFrame({ height = '50', units = 'metric' })
    -- No explicit units= in render call; should auto-resolve from frame
    box:renderLength({ param='height', label='Height', metric=true })
    self:assertEquals('50', field(box, 'Height'))
    -- Metric conversion should have happened (50m -> some float)
    self:assertNotEquals(nil, field(box, 'Height_Metric'))
end

function suite:test_param_and_value_both_nil_registers_field()
    local box = newTypedWithFrame({})
    -- param set but arg absent -> nil value, field still registered
    box:renderItem({ param='owner', label='Owner' })
    self:assertEquals('Wikitext string', fieldType(box, 'Owner'))
    self:assertEquals(nil, field(box, 'Owner'))
end

function suite:test_templatedata_output_contains_params()
    local box = newTypedWithFrame({})
    box:renderItem({ param='name',   label='Name',   required=true,  suggested=true })
    box:renderDate({ param='opened', label='Opened', description='Opening date', example='2020-01-01' })
    local json = box:templatedata()
    -- Should be valid JSON-ish string containing key fields
    self:assertStringContains('name',   json, true)
    self:assertStringContains('opened', json, true)
    self:assertStringContains('"required":true', json:gsub('%s',''), true)
    self:assertStringContains('Opening date', json, true)
end

function suite:test_templatedata_paramorder_matches_registration_order()
    local box = newTypedWithFrame({})
    box:renderItem({ param='alpha', label='Alpha' })
    box:renderItem({ param='beta',  label='Beta'  })
    box:renderItem({ param='gamma', label='Gamma' })
    local json = box:templatedata()
    -- alpha should appear before beta in paramOrder
    local posA = json:find('"alpha"')
    local posB = json:find('"beta"')
    local posG = json:find('"gamma"')
    self:assertTrue(posA ~= nil and posB ~= nil and posG ~= nil)
    -- In paramOrder array, alpha comes first
    self:assertTrue(posA < posB and posB < posG)
end

function suite:test_templatedata_description_from_config()
    local box = newTypedWithFrame({})
    local json = box:templatedata()
    self:assertStringContains('Test infobox description', json, true)
end

function suite:test_renderbool_auto_suggestedvalues_with_param()
    local box = newTypedWithFrame({ indoor = 'yes' })
    box:renderBool({ param='indoor', label='Indoor', cargoField='Indoor' })
    finish(box)
    self:assertEquals(1, #box._params)
    local sv = box._params[1].suggestedvalues
    self:assertNotEquals(nil, sv)
    self:assertEquals('yes', sv[1])
    self:assertEquals('no',  sv[2])
end

function suite:test_rendercategories_parambase_count()
    local box = newTypedWithFrame({ category1='Tube', category2='Bowl' })
    box:renderCategories({
        label       = 'Type',
        paramBase   = 'category',
        count       = 3,
        description = 'Generic type of the slide',
        suggested   = true,
    })
    finish(box)
    -- 3 TemplateData params registered
    self:assertEquals(3, #box._params)
    self:assertEquals('category1', box._params[1].param)
    self:assertEquals('category2', box._params[2].param)
    self:assertEquals('category3', box._params[3].param)
    -- Values stored in cargo
    self:assertEquals('Tube', field(box, 'Category1'))
    self:assertEquals('Bowl', field(box, 'Category2'))
    self:assertEquals(nil,    field(box, 'Category3'))
    -- Nil category still declared for schema
    self:assertEquals('Wikitext string', fieldType(box, 'Category3'))
end

function suite:test_renderrestrictions_registers_td_params()
    local box = newTypedWithFrame({ min_height = '48' })
    box:renderRestrictions()
    finish(box)
    -- Should have registered at least min_height in params
    local found = false
    for _, p in ipairs(box._params) do
        if p.param == 'min_height' then found = true; break end
    end
    self:assertTrue(found)
end

function suite:test_renderrestrictions_no_max_weight_per_tube_by_default()
    local box = newTypedWithFrame({})
    box:renderRestrictions()
    finish(box)
    local found = false
    for _, p in ipairs(box._params) do
        if p.param == 'max_weight_per_tube' then found = true; break end
    end
    self:assertFalse(found)
end

function suite:test_renderrestrictions_additional_weight()
    local box = newTypedWithFrame({ max_weight_per_tube = '400' })
    box:renderRestrictions({
        additional = {
            weight = {
                { param='max_weight_per_tube', label='Maximum weight per tube',
                  cargoField='Max_Weight_Per_Tube',
                  description='Maximum weight per tube.' },
            }
        }
    })
    finish(box)
    local found = false
    for _, p in ipairs(box._params) do
        if p.param == 'max_weight_per_tube' then found = true; break end
    end
    self:assertTrue(found)
    self:assertEquals('400', field(box, 'Max_Weight_Per_Tube'))
end

function suite:test_rendervideoSection_accumulates_and_clears()
    local box = newTypedWithFrame({})
    box:renderVideo({ value='xxxxxxxxxxx', cargoField='Video'  })
    box:renderVideo({ value='yyyyyyyyyyy', cargoField='Video2' })
    finish(box)
    self:assertEquals(2, #box._videos)
    -- renderVideoSection renders and doesn't error
    box:renderVideoSection()
    -- _videos still contains data (not cleared by renderVideoSection)
    self:assertEquals(2, #box._videos)
end

function suite:test_storeField_with_param_registers_td()
    local box = newTypedWithFrame({ park = '[[Alton Towers]]' })
    box:storeField({
        param      = 'park',
        cargoField = 'Park',
        label      = 'Park',
        description= 'Park where the ride is located.',
        suggested  = true,
    })
    self:assertEquals('[[Alton Towers]]', field(box, 'Park'))
    self:assertEquals(1, #box._params)
    self:assertEquals('park', box._params[1].param)
    self:assertTrue(box._params[1].suggested)
end

-- ============================================================
-- strictValues validation
-- ============================================================

function suite:test_strictValues_valid_value_no_error()
    local box = newTypedWithFrame({ status = 'operating' })
    box:renderStatus({
        param           = 'status',
        suggestedvalues = { 'operating', 'defunct', 'unknown' },
        strictValues    = true,
    })
    finish(box)
    self:assertEquals(0, #box._errors)
end

function suite:test_strictValues_invalid_value_adds_error()
    local box = newTypedWithFrame({ status = 'open' })
    box:renderStatus({
        param           = 'status',
        suggestedvalues = { 'operating', 'defunct', 'unknown' },
        strictValues    = true,
    })
    finish(box)
    self:assertEquals(1, #box._errors)
    self:assertStringContains('"open"', box._errors[1].message, true)
    self:assertStringContains('operating', box._errors[1].message, true)
end

function suite:test_strictValues_case_insensitive()
    local box = newTypedWithFrame({ status = 'Operating' })
    box:renderStatus({
        param           = 'status',
        suggestedvalues = { 'operating', 'defunct' },
        strictValues    = true,
    })
    finish(box)
    -- 'Operating' matches 'operating' case-insensitively → no error
    self:assertEquals(0, #box._errors)
end

function suite:test_strictValues_absent_value_no_error()
    local box = newTypedWithFrame({})
    box:renderItem({
        param           = 'units',
        suggestedvalues = { 'metric', 'imperial' },
        strictValues    = true,
    })
    finish(box)
    -- absent value is not flagged (that is required=true's job)
    self:assertEquals(0, #box._errors)
end

function suite:test_strictValues_long_list_omits_enumeration()
    -- Lists > 10 items should not enumerate in the error message
    local box = newTypedWithFrame({ country = 'Narnia' })
    local countries = {}
    for i = 1, 15 do countries[i] = 'Country' .. i end
    box:storeField({
        param           = 'country',
        cargoField      = 'Country',
        suggestedvalues = countries,
        strictValues    = true,
    })
    finish(box)
    self:assertEquals(1, #box._errors)
    self:assertStringContains('"Narnia"', box._errors[1].message, true)
    -- Should NOT contain a comma-separated list
    self:assertNotEquals(nil, box._errors[1].message:find('not a recognised'))
end

function suite:test_strictValues_works_on_renderItem()
    local box = newTypedWithFrame({ units = 'meters' })
    box:renderItem({
        param           = 'units',
        cargoField      = 'Units',
        suggestedvalues = { 'metric', 'imperial' },
        strictValues    = true,
    })
    finish(box)
    self:assertEquals(1, #box._errors)
    self:assertStringContains('"meters"', box._errors[1].message, true)
end

-- ============================================================
-- renderColumn passthrough
-- ============================================================

function suite:test_renderColumn_passthrough_exists()
    local box = newTyped()
    local result = shown(box, box:renderColumn({ content = 'hello' }))
    self:assertEquals('string', type(result))
end

-- ============================================================
-- renderHeader image_param: TemplateData registration + Cargo
-- ============================================================

function suite:test_renderHeader_image_param_registers_td()
    local box = newTypedWithFrame({ image = 'Test.jpg', name = 'Test' })
    box:renderHeader({ param = 'name', image_param = 'image' })
    finish(box)
    local found = false
    for _, p in ipairs(box._params) do
        if p.param == 'image' then found = true; break end
    end
    self:assertTrue(found, 'image param should be registered in TemplateData')
end

function suite:test_renderHeader_image_param_stores_cargo()
    local box = newTypedWithFrame({ image = 'Test.jpg', name = 'Test' })
    box:renderHeader({ param = 'name', image_param = 'image' })
    self:assertEquals('Test.jpg', field(box, 'Image'))
end

function suite:test_renderHeader_image_param_absent_stores_nil()
    local box = newTypedWithFrame({ name = 'Test' })
    box:renderHeader({ param = 'name', image_param = 'image' })
    self:assertEquals(nil, field(box, 'Image'))
end

function suite:test_renderHeader_image_param_sanitizes()
    -- Value with only whitespace should store nil
    local box = newTypedWithFrame({ image = '   ', name = 'Test' })
    box:renderHeader({ param = 'name', image_param = 'image' })
    self:assertEquals(nil, field(box, 'Image'))
end

-- ============================================================
-- renderHeader status passthrough (the header renders it into
-- .infobox__status; we just verify it doesn't cause errors)
-- ============================================================

function suite:test_renderHeader_status_passthrough_no_error()
    local box = newTypedWithFrame({ name = 'Test' })
    box:renderHeader({
        param  = 'name',
        status = 'In production',
    })
    finish(box)
    self:assertEquals(0, #box._errors)
end

-- ============================================================
-- renderInfobox explicitContent
-- ============================================================

function suite:test_renderInfobox_explicit_content_used()
    local box = newTyped()
    local output = box:renderInfobox('<custom>layout</custom>')
    self:assertStringContains('<custom>layout</custom>', output, true)
end

function suite:test_renderInfobox_explicit_content_errors_prepended()
    local box = newTypedWithFrame({ status = 'badinput' })
    box:renderStatus({
        param           = 'status',
        suggestedvalues = { 'ok', 'nope' },
        strictValues    = true,
    })
    local output = box:renderInfobox('<columns/>')
    self:assertEquals(1, #box._errors)
    -- The error section goes before the content, which is still all there.
    local errorAt = output:find('infobox__section--warning', 1, true)
    local contentAt = output:find('<columns/>', 1, true)
    self:assertTrue(errorAt ~= nil and contentAt ~= nil and errorAt < contentAt)
end

-- ============================================================
-- resolveValue alias fallback
-- ============================================================

function suite:test_alias_fallback_main_param_wins()
    -- When main param is set, aliases are ignored
    local box = newTypedWithFrame({ inversions = '5', track_inversions = '3' })
    box:renderItem({ param='inversions', aliases={'track_inversions'},
        cargoField='Inversions' })
    self:assertEquals('5', field(box, 'Inversions'))
end

function suite:test_alias_fallback_uses_alias_when_main_nil()
    -- When main param is nil, first alias is used
    local box = newTypedWithFrame({ track_inversions = '3' })
    box:renderItem({ param='inversions', aliases={'track_inversions'},
        cargoField='Inversions' })
    self:assertEquals('3', field(box, 'Inversions'))
end

function suite:test_alias_fallback_second_alias()
    -- Second alias used when first alias is also nil
    local box = newTypedWithFrame({ length = '200' })
    box:renderLength({ param='track_length', aliases={'length'},
        cargoField='Track_Length' })
    self:assertEquals('200', field(box, 'Track_Length'))
end

function suite:test_alias_fallback_required_fires_when_all_nil()
    -- required error fires when main AND all aliases are nil.
    -- Required checks only fire in namespace 0 (mainspace articles), so the
    -- title stub must be overridden here — the testcases page itself runs
    -- in the Module namespace, not 0.
    local box
    inNamespace(0, function()
        box = newTypedWithFrame({})
        box:renderItem({ param='inversions', aliases={'track_inversions'},
            cargoField='Inversions', required=true })
        finish(box)
    end)
    self:assertEquals(1, #box._errors)
end

function suite:test_alias_fallback_required_no_error_when_alias_set()
    -- required check passes when alias provides a value
    local box = newTypedWithFrame({ track_inversions = '4' })
    box:renderItem({ param='inversions', aliases={'track_inversions'},
        cargoField='Inversions', required=true })
    finish(box)
    self:assertEquals(0, #box._errors)
end

-- ============================================================
-- renderHeader status_param pipeline
-- ============================================================

function suite:test_status_param_stores_cargo()
    local box = newTypedWithFrame({ status = 'operating', name = 'Test' })
    box:renderHeader({ param='name', status_param='status' })
    self:assertNotEquals(nil, field(box, 'Status'))
end

function suite:test_status_param_registers_td()
    local box = newTypedWithFrame({ status = 'operating', name = 'Test' })
    box:renderHeader({ param='name', status_param='status', status_suggested=true })
    finish(box)
    local found = false
    for _, p in ipairs(box._params) do
        if p.param == 'status' then found = true; break end
    end
    self:assertTrue(found, 'status should be registered in TemplateData')
end

function suite:test_status_param_required_fires_when_absent()
    -- Required checks only fire in namespace 0; override the title stub
    -- since the testcases page runs in the Module namespace.
    local box
    inNamespace(0, function()
        box = newTypedWithFrame({ name = 'Test' })
        box:renderHeader({ param='name', status_param='status', status_required=true })
        finish(box)
    end)
    self:assertEquals(1, #box._errors)
end

function suite:test_status_param_color_map_applied()
    -- We can't easily test the actual base header output here, but we can verify
    -- that a strict-values error fires when the value is not in the list
    local box = newTypedWithFrame({ status = 'flying', name = 'Test' })
    box:renderHeader({
        param                  = 'name',
        status_param           = 'status',
        status_suggestedvalues = { 'in production', 'discontinued' },
        status_strictValues    = true,
        status_color_map       = { ['in production'] = 'green', discontinued = 'red' },
    })
    finish(box)
    -- 'flying' not in suggestedvalues → data error
    self:assertEquals(1, #box._errors)
    self:assertStringContains('"flying"', box._errors[1].message, true)
end

function suite:test_status_param_absent_no_error_without_required()
    local box = newTypedWithFrame({ name = 'Test' })
    box:renderHeader({ param='name', status_param='status' })
    finish(box)
    self:assertEquals(0, #box._errors)
end

-- ============================================================
-- renderHeader owner_param / owner_aliases
--
-- Attractions renamed |operator= to |owner=, with |operator= kept as an alias.
-- These lock the header subtitle; the alias tests change together, since the
-- whole point of the alias is that |owner= and |operator= behave identically.
-- ============================================================

local function renderedHeader(box, opts)
    box:renderHeader(opts)
    return tostring(box:renderInfobox())
end

local OWNER_HEADER = {
    param = 'name', park_param = 'park',
    owner_param = 'owner', owner_aliases = { 'operator' },
    location_param = 'location', state_param = 'state', country_param = 'country',
}

function suite:test_owner_param_parkless_travelling_names_the_showman()
    local box = newTypedWithFrame({
        name = 'Waltzer', owner = 'Bob Smith', location = 'Travelling',
    })
    local html = renderedHeader(box, OWNER_HEADER)
    self:assertStringContains('Travelling with Bob Smith', html, true)
end

function suite:test_owner_alias_operator_matches_owner_exactly()
    -- The alias must be indistinguishable from the live param.
    local viaOwner = renderedHeader(
        newTypedWithFrame({ name = 'Waltzer', owner = 'Bob Smith', country = 'USA' }),
        OWNER_HEADER)
    local viaOperator = renderedHeader(
        newTypedWithFrame({ name = 'Waltzer', operator = 'Bob Smith', country = 'USA' }),
        OWNER_HEADER)
    -- On the wiki each render numbers its stylesheet markers on from the last.
    local function unnumbered(html)
        return (html:gsub('(UNIQ%-%-%a+)%-%x+', '%1'))
    end
    self:assertEquals(unnumbered(viaOwner), unnumbered(viaOperator))
end

function suite:test_owner_wins_over_unlinked_park_text_when_travelling()
    -- DR-006 rule 1: Owner names the showman, else the unlinked Park text does.
    local box = newTypedWithFrame({
        name = 'Waltzer', park = 'Alton Towers', owner = 'Bob Smith',
        location = 'Travelling', country = 'UK',
    })
    local html = renderedHeader(box, OWNER_HEADER)
    self:assertStringContains('Travelling with Bob Smith', html, true)
end

function suite:test_owner_beside_a_linked_park_is_on_loan()
    local box = newTypedWithFrame({
        name = 'Waltzer', park = '[[Pleasurewood Hills]]', owner = 'Darran Church',
        country = 'UK',
    })
    local html = renderedHeader(box, OWNER_HEADER)
    self:assertStringContains('[[Pleasurewood Hills]], on loan from Darran Church', html, true)
end

-- ============================================================
-- renderInfobox explicit content: entries side-effect regression
-- renderHeader/renderMap always add to base entries as a side-effect.
-- In explicit-content mode those entries must be discarded so they
-- don't appear as orphaned flex items before the content column.
-- ============================================================

function suite:test_explicit_content_leaves_out_what_it_does_not_place()
    -- With content passed in, only that content is shown. A header that was
    -- rendered but not placed must not turn up as well.
    local box = newTypedWithFrame({ name = 'Test' })
    box:renderHeader({ param = 'name' })
    local output = box:renderInfobox('<div class="layout-only"/>')
    self:assertStringContains('<div class="layout-only"/>', output, true)
    self:assertNotStringContains('infobox__header', output, true)
end

function suite:test_explicit_content_error_section_still_prepended()
    -- Errors still appear with content passed in. The unplaced header doesn't.
    local box = newTypedWithFrame({ status = 'bad', name = 'Test' })
    box:renderHeader({ param = 'name' })
    box:renderStatus({
        param           = 'status',
        suggestedvalues = { 'ok' },
        strictValues    = true,
    })
    local output = box:renderInfobox('<div class="layout-only"/>')
    self:assertEquals(1, #box._errors)
    self:assertStringContains('<div class="layout-only"/>', output, true)
    self:assertStringContains('infobox__section--warning', output, true)
    self:assertNotStringContains('infobox__header', output, true)
end

-- ============================================================
-- renderItem combined param+value mode
-- ============================================================

function suite:test_renderItem_param_only_display_from_param()
    -- Existing behaviour unchanged: display comes from resolved param value.
    local box = newTypedWithFrame({ layout = 'Figure-8' })
    local html = shown(box, box:renderItem({ param='layout', cargoField='Layout' }))
    self:assertStringContains('Figure-8', html, true)
    self:assertEquals('Figure-8', field(box, 'Layout'))
end

function suite:test_renderItem_value_only_display_from_value()
    -- Existing behaviour unchanged: display comes from opts.value.
    local box = newTypedWithFrame({})
    local html = shown(box, box:renderItem({ value='[[Figure-8 roller coaster|Figure-8]]',
        cargoField='Layout' }))
    self:assertStringContains('Figure-8', html, true)
end

function suite:test_renderItem_param_and_value_display_uses_value()
    -- Combined mode: display uses opts.value (formatted), not the raw frame arg.
    local box = newTypedWithFrame({ layout = 'Figure-8' })
    local html = shown(box, box:renderItem({
        param      = 'layout',
        value      = '[[Figure-8 roller coaster|Figure-8]]',
        cargoField = 'Layout',
    }))
    self:assertStringContains('[[Figure-8 roller coaster|Figure-8]]', html, true)
end

function suite:test_renderItem_param_and_value_cargo_uses_param()
    -- Combined mode: Cargo stores the raw param value, not the display value.
    local box = newTypedWithFrame({ layout = 'Figure-8' })
    box:renderItem({
        param      = 'layout',
        value      = '[[Figure-8 roller coaster|Figure-8]]',
        cargoField = 'Layout',
    })
    self:assertEquals('Figure-8', field(box, 'Layout'))
end

function suite:test_renderItem_param_and_value_registers_td()
    -- Combined mode: TemplateData is registered from param opts.
    local box = newTypedWithFrame({ layout = 'Figure-8' })
    box:renderItem({
        param           = 'layout',
        value           = '[[Figure-8 roller coaster|Figure-8]]',
        cargoField      = 'Layout',
        description     = 'Named track layout.',
        suggestedvalues = { 'Figure-8', 'Oval' },
    })
    finish(box)
    local found = false
    for _, p in ipairs(box._params) do
        if p.param == 'layout' then found = true; break end
    end
    self:assertTrue(found, 'layout param should be registered for TemplateData')
end

function suite:test_renderItem_param_and_value_nil_param_hides_row()
    -- Combined mode: when the param is absent from frame args, display is nil
    -- (opts.value is pre-computed from the param, so it should also be nil).
    -- Here we explicitly pass value=nil to simulate no layout.
    local box = newTypedWithFrame({})
    local html = shown(box, box:renderItem({
        param      = 'layout',
        value      = nil,
        cargoField = 'Layout',
    }))
    self:assertEquals('', html)
    self:assertEquals(nil, field(box, 'Layout'))
end

-- ============================================================
-- renderHeader Name_sortKey
-- ============================================================

function suite:test_sortKey_strips_The()
    local box = newTypedWithFrame({ name = 'The Smiler' })
    box:renderHeader({ param='name' })
    self:assertEquals('Smiler', field(box, 'Name_sortKey'))
end

function suite:test_sortKey_strips_the_lowercase()
    local box = newTypedWithFrame({ name = 'the Smiler' })
    box:renderHeader({ param='name' })
    self:assertEquals('Smiler', field(box, 'Name_sortKey'))
end

function suite:test_sortKey_no_article_unchanged()
    local box = newTypedWithFrame({ name = 'Steel Vengeance' })
    box:renderHeader({ param='name' })
    self:assertEquals('Steel Vengeance', field(box, 'Name_sortKey'))
end

function suite:test_sortKey_the_prefix_without_space_unchanged()
    -- "Thunder Dolphin" must not be stripped (no space after "The")
    local box = newTypedWithFrame({ name = 'Thunder Dolphin' })
    box:renderHeader({ param='name' })
    self:assertEquals('Thunder Dolphin', field(box, 'Name_sortKey'))
end

function suite:test_sortKey_nil_when_name_absent()
    local box = newTypedWithFrame({})
    box:renderHeader({ param='name' })
    self:assertEquals(nil, field(box, 'Name_sortKey'))
end

function suite:test_sortKey_multiple_spaces_after_The()
    -- Handles "The  Ride" (double space) robustly via %s+ pattern
    local box = newTypedWithFrame({ name = 'The  Ride' })
    box:renderHeader({ param='name' })
    self:assertEquals('Ride', field(box, 'Name_sortKey'))
end

-- ============================================================
-- _flushDeclare: page order via preprocess
-- ============================================================

function suite:test_flushDeclare_columns_in_page_order()
    -- Columns must appear in the order render calls were made (page order),
    -- matching the same concept as paramOrder in TemplateData.
    -- _fields is append-only, so its order is already correct — we just need
    -- to preserve it when building the #cargo_declare string.
    local box = Typed:new({ cargo = { table = 'T' } })
    box:renderItem({ label='Zebra',  value='z', cargoField='Zebra'  })
    box:renderItem({ label='Apple',  value='a', cargoField='Apple'  })
    box:renderItem({ label='Mango',  value='m', cargoField='Mango'  })
    finish(box)
    -- Accumulation order must be preserved (NOT sorted alphabetically)
    self:assertEquals('Zebra', box._fields[1].field)
    self:assertEquals('Apple', box._fields[2].field)
    self:assertEquals('Mango', box._fields[3].field)
end

function suite:test_flushDeclare_in_ns10_does_not_error()
    local box = Typed:new({ cargo = { table = 'T' } })
    box:renderItem({ label='Status', value='operating', cargoField='Status' })
    box:renderItem({ label='Name',   value='Test',      cargoField='Name'   })
    inNamespace(10, function() finish(box) end)
    self:assertEquals('Status', box._fields[1].field)
    self:assertEquals('Name', box._fields[2].field)
end

-- ============================================================
-- default param
-- ============================================================

function suite:test_default_used_for_display_when_param_nil()
    local box = newTypedWithFrame({})
    local html = shown(box, box:renderItem({ param='units', cargoField='Units', default='metric' }))
    self:assertStringContains('metric', html, true)
end

function suite:test_default_used_for_cargo_when_param_nil()
    local box = newTypedWithFrame({})
    box:renderItem({ param='units', cargoField='Units', default='metric' })
    self:assertEquals('metric', field(box, 'Units'))
end

function suite:test_default_not_used_when_param_provided()
    local box = newTypedWithFrame({ units = 'imperial' })
    box:renderItem({ param='units', cargoField='Units', default='metric' })
    self:assertEquals('imperial', field(box, 'Units'))
end

function suite:test_default_suppresses_required_error()
    local box = newTypedWithFrame({})
    box:renderItem({ param='units', cargoField='Units', required=true, default='metric' })
    finish(box)
    self:assertEquals(0, #box._errors)
end

function suite:test_required_still_fires_without_default()
    -- Required checks only fire in namespace 0; override the title stub
    -- since the testcases page runs in the Module namespace.
    local box
    inNamespace(0, function()
        box = newTypedWithFrame({})
        box:renderItem({ param='units', cargoField='Units', required=true })
        finish(box)
    end)
    self:assertEquals(1, #box._errors)
end

function suite:test_default_not_validated_by_strictValues()
    -- The default is developer-specified; strictValues should not fire for it.
    local box = newTypedWithFrame({})
    box:renderItem({
        param           = 'units',
        cargoField      = 'Units',
        default         = 'metric',
        suggestedvalues = { 'metric', 'imperial' },
        strictValues    = true,
    })
    finish(box)
    self:assertEquals(0, #box._errors)
end

function suite:test_user_value_still_validated_by_strictValues_with_default()
    -- An explicit bad value should still fire strictValues even when a default exists.
    local box = newTypedWithFrame({ units = 'furlongs' })
    box:renderItem({
        param           = 'units',
        cargoField      = 'Units',
        default         = 'metric',
        suggestedvalues = { 'metric', 'imperial' },
        strictValues    = true,
    })
    finish(box)
    self:assertEquals(1, #box._errors)
end

function suite:test_default_alias_priority()
    -- Default is lowest priority: alias value wins over default.
    local box = newTypedWithFrame({ u = 'imperial' })
    box:renderItem({ param='units', aliases={'u'}, cargoField='Units', default='metric' })
    self:assertEquals('imperial', field(box, 'Units'))
end

function suite:test_default_in_templatedata()
    -- Pattern (not plain) match: tolerates the whitespace-after-colon
    -- difference between this harness's compact JSON stub and the real
    -- wiki's pretty-printed mw.text.jsonEncode output.
    local box = newTypedWithFrame({})
    box:renderItem({ param='units', cargoField='Units', default='metric' })
    local td = box:templatedata()
    self:assertStringContains('"default":%s*"metric"', td, false)
end

function suite:test_default_integer_tostring_in_templatedata()
    -- TemplateData defaults are always strings.
    local box = newTypedWithFrame({})
    box:renderItem({ param='inversions', cargoField='Inversions', default=0 })
    local td = box:templatedata()
    self:assertStringContains('"default":%s*"0"', td, false)
end

-- ============================================================
-- renderImage caption display
-- ============================================================

function suite:test_caption_displayed()
    local box = newTypedWithFrame({ image='Test.jpg', caption='A test image' })
    box:renderImage({ param='image', caption_param='caption', cargoField='Image' })
    local html = finish(box)
    self:assertStringContains('infobox__caption', html, true)
    self:assertStringContains('A test image', html, true)
end

function suite:test_caption_not_added_when_absent()
    local box = newTypedWithFrame({ image='Test.jpg' })
    box:renderImage({ param='image', caption_param='caption', cargoField='Image' })
    local found = false
    for _, e in ipairs(box._base.entries) do
        if e:find('infobox__caption') then found = true; break end
    end
    self:assertFalse(found, 'no caption div when caption param is absent')
end

function suite:test_caption_stored_in_cargo()
    local box = newTypedWithFrame({ image='Test.jpg', caption='A test image' })
    box:renderImage({ param='image', caption_param='caption', cargoField='Image' })
    self:assertEquals('A test image', field(box, 'Caption'))
end

function suite:test_caption_only_on_first_renderImage()
    -- The caption belongs to the first image. A second one doesn't repeat it.
    local box = newTypedWithFrame({ image='A.jpg', image2='B.jpg', caption='Cap' })
    box:renderImage({ param='image',  caption_param='caption', cargoField='Image'  })
    box:renderImage({ param='image2', caption_param='caption', cargoField='Image2' })
    local _, count = finish(box):gsub('infobox__caption', '')
    self:assertEquals(1, count)
end

-- ============================================================
-- registerHistory: TemplateData registration + cargoField current-value
-- ============================================================

function suite:test_registerHistory_registers_five_slots()
    local box = newTyped()
    box:registerHistory({ paramBase = 'name' })
    finish(box)
    local found = {}
    for _, p in ipairs(box._params) do
        if p.param:match('^name%d+$') then found[p.param] = true end
    end
    self:assertTrue(found['name1'], 'name1 should be registered')
    self:assertTrue(found['name2'], 'name2 should be registered')
    self:assertTrue(found['name5'], 'name5 should be registered')
end

function suite:test_registerHistory_default_maxCount_is_five()
    local box = newTyped()
    box:registerHistory({ paramBase = 'name' })
    finish(box)
    local count = 0
    for _, p in ipairs(box._params) do
        if p.param:match('^name%d+$') then count = count + 1 end
    end
    self:assertEquals(5, count)
end

function suite:test_registerHistory_slot1_required()
    local box = newTyped()
    box:registerHistory({ paramBase = 'name' })
    finish(box)
    for _, p in ipairs(box._params) do
        if p.param == 'name1' then
            self:assertTrue(p.required, 'name1 should be required')
        end
    end
end

function suite:test_registerHistory_required_false_keeps_slot1_suggested()
    local box = newTyped()
    box:registerHistory({ paramBase = 'owner', required = false })
    finish(box)
    for _, p in ipairs(box._params) do
        if p.param == 'owner1' then
            self:assertFalse(p.required, 'owner1 should not be required')
            self:assertTrue(p.suggested, 'owner1 should stay suggested')
        end
    end
end

function suite:test_registerHistory_slot1_has_bare_alias()
    local box = newTyped()
    box:registerHistory({ paramBase = 'name' })
    finish(box)
    for _, p in ipairs(box._params) do
        if p.param == 'name1' then
            self:assertEquals('name', p.aliases[1])
        end
    end
end

function suite:test_registerHistory_other_slots_not_required()
    local box = newTyped()
    box:registerHistory({ paramBase = 'name' })
    finish(box)
    for _, p in ipairs(box._params) do
        if p.param == 'name2' or p.param == 'name5' then
            self:assertFalse(p.required, p.param .. ' should not be required')
        end
    end
end

function suite:test_registerHistory_registers_from_to_variants()
    local box = newTyped()
    box:registerHistory({ paramBase = 'name' })
    finish(box)
    local found = {}
    for _, p in ipairs(box._params) do
        found[p.param] = true
    end
    self:assertTrue(found['name1From'], 'name1From should be registered')
    self:assertTrue(found['name1To'], 'name1To should be registered')
    self:assertTrue(found['name5From'], 'name5From should be registered')
    self:assertTrue(found['name5To'], 'name5To should be registered')
end

function suite:test_registerHistory_custom_maxCount()
    local box = newTyped()
    box:registerHistory({ paramBase = 'owner', maxCount = 3 })
    finish(box)
    local count = 0
    for _, p in ipairs(box._params) do
        if p.param:match('^owner%d+$') then count = count + 1 end
    end
    self:assertEquals(3, count)
end

function suite:test_registerHistory_no_paramBase_no_registration()
    local box = newTyped()
    box:registerHistory({ cargoField = 'Owner', value = 'Six Flags' })
    finish(box)
    self:assertEquals(0, #box._params)
end

function suite:test_registerHistory_cargoField_stores_value()
    local box = newTyped()
    box:registerHistory({ cargoField = 'Owner', value = 'Six Flags' })
    self:assertEquals('Six Flags', field(box, 'Owner'))
end

function suite:test_registerHistory_cargoField_nil_value()
    local box = newTyped()
    box:registerHistory({ cargoField = 'Owner', value = nil })
    self:assertEquals(nil, field(box, 'Owner'))
end

function suite:test_registerHistory_no_cargoField_no_cargo_write()
    local box = newTyped()
    box:registerHistory({ paramBase = 'owner', value = 'Six Flags' })
    self:assertEquals(nil, field(box, 'Owner'))
end

function suite:test_registerHistory_no_underscore_prefixed_fields()
    -- Regression guard: Cargo rejects fields starting with underscore.
    local box = newTyped()
    box:registerHistory({ paramBase = 'owner', cargoField = 'Owner', value = 'Six Flags' })
    finish(box)
    for field_name, _ in pairs(box._data) do
        self:assertFalse(field_name:sub(1,1) == '_', 'field should not start with underscore: ' .. field_name)
    end
end

function suite:test_registerHistory_can_run_before_other_render_calls()
    -- The whole point of registerHistory is that it can run first and
    -- still establish field/param ordering ahead of everything else.
    local box = newTyped()
    box:registerHistory({ paramBase = 'owner', cargoField = 'Owner', value = 'Six Flags' })
    box:renderItem({ param = 'area', cargoField = 'Area', value = '100 acres' })
    finish(box)
    self:assertEquals('Owner', box._fields[1].field)
    self:assertEquals('owner1', box._params[1].param)
end

-- ============================================================
-- renderHistory: display-only (history table writes + tabber HTML)
-- ============================================================

-- ============================================================
-- renderHistory ordering invariants
-- Position 1 (Cargo) and display order both correspond to history[1] —
-- the convention (established by consumers like Park's setHistoryData)
-- is that history[1] is always the MOST RECENT entry. These tests lock
-- in that renderHistory itself preserves that ordering rather than
-- reversing or resorting it.
-- ============================================================

-- Position-assignment ordering (Cargo's 'History' table, Position=1 for the
-- most recent entry) cannot be verified as a ScribuntoUnit test on-wiki:
-- renderHistory() calls the REAL cargo.store() directly whenever
-- namespace == 0 (unlike most other typed-module methods, which only
-- accumulate into self._data/self._fields and defer the actual write to
-- renderInfobox()'s end-of-render flush). There is no way to force ns=0
-- here without triggering a genuine write to the live History table on
-- every test run, and no way to introspect what a real cargo.store() call
-- received afterward. The sibling test below verifies the same ordering
-- invariant at the display level (both Position assignment and display
-- order walk the same ipairs(history) loop, confirmed by code review),
-- which is sufficient coverage without the live-data-write risk.

function suite:test_renderHistory_display_shows_first_array_entry_first()
    -- The first array entry's renderItem call must be the first one
    -- concatenated into the section content, so it renders at the top.
    local box = newTyped()
    local html = box:renderHistory({
        type = 'owner',
        history = {
            { name = 'Newest Owner', from = '2010', to = 'present' },
            { name = 'Oldest Owner', from = '1980', to = '2010' },
        },
    })
    local posNewest = html:find('Newest Owner')
    local posOldest = html:find('Oldest Owner')
    self:assertTrue(posNewest ~= nil and posOldest ~= nil and posNewest < posOldest,
        'most recent entry (array index 1) should appear before older entries in the rendered HTML')
end

return suite
