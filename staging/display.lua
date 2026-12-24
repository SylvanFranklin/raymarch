--[[raymarch
symbol = "display"
argument = "Pixel dimensions, e.g. 1920x1080"

[commands.aspect_ratio]
description = "Reduce pixel dimensions to a width-to-height ratio."
[commands.megapixels]
description = "Find an image or display resolution in megapixels."
[commands.pixel_density]
description = "Calculate pixels per inch from resolution and screen size."
argument = "Dimensions and diagonal inches, e.g. 3840x2160 27"
[commands.scale_width]
description = "Scale to a new width while preserving aspect ratio."
argument = "Dimensions and target width, e.g. 1920x1080 1280"
[commands.scale_height]
description = "Scale to a new height while preserving aspect ratio."
argument = "Dimensions and target height, e.g. 1920x1080 720"
]]

local function dimensions(q, needs_target)
    local w, h, extra = q:gsub("×", "x"):match("^%s*(%d+)%s*[xX:]%s*(%d+)(.-)%s*$")
    w, h = tonumber(w), tonumber(h)
    assert(w and w > 0 and h > 0 and w <= 1e9 and h <= 1e9, "Enter dimensions like 1920x1080")
    if not needs_target then
        assert(extra == "", "Enter width and height only")
        return w, h
    end
    local target = tonumber((extra:match("^%s+([%d%.]+)$")))
    assert(target and target > 0 and target <= 1e9, "Add a positive target value after the dimensions")
    return w, h, target
end

local function scale(width)
    return function(q)
        local w, h, target = dimensions(q, true)
        assert(math.tointeger(target), "Target size must be a whole number of pixels")
        local ratio = target / (width and w or h)
        local x, y = math.max(1, math.floor(w * ratio + 0.5)), math.max(1, math.floor(h * ratio + 0.5))
        return string.format("%dx%d", x, y)
    end
end

return {
    aspect_ratio = function(q)
        local w, h = dimensions(q)
        local a, b = w, h
        while b ~= 0 do a, b = b, a % b end
        return string.format("%d:%d", w // a, h // a)
    end,
    megapixels = function(q)
        local w, h = dimensions(q)
        return string.format("%.8g MP", w * h / 1e6)
    end,
    pixel_density = function(q)
        local w, h, inches = dimensions(q, true)
        return string.format("%.2f ppi", math.sqrt(w^2 + h^2) / inches)
    end,
    scale_width = scale(true),
    scale_height = scale(false),
}
