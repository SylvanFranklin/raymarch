-- Out-of-process Lua API shared by standalone scripts and multi-command plugins.
local path = os.getenv("RAYMARCH_LUA_FILE")
local dir = path:match("^(.*)/")
package.path = dir .. "/?.lua;" .. dir .. "/?/init.lua;" .. package.path
local id = assert(os.getenv("RAYMARCH_COMMAND_ID"))
local scope, plugin, command = id:match("^(%w+):([^:]+):([^:]+)$")
if scope ~= "staging" and scope ~= "plugin" then plugin, command = nil, nil end
raymarch = {
    id = id, plugin = plugin, command = command,
    query = os.getenv("RAYMARCH_QUERY"), directory = dir
}

-- Quote each argument as one literal shell word, including embedded newlines.
local function word(s)
    assert(type(s) == "string" and not s:find("%z"), "expected a string without NUL")
    return "'" .. s:gsub("'", "'\\''") .. "'"
end
function raymarch.exec(argv)
    assert(type(argv) == "table" and #argv > 0, "expected a command and arguments")
    local words = {}
    for i, arg in ipairs(argv) do words[i] = word(arg) end
    local stream = assert(io.popen(table.concat(words, " "), "r"))
    local text = stream:read("a")
    local ok, reason, code = stream:close()
    if not ok then return nil, reason .. " " .. code, text end
    return text
end
function raymarch.open(target)
    return raymarch.exec({"/usr/bin/open", "--", target})
end
raymarch.clipboard = {
    read = function() return raymarch.exec({"/usr/bin/pbpaste"}) end,
    write = function(text)
        local stream = assert(io.popen("/usr/bin/pbcopy", "w"))
        assert(stream:write(text))
        return stream:close()
    end
}

local function encode_items(result)
    local function quote(s)
        assert(type(s) == "string", "item fields must be strings")
        return '"' .. s:gsub('[%c"\\]', function(c)
            return string.format("\\u%04x", string.byte(c))
        end) .. '"'
    end
    local rows = {}
    for i, item in ipairs(result) do
        local fields = {}
        for _, key in ipairs({"title", "label", "detail", "url", "symbol"}) do
            if item[key] then fields[#fields+1] = quote(key) .. ":" .. quote(item[key]) end
        end
        if item.actions then
            local actions = {}
            for j, action in ipairs(item.actions) do
                local parts = {}
                for _, key in ipairs({"title", "url", "copy"}) do
                    if action[key] then parts[#parts+1] = quote(key) .. ":" .. quote(action[key]) end
                end
                actions[j] = "{" .. table.concat(parts, ",") .. "}"
            end
            fields[#fields+1] = '"actions":[' .. table.concat(actions, ",") .. "]"
        end
        rows[i] = "{" .. table.concat(fields, ",") .. "}"
    end
    return "[" .. table.concat(rows, ",") .. "]"
end

-- stdin is the same snapshot whose metadata the launcher showed and confirmed.
local run = assert(load(io.read("*a"), "@" .. path, "t", _ENV))
if os.getenv("RAYMARCH_CHECK") == "1" then return end
local result = run(raymarch)
if command then
    assert(type(result) == "table" and type(result[command]) == "function",
        id .. " must export a function named " .. command)
    result = result[command](raymarch.query, raymarch)
end
if type(result) == "table" and os.getenv("RAYMARCH_ITEMS") == "1" then
    result = encode_items(result)
end
if type(result) == "table" then result = table.concat(result, "\n") end
if result ~= nil then io.write(result) end
