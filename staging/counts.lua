--[[raymarch
symbol = "number"
argument = "Text"
output = "show"

[commands.words]
description = "Count whitespace-separated words."
[commands.characters]
description = "Count Unicode code points, including whitespace."
[commands.bytes]
description = "Measure the UTF-8 byte length of text."
[commands.lines]
description = "Count lines including blank lines."
[commands.frequency]
description = "Show the most frequent whitespace-separated words, ignoring ASCII case."
]]

local function count(text, pattern)
    local total = 0
    for _ in text:gmatch(pattern) do total = total + 1 end
    return total
end

local function frequency(text)
    local totals, words = {}, {}
    for word in text:lower():gmatch("%S+") do
        if not totals[word] then words[#words+1] = word end
        totals[word] = (totals[word] or 0) + 1
    end
    table.sort(words, function(a, b)
        if totals[a] == totals[b] then return a < b end
        return totals[a] > totals[b]
    end)
    local rows = {}
    for i, word in ipairs(words) do rows[i] = totals[word] .. "  " .. word end
    return table.concat(rows, "\n")
end

return {
    words = function(text) return tostring(count(text, "%S+")) end,
    characters = function(text) return tostring(assert(utf8.len(text), "Invalid UTF-8")) end,
    bytes = function(text) return tostring(#text) end,
    lines = function(text)
        local breaks = count(text:gsub("\r\n", "\n"), "[\r\n]")
        return tostring(breaks + (text:find("[^\r\n]$") and 1 or 0))
    end,
    frequency = frequency,
}
