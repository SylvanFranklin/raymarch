--[[raymarch
symbol = "text.quote"
argument = "Text"
output = "copy"

[commands.quote]
description = "Format a Markdown blockquote, including blank lines."
[commands.tasks]
description = "Make an unchecked Markdown task list from nonempty lines."
[commands.code]
description = "Wrap text in a Markdown inline code span."
[commands.fence]
description = "Wrap a snippet in a fenced Markdown code block."
[commands.bold]
description = "Wrap text in Markdown bold markers."
]]

-- Pick a delimiter longer than any run of backticks inside the snippet.
local function delimiter(text, minimum)
    local size = minimum
    for run in text:gmatch("`+") do size = math.max(size, #run + 1) end
    return ("`"):rep(size)
end

return {
    quote = function(text)
        local lines = text:gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("\n$", "")
        return "> " .. lines:gsub("\n", "\n> ")
    end,
    tasks = function(text)
        local tasks = {}
        for line in text:gmatch("[^\r\n]+") do
            if line:find("%S") then tasks[#tasks+1] = "- [ ] " .. line end
        end
        return table.concat(tasks, "\n")
    end,
    code = function(text)
        local ticks = delimiter(text, 1)
        if text:find("^`") or text:find("`$") or (text:find("^ .* $") and text:find("%S")) then
            text = " " .. text .. " "
        end
        return ticks .. text .. ticks
    end,
    fence = function(text)
        local ticks = delimiter(text, 3)
        if text:sub(-1) ~= "\n" then text = text .. "\n" end
        return ticks .. "\n" .. text .. ticks
    end,
    bold = function(text) return "**" .. text .. "**" end,
}
