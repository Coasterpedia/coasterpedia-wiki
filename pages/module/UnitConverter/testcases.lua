-- Module:UnitConverter/test
-- ScribuntoUnit test suite for Module:UnitConverter.
-- Run via [[Special:BlankPage/ScribuntoConsole]] or the ScribuntoUnit test runner.

local ScribuntoUnit = require("Module:ScribuntoUnit")
local suite         = ScribuntoUnit.new()
local uc            = require("Module:UnitConverter")

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

--- Tolerance-based numeric assertion.
-- @param expected  (number) Expected value.
-- @param actual    (number) Actual value returned by switchUnit.
-- @param msg       (string) Label shown on failure.
-- @param tolerance (number|nil) Absolute tolerance; defaults to 1e-4.
local function assertClose(self, expected, actual, msg, tolerance)
    tolerance = tolerance or 1e-4
    self:assertTrue(
        math.abs(expected - actual) <= tolerance,
        string.format("%s — expected %.6f, got %.6f (tolerance %.0e)",
            msg, expected, actual, tolerance)
    )
end

-- ---------------------------------------------------------------------------
-- 1. Nil / empty value passthrough (the new behaviour under test)
-- ---------------------------------------------------------------------------

function suite:test_nilValue_returnsNil()
    local result = uc.switchUnit(nil, "metric", "feet")
    self:assertEquals(nil, result, "nil value should return nil")
end

function suite:test_emptyStringValue_returnsEmpty()
    local result = uc.switchUnit("", "metric", "feet")
    self:assertEquals("", result, "empty string value should return empty string")
end

function suite:test_whitespaceOnlyValue_returnsWhitespace()
    -- A string that is purely whitespace is "empty" after trim.
    local result = uc.switchUnit("   ", "metric", "feet")
    self:assertEquals("   ", result, "whitespace-only value should be returned as-is")
end

function suite:test_nilValue_suppressErrors_returnsNil()
    -- suppressErrors should not swallow the passthrough; nil is not an error.
    local result = uc.switchUnit(nil, "metric", "feet", true)
    self:assertEquals(nil, result, "nil value with suppressErrors should still return nil")
end

function suite:test_emptyValue_suppressErrors_returnsEmpty()
    local result = uc.switchUnit("", "metric", "feet", true)
    self:assertEquals("", result, "empty value with suppressErrors should return empty string")
end

-- ---------------------------------------------------------------------------
-- 2. Metric → Imperial conversions
-- ---------------------------------------------------------------------------

function suite:test_meters_to_feet()
    -- 1 m = 3.28084 ft
    assertClose(self, 3.28084, uc.switchUnit(1, "metric", "feet"),
        "1 metre → feet")
end

function suite:test_km_to_miles()
    -- 100 km = 62.1371 miles
    assertClose(self, 62.1371, uc.switchUnit(100, "metric", "miles"),
        "100 km → miles")
end

function suite:test_cm_to_inches()
    -- 30 cm = 11.8110 in
    assertClose(self, 11.8110, uc.switchUnit(30, "metric", "inches"),
        "30 cm → inches")
end

function suite:test_kmh_to_mph()
    -- 100 km/h = 62.1371 mph
    assertClose(self, 62.1371, uc.switchUnit(100, "metric", "mph"),
        "100 km/h → mph")
end

function suite:test_kg_to_lb()
    -- 70 kg = 154.3234 lb
    assertClose(self, 154.3234, uc.switchUnit(70, "metric", "lb"),
        "70 kg → lb")
end

-- ---------------------------------------------------------------------------
-- 3. Imperial → Metric conversions
-- ---------------------------------------------------------------------------

function suite:test_feet_to_meters()
    -- 10 ft = 3.04800… m  (10 / 3.28084)
    assertClose(self, 10 / 3.28084, uc.switchUnit(10, "imperial", "meters"),
        "10 ft → metres")
end

function suite:test_miles_to_km()
    -- 50 miles → km
    assertClose(self, 50 / 0.621371, uc.switchUnit(50, "imperial", "km"),
        "50 miles → km")
end

function suite:test_inches_to_cm()
    assertClose(self, 5 / 0.393701, uc.switchUnit(5, "imperial", "cm"),
        "5 inches → cm")
end

function suite:test_mph_to_kmh()
    assertClose(self, 60 / 0.621371, uc.switchUnit(60, "imperial", "km/h"),
        "60 mph → km/h")
end

function suite:test_lb_to_kg()
    assertClose(self, 180 / 2.20462, uc.switchUnit(180, "imperial", "kg"),
        "180 lb → kg")
