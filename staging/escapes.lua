--[[raymarch
symbol = "textformat"
argument = "Literal text"
output = "copy"

[commands.shell]
description = "Quote text as one POSIX shell argument."
[commands.json]
description = "Quote text as a JSON string literal."
[commands.csv]
description = "Quote text as one CSV field and double nested quotes."
[commands.regex]
description = "Escape regular expression metacharacters for literal matching outside character classes."
[commands.lua]
description = "Quote text as a Lua string literal."
]]

local function json(text)
    local escaped = text:gsub('[%z\1-\31"\\]', function(character)
        if character == '"' or character == "\\" then return "\\" .. character end
        return string.format("\\u%04x", character:byte())
    end)
    return '"' .. escaped .. '"'
end

return {
    shell = function(text) return "'" .. text:gsub("'", "'\\''") .. "'" end,
    json = json,
    csv = function(text) return '"' .. text:gsub('"', '""') .. '"' end,
    regex = function(text) return (text:gsub("([\\%.%+%*%?%[%]%^%$%(%){}|])", "\\%1")) end,
    lua = function(text) return string.format("%q", text) end,
}
