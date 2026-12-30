--[[raymarch
name = "Taskwarrior"
description = "Manage Taskwarrior tasks"
symbol = "checklist"

[commands.list]
name = "Tasks: List"
description = "List pending Taskwarrior tasks"
output = "items"

[commands.add]
name = "Tasks: Add"
description = "Add a new Taskwarrior task"
argument = "Task description"
output = "notify"

[commands.done]
name = "Tasks: Done"
description = "Mark a Taskwarrior task complete by ID or UUID"
argument = "Task ID or UUID"
output = "notify"

[commands.delete]
name = "Tasks: Delete"
description = "Delete a Taskwarrior task by ID or UUID"
argument = "Task ID or UUID"
output = "notify"
confirm = true
]]

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function file_exists(path)
    if not path or path == "" then return false end
    local f = io.open(path, "r")
    if f then f:close(); return true end
    return false
end

local function task_argv(args)
    local rc = os.getenv("TASKRC")
    if not rc or rc == "" then
        local home = os.getenv("HOME") or ""
        rc = home ~= "" and (home .. "/.taskrc") or ""
    end
    local argv = {"task"}
    if not file_exists(rc) then argv[#argv + 1] = "rc:/dev/null" end
    argv[#argv + 1] = "rc.confirmation=off"
    argv[#argv + 1] = "rc.verbose=nothing"
    for i = 1, #args do argv[#argv + 1] = args[i] end
    return argv
end

-- Minimal stdlib-only JSON decoder for `task export` output.
local function decode_json(src)
    local pos, len = 1, #src
    local function skip_ws()
        pos = src:find("[^ \t\r\n]", pos) or (len + 1)
    end
    local function fail(msg)
        error("invalid JSON at " .. pos .. ": " .. msg)
    end
    local function parse_string()
        pos = pos + 1
        local out = {}
        while pos <= len do
            local ch = src:sub(pos, pos)
            if ch == '"' then
                pos = pos + 1
                return table.concat(out)
            elseif ch == "\\" then
                pos = pos + 1
                local esc = src:sub(pos, pos)
                pos = pos + 1
                if esc == "u" then
                    local hex = src:sub(pos, pos + 3)
                    local code = tonumber(hex, 16)
                    if not code or #hex ~= 4 then fail("bad unicode escape") end
                    pos = pos + 4
                    if code >= 0xD800 and code <= 0xDBFF and src:sub(pos, pos + 1) == "\\u" then
                        local low = tonumber(src:sub(pos + 2, pos + 5), 16)
                        if low and low >= 0xDC00 and low <= 0xDFFF then
                            code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
                            pos = pos + 6
                        end
                    end
                    out[#out + 1] = utf8.char(code)
                else
                    local map = {['"'] = '"', ['\\'] = '\\', ['/'] = '/', b = '\b', f = '\f', n = '\n', r = '\r', t = '\t'}
                    if not map[esc] then fail("bad escape \\" .. esc) end
                    out[#out + 1] = map[esc]
                end
            else
                local next_special = src:find('["\\]', pos) or (len + 1)
                out[#out + 1] = src:sub(pos, next_special - 1)
                pos = next_special
            end
        end
        fail("unterminated string")
    end
    local parse_value
    local function parse_array()
        pos = pos + 1
        local arr = {}
        skip_ws()
        if src:sub(pos, pos) == "]" then pos = pos + 1; return arr end
        while true do
            arr[#arr + 1] = parse_value()
            skip_ws()
            local ch = src:sub(pos, pos)
            if ch == "]" then pos = pos + 1; return arr end
            if ch ~= "," then fail("expected ',' or ']'") end
            pos = pos + 1
            skip_ws()
        end
    end
    local function parse_object()
        pos = pos + 1
        local obj = {}
        skip_ws()
        if src:sub(pos, pos) == "}" then pos = pos + 1; return obj end
        while true do
            if src:sub(pos, pos) ~= '"' then fail("expected string key") end
            local key = parse_string()
            skip_ws()
            if src:sub(pos, pos) ~= ":" then fail("expected ':'") end
            pos = pos + 1
            skip_ws()
            obj[key] = parse_value()
            skip_ws()
            local ch = src:sub(pos, pos)
            if ch == "}" then pos = pos + 1; return obj end
            if ch ~= "," then fail("expected ',' or '}'") end
            pos = pos + 1
            skip_ws()
        end
    end
    parse_value = function()
        skip_ws()
        local ch = src:sub(pos, pos)
        if ch == '"' then return parse_string()
        elseif ch == "[" then return parse_array()
        elseif ch == "{" then return parse_object()
        elseif src:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif src:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif src:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
        else
            local num = src:match("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
            if not num or num == "" then fail("unexpected token") end
            local val = tonumber(num)
            if val == nil then fail("invalid number") end
            pos = pos + #num
            return val
        end
    end
    local result = parse_value()
    skip_ws()
    if pos <= len then fail("trailing content") end
    return result
end

local function format_due(raw)
    if type(raw) ~= "string" then return nil end
    local y, m, d = raw:match("^(%d%d%d%d)(%d%d)(%d%d)")
    if y then return y .. "-" .. m .. "-" .. d end
    return nil
end

local function validate_target(q)
    local token = trim(q)
    if token == "" then error("Provide a task ID or UUID") end
    -- Restrict to numeric IDs and hex/hyphen UUIDs (or short prefixes) so arguments cannot act as flags or rc overrides.
    if not token:match("^%d+$") and not token:match("^[0-9a-fA-F%-]+$") then
        error("Expected a numeric task ID or UUID")
    end
    if token:sub(1, 1) == "-" then error("Invalid task ID or UUID") end
    return token
end

local function run_task(api, args)
    local out, err = api.exec(task_argv(args))
    if out == nil then error("Taskwarrior failed: " .. tostring(err)) end
    return out
end

local function list_tasks(_, api)
    local raw = trim(run_task(api, {"status:pending", "export"}))
    if raw == "" then return {} end
    local tasks = decode_json(raw)
    if type(tasks) ~= "table" then error("Expected a JSON array from task export") end
    table.sort(tasks, function(a, b)
        local ua, ub = tonumber(a.urgency) or 0, tonumber(b.urgency) or 0
        if ua ~= ub then return ua > ub end
        return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
    end)
    local rows = {}
    for _, t in ipairs(tasks) do
        local id = tostring(math.floor(tonumber(t.id) or 0))
        local uuid = type(t.uuid) == "string" and t.uuid or ""
        local desc = type(t.description) == "string" and t.description or ""
        local parts = {}
        if type(t.project) == "string" and t.project ~= "" then parts[#parts + 1] = t.project end
        local due = format_due(t.due)
        if due then parts[#parts + 1] = "due " .. due end
        local target = uuid ~= "" and uuid or id
        rows[#rows + 1] = {
            title = desc,
            label = "#" .. id,
            detail = #parts > 0 and table.concat(parts, " · ") or "",
            symbol = "checklist",
            actions = {
                {title = "Done", command = "plugin:taskwarrior:done", query = target},
                {title = "Delete", command = "plugin:taskwarrior:delete", query = target},
                {title = "Copy ID", copy = id},
                {title = "Copy UUID", copy = uuid},
                {title = "Copy Description", copy = desc},
            },
        }
    end
    return rows
end

local function add_task(q, api)
    local text = trim(q)
    if text == "" then error("Task description cannot be empty") end
    if text:find("%z") then error("Task description cannot contain NUL") end
    run_task(api, {"add", "--", text})
    return "Added task: " .. text
end

local function mutate_task(op, verb, q, api)
    local token = validate_target(q)
    run_task(api, {token, op})
    return verb .. " task " .. token
end

return {
    list = list_tasks,
    add = add_task,
    done = function(q, api) return mutate_task("done", "Completed", q, api) end,
    delete = function(q, api) return mutate_task("delete", "Deleted", q, api) end,
}
