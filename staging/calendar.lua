--[[raymarch
symbol = "calendar"
argument = "Date as YYYY-MM-DD"

[commands.weekday]
description = "Find the day of the week for a date."
[commands.day_of_year]
description = "Find the ordinal day of the year, starting with January 1 as day one."
[commands.month_end]
description = "Find the last date in the same month."
[commands.add_days]
description = "Add or subtract calendar days from a date."
argument = "Date and number of days, e.g. 2024-03-01 -1"
[commands.days_between]
description = "Count signed days from the first date to the second."
argument = "Two dates, e.g. 2024-02-28 2024-03-01"
]]

local function date(q)
    local y, m, d = q:match("^%s*(%d%d%d%d)%-(%d%d)%-(%d%d)%s*$")
    assert(y, "Enter a date as YYYY-MM-DD")
    local t = os.date("*t", os.time{year = y, month = m, day = d, hour = 12})
    assert(t.year == tonumber(y) and t.month == tonumber(m) and t.day == tonumber(d), "Invalid date")
    return t
end

-- Count Gregorian days directly so daylight saving changes have no effect.
local function ordinal(t)
    local y = t.year - 1
    return 365 * y + y // 4 - y // 100 + y // 400 + t.yday
end

local function shifted(t, month, day)
    local stamp = os.time{year = t.year, month = month, day = day, hour = 12}
    return os.date("%Y-%m-%d", stamp)
end

return {
    weekday = function(q) return os.date("%A", os.time(date(q))) end,
    day_of_year = function(q) return tostring(date(q).yday) end,
    month_end = function(q)
        local t = date(q)
        return shifted(t, t.month + 1, 0)
    end,
    add_days = function(q)
        local start, days = q:match("^%s*(%S+)%s+([+-]?%d+)%s*$")
        assert(start and math.abs(tonumber(days) + 0.0) <= 3652059, "Enter a date and a day offset")
        local t = date(start)
        return shifted(t, t.month, t.day + tonumber(days))
    end,
    days_between = function(q)
        local a, b = q:match("^%s*(%S+)%s+(%S+)%s*$")
        assert(a, "Enter two dates separated by a space")
        return tostring(ordinal(date(b)) - ordinal(date(a)))
    end,
}
