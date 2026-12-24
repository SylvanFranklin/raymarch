--[[raymarch
symbol = "number"
argument = "Integer, e.g. 42, 0x2A, 0b101010 or 0o52"

[commands.binary]
description = "Convert an integer to base two."
[commands.decimal]
description = "Convert a prefixed binary, hex or octal integer to decimal."
[commands.hex]
description = "Convert an integer to hexadecimal."
[commands.octal]
description = "Convert an integer to base eight."
[commands.roman]
description = "Convert an integer to Roman numerals."
argument = "Integer from 1 to 3999"
]]

local prefixes = {['0x'] = 16, ['0b'] = 2, ['0o'] = 8}
local function parse(q)
    local sign, digits = q:lower():match("^%s*([+-]?)(%x[%w]*)%s*$")
    assert(digits, "Enter an integer, optionally prefixed by 0x, 0o or 0b")
    local base = prefixes[digits:sub(1, 2)]
    if base then digits = digits:sub(3) else base = 10 end
    assert(#digits > 0, "Enter digits after the prefix")
    -- tonumber(text, base) wraps silently at the integer limit.
    local n = 0
    for digit in digits:gmatch(".") do
        local d = assert(tonumber(digit, base), "Invalid digit for base " .. base)
        assert(n <= (math.maxinteger - d) // base, "Integer too large")
        n = n * base + d
    end
    return sign == "-" and -n or n
end

local function encode(base)
    return function(q)
        local n = parse(q)
        local sign = n < 0 and "-" or ""
        n = math.abs(n)
        local digits = ""
        repeat
            digits = string.format("%X", n % base) .. digits
            n = n // base
        until n == 0
        return sign .. digits
    end
end

local roman = {
    {1000, "M"}, {900, "CM"}, {500, "D"}, {400, "CD"}, {100, "C"}, {90, "XC"}, {50, "L"},
    {40, "XL"}, {10, "X"}, {9, "IX"}, {5, "V"}, {4, "IV"}, {1, "I"},
}

return {
    binary = encode(2), decimal = encode(10), hex = encode(16), octal = encode(8),
    roman = function(q)
        local n = parse(q)
        assert(n > 0 and n < 4000, "Roman numerals support 1 to 3999")
        local text = ""
        for _, pair in ipairs(roman) do
            text = text .. pair[2]:rep(n // pair[1])
            n = n % pair[1]
        end
        return text
    end,
}
