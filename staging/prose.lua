--[[raymarch
symbol = "text.alignleft"
argument = "Text"
output = "copy"

[commands.single_line]
description = "Flatten whitespace and line breaks into single spaces."
[commands.unwrap]
description = "Join hard-wrapped lines while preserving paragraph breaks."
[commands.straighten]
description = "Replace curly quotation marks, dashes and ellipses with ASCII punctuation."
[commands.typeset]
description = "Replace three dots with an ellipsis and double hyphens with an em dash."
[commands.trim_lines]
description = "Strip spaces and tabs from both ends of each line."
]]

local function trim_lines(text)
    return (text:gsub("([^\r\n]+)", function(line)
        return line:gsub("^[ \t]+", ""):gsub("[ \t]+$", "")
    end))
end

local function unwrap(text)
    text = trim_lines(text):gsub("\r\n", "\n"):gsub("\r", "\n")
    return (text:gsub("()\n+()", function(start, after)
        if start == 1 or after > #text then return "" end
        return after - start == 1 and " " or "\n\n"
    end))
end

return {
    single_line = function(text)
        return (text:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
    end,
    unwrap = unwrap,
    straighten = function(text)
        return (text:gsub("‘", "'"):gsub("’", "'"):gsub("“", '"'):gsub("”", '"')
                    :gsub("–", "-"):gsub("—", "--"):gsub("…", "..."))
    end,
    typeset = function(text) return (text:gsub("%.%.%.", "…"):gsub("%-%-", "—")) end,
    trim_lines = trim_lines,
}
