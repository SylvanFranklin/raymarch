--[[raymarch
symbol = "stopwatch"
argument = "Duration, e.g. 1h30m, 1:30:00 or 5400s"

[commands.seconds]
description = "Convert a duration to whole seconds."
[commands.clock]
description = "Format a duration as hours, minutes and seconds."
[commands.hours]
description = "Convert a duration to decimal hours."
[commands.iso8601]
description = "Copy a duration in ISO 8601 format."
output = "copy"
[commands.sum]
description = "Add a list of durations and show total elapsed time."
argument = "Durations separated by spaces, e.g. 15m 1:20:30 20s"
]]

local units = {d = 86400.0, h = 3600.0, m = 60.0, s = 1.0}
local function seconds(q)
    q = q:lower():match("^%s*(.-)%s*$")
    local h, m, s = q:match("^(%d+):(%d%d):(%d%d)$")
    if not h then m, s = q:match("^(%d+):(%d%d)$") end
    if m then
        assert(tonumber(s) < 60 and (not h or tonumber(m) < 60), "Enter H:MM:SS or M:SS")
        return 3600.0 * (tonumber(h) or 0) + 60.0 * tonumber(m) + tonumber(s)
    end
    if q:match("^%d+$") then return tonumber(q) end
    local total, i = 0.0, 1
    repeat
        local value, unit, next_i = q:match("^(%d+)([dhms])%s*()", i)
        assert(value, "Enter seconds, H:MM:SS or a duration like 1h30m")
        total = total + tonumber(value) * units[unit]
        i = next_i
    until i > #q
    return total
end

local function parse(q)
    local n = seconds(q)
    assert(n <= 2^53 - 1, "Duration too long")
    return math.tointeger(n)
end

local function clock(n)
    return string.format("%d:%02d:%02d", n // 3600, n // 60 % 60, n % 60)
end

return {
    seconds = function(q) return tostring(parse(q)) end,
    clock = function(q) return clock(parse(q)) end,
    hours = function(q) return string.format("%.12g", parse(q) / 3600) end,
    iso8601 = function(q)
        local n = parse(q)
        return string.format("PT%dH%dM%dS", n // 3600, n // 60 % 60, n % 60)
    end,
    sum = function(q)
        assert(q:find("%S"), "Enter durations separated by spaces")
        local total = 0
        for part in q:gmatch("%S+") do
            total = total + parse(part)
            assert(total <= 2^53 - 1, "Duration too long")
        end
        return clock(total)
    end,
}
