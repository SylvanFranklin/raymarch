--[[raymarch
symbol = "externaldrive"
argument = "Size in B, KB, MB, GB, TB, KiB, MiB, GiB or TiB"

[commands.bytes]
description = "Convert a file size to bytes."
[commands.decimal]
description = "Show a file size in decimal storage units."
[commands.binary]
description = "Show a file size in binary storage units."
[commands.download_time]
description = "Estimate transfer time for a file size and speed in megabits per second."
argument = "File size and Mbps, e.g. 1.5 GB 100"
[commands.bitrate]
description = "Calculate average megabits per second from file size and duration."
argument = "File size and seconds, e.g. 100 MB 90"
]]

local prefixes = {"K", "M", "G", "T"}
local factors = {B = 1.0}
for i, p in ipairs(prefixes) do
    factors[p .. "B"] = 1000^i
    factors[p .. "IB"] = 1024^i
end

local function bytes(q)
    local value, unit = q:upper():match("^%s*([%d%.]+)%s*(%a*)%s*$")
    local n = tonumber(value)
    local factor = factors[unit == "" and "B" or unit]
    assert(n and factor and n * factor < math.huge, "Enter a file size like 1.5 GB or 42 MiB")
    return n * factor
end

local function sizes(suffix)
    return function(q)
        local n, rows = bytes(q), {}
        for i, p in ipairs(prefixes) do
            local unit = p .. suffix
            rows[i] = string.format("%.10g %s", n / factors[unit:upper()], unit)
        end
        return rows
    end
end

-- Files are measured in bytes. One megabit is 125000 bytes.
local function rate(q)
    local size, value = q:match("^%s*(.-)%s+([%d%.]+)%s*$")
    local n = tonumber(value)
    assert(n and n > 0 and n < math.huge, "Enter a file size followed by a positive number")
    local result = bytes(size) / 125000 / n
    assert(result < math.huge, "Result outside numeric range")
    return result
end

return {
    bytes = function(q) return string.format("%.15g", bytes(q)) end,
    decimal = sizes("B"),
    binary = sizes("iB"),
    download_time = function(q)
        local s = math.ceil(rate(q))
        assert(math.tointeger(s), "Transfer too long")
        return string.format("%dh %02dm %02ds", s // 3600, s // 60 % 60, s % 60)
    end,
    bitrate = function(q) return string.format("%.10g Mbps", rate(q)) end,
}
