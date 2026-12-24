--[[raymarch
symbol = "textformat.abc"
argument = "Words or identifier"
output = "copy"

[commands.snake]
description = "Copy words as a snake_case identifier."
[commands.kebab]
description = "Copy words as a kebab-case slug."
[commands.constant]
description = "Copy words as an UPPER_CASE constant."
[commands.camel]
description = "Copy words as a camelCase variable."
[commands.pascal]
description = "Copy words as a PascalCase type name."
]]

-- Detect an acronym boundary in HTTPServer and a case change in getURL.
-- Lua's case conversion is ASCII only. Keep non-ASCII bytes intact.
local function identifier(text, separator, firstCapital)
    local split = text:gsub("(%u)(%u%l)", "%1 %2"):gsub("([%l%d])(%u)", "%1 %2")
    local words = {}
    for word in split:gmatch("[%w\128-\255]+") do
        local token = word:lower()
        if firstCapital and #words + 1 >= firstCapital then token = token:gsub("^%l", string.upper) end
        words[#words+1] = token
    end
    return table.concat(words, separator)
end

local function snake(text) return identifier(text, "_") end
return {
    snake = snake,
    kebab = function(text) return identifier(text, "-") end,
    constant = function(text) return snake(text):upper() end,
    camel = function(text) return identifier(text, "", 2) end,
    pascal = function(text) return identifier(text, "", 1) end,
}
