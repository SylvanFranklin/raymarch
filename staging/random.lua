--[[raymarch
symbol = "dice"

[commands.uuid]
description = "Generate a UUID using macOS and copy it."
output = "copy"
[commands.integer]
description = "Draw a random whole number between two inclusive bounds."
argument = "Minimum and maximum, e.g. 1 100"
[commands.dice]
description = "Roll dice and see the total and individual rolls."
argument = "Dice notation, e.g. 2d6 or d20"
[commands.choose]
description = "Pick one option from a comma-separated list."
argument = "Choices, e.g. tea, coffee, hot chocolate"
[commands.shuffle]
description = "Shuffle a list into a random order."
argument = "Comma-separated names or items"
]]

local function choices(q)
    local list = {}
    for option in q:gmatch("[^,]+") do
        local text = option:match("^%s*(.-)%s*$")
        if text ~= "" then list[#list + 1] = text end
    end
    assert(#list > 0, "Enter at least one option")
    return list
end

return {
    uuid = function()
        local text = assert(raymarch.exec({"/usr/bin/uuidgen"}))
        return assert(text:match("%S+"), "Unable to generate a UUID")
    end,
    integer = function(q)
        local a, b = q:match("^%s*([+-]?%d+)%s+([+-]?%d+)%s*$")
        local low, high = math.tointeger(a), math.tointeger(b)
        assert(low and high and low <= high, "Enter minimum and maximum integers")
        return tostring(math.random(low, high))
    end,
    dice = function(q)
        local n, sides = q:match("^%s*(%d*)[dD](%d+)%s*$")
        n, sides = tonumber(n == "" and "1" or n), tonumber(sides)
        assert(n and n >= 1 and n <= 100 and sides >= 1 and sides <= 1000000,
            "Use 1–100 dice with 1–1000000 sides each")
        local rolls, total = {}, 0
        for i = 1, n do
            rolls[i] = math.random(sides)
            total = total + rolls[i]
        end
        return {"Total " .. total, table.concat(rolls, " + ")}
    end,
    choose = function(q)
        local list = choices(q)
        return list[math.random(#list)]
    end,
    shuffle = function(q)
        local list = choices(q)
        for i = #list, 2, -1 do
            local j = math.random(i)
            list[i], list[j] = list[j], list[i]
        end
        return list
    end,
}
