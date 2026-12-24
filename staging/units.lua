--[[raymarch
symbol = "ruler"

[commands.distance]
description = "Convert distances between metric and imperial units."
argument = "Distance in mm, cm, m, km, in, ft, yd or mi"
[commands.mass]
description = "Convert weights between metric units, ounces, pounds and stones."
argument = "Mass in mg, g, kg, oz, lb or st"
[commands.temperature]
description = "Convert Celsius, Fahrenheit and Kelvin temperatures."
argument = "Temperature, e.g. 72 F or 20°C"
[commands.speed]
description = "Compare speed in miles per hour, km/h, meters per second and knots."
argument = "Speed in mph, km/h, m/s or kn"
[commands.area]
description = "Convert square feet, metric areas, acres and hectares."
argument = "Area in m2, km2, ft2, ha or ac"
]]

local function measurement(q)
    local number, unit = q:lower():match("^%s*([+-]?[%d%.]+)%s*(%S+)%s*$")
    local n = tonumber(number)
    assert(n and math.abs(n + 0.0) < math.huge, "Enter a number followed by a unit")
    return n + 0.0, unit
end

-- Each factor converts one of the named units to its group's base unit.
local function convert(units)
    return function(q)
        local n, unit = measurement(q)
        local factor
        for _, pair in ipairs(units) do
            if pair[1] == unit then factor = pair[2] end
        end
        assert(factor, "Unknown unit: " .. unit)
        local rows = {}
        for i, pair in ipairs(units) do
            local result = n * (factor / pair[2])
            assert(math.abs(result) < math.huge, "Result outside numeric range")
            rows[i] = string.format("%.10g %s", result, pair[1])
        end
        return rows
    end
end

return {
    distance = convert{
        {"mm", 0.001}, {"cm", 0.01}, {"m", 1}, {"km", 1000},
        {"in", 0.0254}, {"ft", 0.3048}, {"yd", 0.9144}, {"mi", 1609.344},
    },
    mass = convert{
        {"mg", 0.000001}, {"g", 0.001}, {"kg", 1},
        {"oz", 0.028349523125}, {"lb", 0.45359237}, {"st", 6.35029318},
    },
    speed = convert{{"mph", 0.44704}, {"km/h", 1 / 3.6}, {"m/s", 1}, {"kn", 1852 / 3600}},
    area = convert{{"m2", 1}, {"km2", 1000000}, {"ft2", 0.3048^2}, {"ha", 10000}, {"ac", 4046.8564224}},
    temperature = function(q)
        local n, unit = measurement(q)
        unit = unit:gsub("^°", "")
        assert(unit == "f" or unit == "c" or unit == "k", "Use C, F or K")
        local c = unit == "f" and (n - 32) / 1.8 or unit == "k" and n - 273.15 or n
        assert(c >= -273.15, "Temperature below absolute zero")
        return {string.format("%.10g °C", c), string.format("%.10g °F", c * 1.8 + 32),
                string.format("%.10g K", c + 273.15)}
    end,
}
