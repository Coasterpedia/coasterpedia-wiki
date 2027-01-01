-- Module:UnitConverter
-- Converts values between metric and imperial units.
-- Public entry point: switchUnit(value, currently, to [, suppressErrors])
--   'currently' defaults to "metric" when nil or empty.

local p = {}

-- Conversion factors: all defined as (imperial = metric * factor)
-- i.e. to go metric -> imperial: multiply by factor
--      to go imperial -> metric: divide by factor
local conversions = {
    -- length
    meters  = { imperial = "feet",   factor = 3.28084  },
    feet    = { imperial = "feet",   factor = 3.28084  },  -- alias for lookup
    km      = { imperial = "miles",  factor = 0.621371 },
    miles   = { imperial = "miles",  factor = 0.621371 },
    cm      = { imperial = "inches", factor = 0.393701 },
    inches  = { imperial = "inches", factor = 0.393701 },
    -- speed
    ["km/h"] = { imperial = "mph",  factor = 0.621371 },
    mph      = { imperial = "mph",  factor = 0.621371 },
    -- mass
    kg      = { imperial = "lb",    factor = 2.20462  },
    lb      = { imperial = "lb",    factor = 2.20462  },
}

-- Maps each unit string to its system ("metric" or "imperial")
local unitSystem = {
    meters  = "metric",
    km      = "metric",
    ["km/h"] = "metric",
    cm      = "metric",
    kg      = "metric",
    feet    = "imperial",
    miles   = "imperial",
    mph     = "imperial",
    inches  = "imperial",
    lb      = "imperial",
}

-- Maps each imperial unit back to its canonical metric counterpart
local toMetric = {
    feet   = "meters",
    miles  = "km",
    mph    = "km/h",
    inches = "cm",
    lb     = "kg",
}

--- Normalise the 'currently' argument: nil/empty/whitespace-only → "metric".
local function resolveSystem(currently)
    if currently == nil then return "metric" end
    local s = mw.ustring.lower(mw.text.trim(currently))
    if s == "" then return "metric" end
    return s
end

--- Convert a value between metric and imperial units.
-- @param value         (number|string) The numeric value to convert.
-- @param currently     (string|nil) The system the value is currently in:
--                      "metric" or "imperial". Defaults to "metric" if nil or empty.
-- @param to            (string) The target unit (e.g. "feet", "km", "mph", "lb").
-- @param suppressErrors (boolean|nil) If true, return 0 instead of raising errors.
-- @return              (number) The converted (or original) value, or 0 on error
--                      when suppressErrors is true.
function p.switchUnit(value, currently, to, suppressErrors)
    -- Inner function containing all logic so it can be wrapped in pcall.
    local function convert()
        local rawValue = value
        value     = tonumber(value)
        currently = resolveSystem(currently)
        to        = mw.text.trim(to or "")

        -- nil or empty value: return the original input unchanged.
        if rawValue == nil or (type(rawValue) == "string" and mw.text.trim(rawValue) == "") then
            return rawValue
        end

        if value == nil then
            error("UnitConverter: 'value' must be a number.")
        end

        if currently ~= "metric" and currently ~= "imperial" then
            error("UnitConverter: 'currently' must be \"metric\" or \"imperial\", got: " .. currently)
        end

        local targetSystem = unitSystem[to]
        if targetSystem == nil then
            error("UnitConverter: unrecognised unit \"" .. to .. "\".")
        end

        local conv = conversions[to]
        if conv == nil then
            error("UnitConverter: no conversion rule for unit \"" .. to .. "\".")
        end

        -- Target unit is already in the same system as the input: return as-is.
        if targetSystem == currently then
            return value
        end

        -- Perform the conversion.
        if currently == "metric" then
            return value * conv.factor   -- metric → imperial
        else
            return value / conv.factor   -- imperial → metric
        end
    end

    if suppressErrors then
        local ok, result = pcall(convert)
        if ok then return result end
        return 0
    else
        return convert()
    end
end

--- Template-facing wrapper so the function can be called from wikitext via
--- {{#invoke:UnitConverter|convert|45|metric|miles}}
-- Positional args: value, currently, to, suppressErrors
-- Named args:      value=, currently=, to=, suppressErrors=
function p.convert(frame)
    local args          = frame.args
    local value         = args[1] or args.value
    local current       = args[2] or args.currently   -- nil/empty → metric
    local to            = args[3] or args.to
    local suppress      = args[4] or args.suppressErrors

    -- Accept "true", "1", "yes" (case-insensitive) as truthy for suppressErrors.
    local suppressBool  = false
    if suppress then
        local s = mw.ustring.lower(mw.text.trim(suppress))
        suppressBool = (s == "true" or s == "1" or s == "yes")
    end

    local result = p.switchUnit(value, current, to, suppressBool)

    -- If value was nil or empty, return it as-is (no numeric formatting).
    if result == nil or result == "" then
        return result
    end

    -- Round to up to 4 decimal places, stripping trailing zeros.
    return tostring(tonumber(string.format("%.4f", result)))
end

return p