end

-- ---------------------------------------------------------------------------
-- 4. Same-system (no-op) conversions
-- ---------------------------------------------------------------------------

function suite:test_metric_to_metric_noOp()
    -- Asking for "km" when already metric and target is metric → return as-is.
    self:assertEquals(42, uc.switchUnit(42, "metric", "km"),
        "metric→metric should return value unchanged")
end

function suite:test_imperial_to_imperial_noOp()
    self:assertEquals(55, uc.switchUnit(55, "imperial", "mph"),
        "imperial→imperial should return value unchanged")
end

-- ---------------------------------------------------------------------------
-- 5. 'currently' defaulting (nil / empty / whitespace → "metric")
-- ---------------------------------------------------------------------------

function suite:test_currentlyNil_defaultsToMetric()
    -- nil 'currently' should behave identically to "metric"
    assertClose(self, 3.28084, uc.switchUnit(1, nil, "feet"),
        "nil currently → treated as metric, 1 m → feet")
end

function suite:test_currentlyEmpty_defaultsToMetric()
    assertClose(self, 3.28084, uc.switchUnit(1, "", "feet"),
        "empty currently → treated as metric, 1 m → feet")
end

function suite:test_currentlyWhitespace_defaultsToMetric()
    assertClose(self, 3.28084, uc.switchUnit(1, "   ", "feet"),
        "whitespace currently → treated as metric, 1 m → feet")
end

-- ---------------------------------------------------------------------------
-- 6. Numeric string values are accepted
-- ---------------------------------------------------------------------------

function suite:test_stringValue_isConverted()
    assertClose(self, 3.28084, uc.switchUnit("1", "metric", "feet"),
        "string '1' should be treated as number 1")
end

-- ---------------------------------------------------------------------------
-- 7. Zero and negative values
-- ---------------------------------------------------------------------------

function suite:test_zeroValue()
    self:assertEquals(0, uc.switchUnit(0, "metric", "feet"),
        "0 metres → 0 feet")
end

function suite:test_negativeValue()
    assertClose(self, -3.28084, uc.switchUnit(-1, "metric", "feet"),
        "-1 metre → -3.28084 feet")
end

-- ---------------------------------------------------------------------------
-- 8. Error handling
-- ---------------------------------------------------------------------------

function suite:test_nonNumericValue_raisesError()
    local ok, err = pcall(uc.switchUnit, "banana", "metric", "feet")
    self:assertFalse(ok, "non-numeric value should raise an error")
    self:assertTrue(
        string.find(err, "must be a number", 1, true) ~= nil,
        "error message should mention 'must be a number'")
end

function suite:test_invalidSystem_raisesError()
    local ok, err = pcall(uc.switchUnit, 1, "furlongs", "feet")
    self:assertFalse(ok, "invalid system should raise an error")
    self:assertTrue(
        string.find(err, "must be", 1, true) ~= nil,
        "error message should describe the valid systems")
end

function suite:test_unknownUnit_raisesError()
    local ok, err = pcall(uc.switchUnit, 1, "metric", "parsecs")
    self:assertFalse(ok, "unknown target unit should raise an error")
    self:assertTrue(
        string.find(err, "parsecs", 1, true) ~= nil,
        "error message should name the unrecognised unit")
end

function suite:test_suppressErrors_nonNumeric_returnsZero()
    local result = uc.switchUnit("banana", "metric", "feet", true)
    self:assertEquals(0, result,
        "non-numeric value with suppressErrors=true should return 0")
end

function suite:test_suppressErrors_unknownUnit_returnsZero()
    local result = uc.switchUnit(100, "metric", "parsecs", true)
    self:assertEquals(0, result,
        "unknown unit with suppressErrors=true should return 0")
end

-- ---------------------------------------------------------------------------
-- 9. Round-trip fidelity
-- ---------------------------------------------------------------------------

function suite:test_roundTrip_meters_feet()
    local imperial = uc.switchUnit(100, "metric",   "feet")
    local back     = uc.switchUnit(imperial, "imperial", "meters")
    assertClose(self, 100, back, "round-trip metres → feet → metres", 1e-3)
end

function suite:test_roundTrip_kg_lb()
    local imperial = uc.switchUnit(75, "metric",   "lb")
    local back     = uc.switchUnit(imperial, "imperial", "kg")
    assertClose(self, 75, back, "round-trip kg → lb → kg", 1e-3)
end

-- ---------------------------------------------------------------------------

return suite
