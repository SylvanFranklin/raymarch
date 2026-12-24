--[[raymarch
symbol = "chevron.left.forwardslash.chevron.right"
argument = "Text"
output = "copy"

[commands.escape]
description = "Escape HTML angle brackets, ampersands and quotes."
[commands.unescape]
description = "Decode numeric HTML references and the five common XML entities."
[commands.paragraph]
description = "Wrap escaped text in an HTML paragraph."
[commands.list]
description = "Build an HTML unordered list from nonempty lines."
[commands.preformatted]
description = "Format a code snippet for an HTML preformatted block."
]]

local entities = {["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;", ["'"] = "&apos;"}
local decoded = {}
for character, entity in pairs(entities) do decoded[entity] = character end

local function escape(text)
    return (text:gsub("[&<>\"']", entities))
end

-- Decode once so that &amp;lt; becomes &lt;.
local function unescape(text)
    return (text:gsub("&#?%w+;", function(entity)
        if decoded[entity] then return decoded[entity] end
        local hex = entity:match("^&#[xX](%x+);$")
        local decimal = entity:match("^&#(%d+);$")
        local code = decimal and tonumber(decimal)
        if hex then
            hex = hex:gsub("^0+", "")
            if #hex <= 6 then code = tonumber(hex, 16) end
        end
        if code and code > 0 and code <= 0x10FFFF and (code < 0xD800 or code > 0xDFFF) then
            return utf8.char(code)
        end
        return entity
    end))
end

return {
    escape = escape,
    unescape = unescape,
    paragraph = function(text) return "<p>" .. escape(text) .. "</p>" end,
    list = function(text)
        local rows = {"<ul>"}
        for line in text:gmatch("[^\r\n]+") do
            if line:find("%S") then rows[#rows+1] = "  <li>" .. escape(line) .. "</li>" end
        end
        rows[#rows+1] = "</ul>"
        return table.concat(rows, "\n")
    end,
    preformatted = function(text) return "<pre><code>" .. escape(text) .. "</code></pre>" end,
}
