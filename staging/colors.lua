--[[raymarch
symbol = "paintpalette"
argument = "Hex color, e.g. #29c or #2255ff"
output = "copy"

[commands.to_rgb]
description = "Copy a CSS rgb() color from hex."
[commands.to_hex]
description = "Copy a hex color from red, green and blue channels."
argument = "RGB channels, e.g. 34 85 255"
[commands.invert]
description = "Copy an inverted hex color."
[commands.contrast]
description = "Compare the contrast ratio of two hex colors."
argument = "Two hex colors, e.g. #123 #fff"
output = "show"
[commands.text_color]
description = "Copy black or white, whichever contrasts more with a background."
]]

local function rgb(q)
    local s = q:match("^%s*#?(%x+)%s*$")
    assert(s and (#s == 3 or #s == 6), "Enter #RGB or #RRGGBB")
    if #s == 3 then s = s:gsub(".", "%0%0") end
    return tonumber(s:sub(1, 2), 16), tonumber(s:sub(3, 4), 16), tonumber(s:sub(5, 6), 16)
end

local function hex(r, g, b)
    return string.format("#%02X%02X%02X", r, g, b)
end

local function linear(c)
    local v = c / 255
    if v <= 0.04045 then return v / 12.92 end
    return ((v + 0.055) / 1.055) ^ 2.4
end

local function luminance(q)
    local r, g, b = rgb(q)
    return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
end

return {
    to_rgb = function(q)
        return string.format("rgb(%d, %d, %d)", rgb(q))
    end,
    to_hex = function(q)
        local r, g, b = q:match("^%s*(%d+)[,%s]+(%d+)[,%s]+(%d+)%s*$")
        assert(r and tonumber(r) <= 255 and tonumber(g) <= 255 and tonumber(b) <= 255,
            "Enter three RGB values between 0 and 255")
        return hex(tonumber(r), tonumber(g), tonumber(b))
    end,
    invert = function(q)
        local r, g, b = rgb(q)
        return hex(255 - r, 255 - g, 255 - b)
    end,
    contrast = function(q)
        local a, b = q:match("^%s*(%S+)%s+(%S+)%s*$")
        assert(a, "Enter two hex colors")
        local x, y = luminance(a), luminance(b)
        return string.format("%.2f:1", (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05))
    end,
    text_color = function(q)
        local l = luminance(q) + 0.05
        return l / 0.05 >= 1.05 / l and "#000000" or "#FFFFFF"
    end,
}
