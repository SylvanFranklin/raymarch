-- Self-contained Lua 5.4 tests for plugins/taskwarrior.lua and lua/runner.lua.
local function run_runner(env, stdin_file)
    local parts = {}
    for k, v in pairs(env) do
        parts[#parts + 1] = k .. "='" .. tostring(v):gsub("'", "'\\''") .. "'"
    end
    local cmd = table.concat(parts, " ") .. " lua5.4 lua/runner.lua < '" .. stdin_file .. "'"
    local h = assert(io.popen(cmd, "r"))
    local out = h:read("a")
    local ok, reason, code = h:close()
    return ok, out, tostring(reason) .. " " .. tostring(code)
end

-- 1. Syntax check through runner.lua (RAYMARCH_CHECK=1).
local ok, out, err = run_runner({
    RAYMARCH_LUA_FILE = "plugins/taskwarrior.lua",
    RAYMARCH_COMMAND_ID = "plugin:taskwarrior:list",
    RAYMARCH_CHECK = "1",
}, "plugins/taskwarrior.lua")
assert(ok, "RAYMARCH_CHECK failed: " .. tostring(err))
assert(out == "", "RAYMARCH_CHECK must not emit output")

-- 2. Direct unit tests with stubbed api.exec (no side effects).
local plugin = assert(dofile("plugins/taskwarrior.lua"))
local last_argv
local stub_output = [[
[
  {"id":2,"uuid":"bbbbbbbb-2222-2222-2222-222222222222","description":"Second","urgency":1.5,"project":"home"},
  {"id":1,"uuid":"aaaaaaaa-1111-1111-1111-111111111111","description":"Pay \"rent\" \u00e9","urgency":8.2,"due":"20261231T235959Z"}
]
]]
local api = {
    exec = function(argv)
        last_argv = argv
        return stub_output
    end
}

local rows = plugin.list("", api)
assert(#rows == 2, "expected 2 rows")
assert(rows[1].label == "#1", "expected highest urgency first")
assert(rows[1].title == 'Pay "rent" é', "expected decoded JSON string + unicode")
assert(rows[1].detail == "due 2026-12-31", "expected formatted due date")
assert(#rows[1].actions == 5)
assert(rows[1].actions[1].title == "Done" and rows[1].actions[1].command == "plugin:taskwarrior:done" and rows[1].actions[1].query == "aaaaaaaa-1111-1111-1111-111111111111")
assert(rows[1].actions[2].title == "Delete" and rows[1].actions[2].command == "plugin:taskwarrior:delete" and rows[1].actions[2].query == "aaaaaaaa-1111-1111-1111-111111111111")
assert(rows[1].actions[4].copy == "aaaaaaaa-1111-1111-1111-111111111111")
assert(rows[2].label == "#2" and rows[2].detail == "home")
assert(last_argv[1] == "task" and last_argv[#last_argv] == "export")

local msg = plugin.add("  --weird +tag rc.foo=bar  ", api)
assert(msg == "Added task: --weird +tag rc.foo=bar")
assert(last_argv[#last_argv - 1] == "--" and last_argv[#last_argv] == "--weird +tag rc.foo=bar")

assert(plugin.done("42", api) == "Completed task 42")
assert(last_argv[#last_argv - 1] == "42" and last_argv[#last_argv] == "done")

assert(plugin.delete("aaaaaaaa-1111", api) == "Deleted task aaaaaaaa-1111")
assert(last_argv[#last_argv - 1] == "aaaaaaaa-1111" and last_argv[#last_argv] == "delete")

-- Reject empty and option/override-like targets.
for _, bad in ipairs({"", "   ", "-h", "rc.data.location=/tmp", "1;id"}) do
    local pok = pcall(plugin.done, bad, api)
    assert(not pok, "expected rejection for: " .. bad)
end

-- Empty export output returns an empty list.
stub_output = ""
assert(#plugin.list("", api) == 0)

-- 3. End-to-end runner.lua encode_items check using a temporary fake `task` on PATH.
local tmp = assert(io.popen("mktemp -d", "r")):read("l")
local fake_task = tmp .. "/task"
local f = assert(io.open(fake_task, "w"))
f:write('#!/bin/sh\necho \'[{"id":7,"uuid":"u7","description":"Test\\nline","urgency":2.0}]\'\n')
f:close()
assert(os.execute("chmod +x '" .. fake_task .. "'"))

local ok2, json_out, err2 = run_runner({
    RAYMARCH_LUA_FILE = "plugins/taskwarrior.lua",
    RAYMARCH_COMMAND_ID = "plugin:taskwarrior:list",
    RAYMARCH_ITEMS = "1",
    PATH = tmp .. ":" .. (os.getenv("PATH") or ""),
    TASKRC = tmp .. "/missing.taskrc",
}, "plugins/taskwarrior.lua")
assert(os.execute("rm -rf '" .. tmp .. "'"))
assert(ok2, "runner items call failed: " .. tostring(err2))
assert(json_out:find('"label":"#7"', 1, true), "expected #7 label in JSON: " .. json_out)
assert(json_out:find('"title":"Test\\u000aline"', 1, true), "expected escaped newline in JSON: " .. json_out)
assert(json_out:find('"title":"Done","command":"plugin:taskwarrior:done","query":"u7"', 1, true), "expected Done action in JSON: " .. json_out)
assert(json_out:find('"title":"Delete","command":"plugin:taskwarrior:delete","query":"u7"', 1, true), "expected Delete action in JSON: " .. json_out)
assert(json_out:find('"title":"Copy UUID","copy":"u7"', 1, true), "expected Copy UUID action in JSON: " .. json_out)

print("taskwarrior Lua tests passed")
