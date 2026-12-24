--[[raymarch
symbol = "clock"
output = "copy"

[commands.utc]
description = "Copy the current UTC time in ISO 8601 format."
[commands.local_time]
description = "Copy the local date, time and time zone."
[commands.unix]
description = "Copy the current Unix timestamp in seconds."
[commands.from_unix]
description = "Show the local and UTC times for a Unix timestamp."
argument = "Unix seconds, e.g. 1704067200"
output = "show"
[commands.to_unix]
description = "Copy the Unix timestamp of a local date and time."
argument = "Local time as YYYY-MM-DD HH:MM:SS"
]]

local function utc(t)
    return os.date("!%Y-%m-%dT%H:%M:%SZ", t)
end

local function local_time(t)
    return os.date("%Y-%m-%d %H:%M:%S %Z", t)
end

return {
    utc = function() return utc() end,
    local_time = function() return local_time() end,
    unix = function() return tostring(os.time()) end,
    from_unix = function(q)
        local t = math.tointeger(q)
        assert(t and t >= -62135596800 and t <= 253402300799, "Enter Unix seconds for years 0001–9999")
        return {local_time(t), utc(t)}
    end,
    to_unix = function(q)
        local year, month, day, hour, min, sec = q:match(
            "^%s*(%d%d%d%d)%-(%d%d)%-(%d%d)[T ](%d%d):(%d%d):(%d%d)%s*$")
        assert(year, "Enter YYYY-MM-DD HH:MM:SS in local time")
        local t = os.time{year = year, month = month, day = day, hour = hour, min = min, sec = sec}
        -- os.time may silently normalize impossible dates or a skipped hour.
        assert(os.date("%Y%m%d%H%M%S", t) == year .. month .. day .. hour .. min .. sec,
            "This local date or time does not exist")
        return tostring(t)
    end,
}
