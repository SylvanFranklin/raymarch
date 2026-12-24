--[[raymarch
symbol = "link"
argument = "URL"
output = "copy"

[commands.encode]
argument = "Text"
description = "Percent-encode a UTF-8 URL component."
[commands.decode]
argument = "Encoded text"
description = "Decode percent escapes in a URL component, preserving literal plus signs."
[commands.clean]
description = "Remove common tracking parameters while preserving other URL fields."
[commands.base]
description = "Remove the query string and fragment from a URL."
[commands.parameters]
description = "Show decoded form query parameters, one per line."
output = "show"
]]

local function decode(text)
    local result = text:gsub("%%(%x%x)", function(pair) return string.char(tonumber(pair, 16)) end)
    assert(utf8.len(result), "URL contains invalid UTF-8")
    return result
end

local function form_value(text)
    return decode((text:gsub("%+", " ")))
end

local function split(url)
    local address, fragment = url:match("^([^#]*)(.*)$")
    local base, query = address:match("^([^?]*)%?(.*)$")
    return base or address, query or "", fragment
end

local tracking = {fbclid=true, gclid=true, msclkid=true, mc_eid=true, mc_cid=true}

local function clean(url)
    local base, query, fragment = split(url)
    local keep, changed = {}, false
    for pair in query:gmatch("[^&]+") do
        local key = form_value(pair:match("^[^=]*")):lower()
        if tracking[key] or key:find("^utm_") then changed = true
        else keep[#keep+1] = pair end
    end
    if not changed then return url end
    return base .. (#keep > 0 and "?" .. table.concat(keep, "&") or "") .. fragment
end

return {
    encode = function(text)
        return (text:gsub("[^%w._~-]", function(byte) return string.format("%%%02X", byte:byte()) end))
    end,
    decode = decode,
    clean = clean,
    base = function(url) return (split(url)) end,
    parameters = function(url)
        local _, query = split(url)
        local rows = {}
        for pair in query:gmatch("[^&]+") do
            local key, value = pair:match("^([^=]*)=?(.*)$")
            rows[#rows+1] = form_value(key) .. " = " .. form_value(value)
        end
        return table.concat(rows, "\n")
    end,
}
