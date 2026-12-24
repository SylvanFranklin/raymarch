-- Exercise the runner with in-memory fixtures so this suite works with empty staging.
local function run(id, source)
    local vars = {
        RAYMARCH_LUA_FILE = "/tmp/example.lua",
        RAYMARCH_COMMAND_ID = id,
        RAYMARCH_QUERY = "hello",
    }
    local output
    local env = setmetatable({
        os = {getenv = function(name) return vars[name] end},
        io = {read = function() return source end, write = function(text) output = text end},
        package = {path = package.path},
    }, {__index = _G})
    assert(loadfile("lua/runner.lua", "t", env))()
    return output
end

assert(run("script:lua:example", "return raymarch.query") == "hello")
local plugin = "return {echo = function(q, api) return api.id .. ' ' .. q end}"
for _, id in ipairs({"staging:example:echo", "plugin:example:echo"}) do
    assert(run(id, plugin) == id .. " hello")
end
