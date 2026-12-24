--[[raymarch
symbol = "chart.bar"
argument = "Numbers separated by commas or spaces"

[commands.sum]
description = "Total a list of numbers."
[commands.mean]
description = "Find the arithmetic average."
[commands.median]
description = "Find the middle value after sorting numbers."
[commands.range]
description = "Show minimum, maximum and the difference between them."
[commands.stdev]
description = "Calculate the population standard deviation."
]]

local function numbers(q)
    local values = {}
    for token in q:gmatch("[^,%s]+") do
        local n = tonumber(token)
        assert(n and math.abs(n + 0.0) < math.huge, "Enter finite numbers separated by commas or spaces")
        values[#values + 1] = n + 0.0
    end
    assert(#values > 0, "Enter at least one number")
    return values
end

local function sum(values)
    local total = 0
    for _, n in ipairs(values) do total = total + n end
    return total
end

local function format(n)
    assert(math.abs(n) < math.huge, "Result outside numeric range")
    return string.format("%.12g", n)
end

return {
    sum = function(q) return format(sum(numbers(q))) end,
    mean = function(q)
        local values = numbers(q)
        return format(sum(values) / #values)
    end,
    median = function(q)
        local values = numbers(q)
        table.sort(values)
        local middle = (#values + 1) // 2
        if #values % 2 == 1 then return format(values[middle]) end
        return format((values[middle] + values[middle + 1]) / 2)
    end,
    range = function(q)
        local values = numbers(q)
        local low, high = values[1], values[1]
        for _, n in ipairs(values) do low, high = math.min(low, n), math.max(high, n) end
        return {"Min " .. format(low), "Max " .. format(high), "Range " .. format(high - low)}
    end,
    stdev = function(q)
        local values = numbers(q)
        local mean = sum(values) / #values
        local squared = 0
        for _, n in ipairs(values) do squared = squared + (n - mean)^2 end
        return format(math.sqrt(squared / #values))
    end,
}
