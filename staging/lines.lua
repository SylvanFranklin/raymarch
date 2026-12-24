--[[raymarch
symbol = "list.bullet"
argument = "Lines of text"
output = "copy"

[commands.sort]
description = "Sort lines in ascending byte order."
[commands.unique]
description = "Keep the first occurrence of each distinct line."
[commands.reverse]
description = "Reverse the order of lines."
[commands.nonempty]
description = "Remove blank and whitespace-only lines."
[commands.number]
description = "Number lines starting at one."
]]

-- Preserve whether the input ended with a line break.
local function transform(edit)
    return function(text)
        text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
        if text == "" then return "" end
        local terminated = text:sub(-1) == "\n"
        if not terminated then text = text .. "\n" end
        local lines = {}
        for line in text:gmatch("([^\n]*)\n") do lines[#lines+1] = line end
        local result = edit(lines)
        return table.concat(result, "\n") .. (terminated and #result > 0 and "\n" or "")
    end
end

local function keep(lines, predicate)
    local result = {}
    for _, line in ipairs(lines) do
        if predicate(line) then result[#result+1] = line end
    end
    return result
end

return {
    sort = transform(function(lines)
        table.sort(lines)
        return lines
    end),
    unique = transform(function(lines)
        local seen = {}
        return keep(lines, function(line)
            if seen[line] then return false end
            seen[line] = true
            return true
        end)
    end),
    reverse = transform(function(lines)
        local result = {}
        for i = #lines, 1, -1 do result[#result+1] = lines[i] end
        return result
    end),
    nonempty = transform(function(lines)
        return keep(lines, function(line) return line:find("%S") end)
    end),
    number = transform(function(lines)
        for i, line in ipairs(lines) do lines[i] = i .. ". " .. line end
        return lines
    end),
}
