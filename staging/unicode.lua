--[[raymarch
symbol = "character.cursor.ibeam"
argument = "Text"
output = "copy"

[commands.codepoints]
description = "Convert text to Unicode code points in U+ notation."
[commands.from_codepoints]
argument = "Code points such as U+0041 U+1F680"
description = "Convert space-separated hexadecimal Unicode code points into text."
[commands.bytes]
description = "Copy UTF-8 bytes in hexadecimal."
[commands.from_bytes]
argument = "UTF-8 bytes such as 41 F0 9F 9A 80"
description = "Decode UTF-8 bytes written in hexadecimal."
[commands.utf16]
description = "Copy a sequence of UTF-16 escapes for source code, including surrogate pairs."
]]

local function from_codepoints(text)
    local result = {}
    for token in text:gmatch("%S+") do
        local hex = token:gsub("^[uU]%+", "")
        assert(#hex <= 6 and hex:match("^%x+$"), "Expected a hex code point such as U+1F680")
        local code = tonumber(hex, 16)
        assert(code <= 0x10FFFF and (code < 0xD800 or code > 0xDFFF), "Invalid Unicode scalar")
        result[#result+1] = utf8.char(code)
    end
    return table.concat(result)
end

local function from_bytes(text)
    local hex = text:gsub("%s", "")
    assert(#hex % 2 == 0 and not hex:find("%X"), "Expected pairs of hexadecimal digits")
    local result = hex:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end)
    assert(utf8.len(result), "Invalid UTF-8 bytes")
    return result
end

local function scalars(text, separator, format)
    local parts = {}
    for _, code in utf8.codes(text) do parts[#parts+1] = format(code) end
    return table.concat(parts, separator)
end

return {
    codepoints = function(text)
        return scalars(text, " ", function(code) return string.format("U+%04X", code) end)
    end,
    from_codepoints = from_codepoints,
    bytes = function(text)
        local parts = {}
        for i = 1, #text do parts[i] = string.format("%02X", text:byte(i)) end
        return table.concat(parts, " ")
    end,
    from_bytes = from_bytes,
    utf16 = function(text)
        return scalars(text, "", function(code)
            if code < 0x10000 then return string.format("\\u%04X", code) end
            local pair = code - 0x10000
            return string.format("\\u%04X\\u%04X", 0xD800 + pair // 1024, 0xDC00 + pair % 1024)
        end)
    end,
}
