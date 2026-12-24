--[[raymarch
symbol = "folder"
argument = "File or directory path"
output = "copy"

[commands.basename]
description = "Copy the last component of a path."
[commands.parent]
description = "Copy the parent directory of a path."
[commands.stem]
description = "Copy the filename without its last extension."
[commands.extension]
description = "Copy the file extension without its leading dot."
[commands.normalize]
description = "Simplify slashes and dot segments without resolving symlinks or accessing files."
]]

local function basename(path)
    return path:gsub("/+$", ""):match("[^/]+$") or (path == "" and "." or "/")
end

local function split(path)
    local name = basename(path)
    local stem, extension = name:match("^(.+)%.([^.]+)$")
    return stem or name, extension or ""
end

local function normalize(path)
    local absolute = path:sub(1, 1) == "/"
    local parts = {}
    for part in path:gmatch("[^/]+") do
        if part == ".." then
            if #parts > 0 and parts[#parts] ~= ".." then
                parts[#parts] = nil
            elseif not absolute then
                parts[#parts+1] = part
            end
        elseif part ~= "." then
            parts[#parts+1] = part
        end
    end
    local joined = table.concat(parts, "/")
    if absolute then return "/" .. joined end
    return joined == "" and "." or joined
end

return {
    basename = basename,
    parent = function(path)
        local parent = path:gsub("/+$", ""):match("^(.*)/[^/]+$")
        if not parent then return path:match("^/") or "." end
        return parent:gsub("/+$", ""):match(".+") or "/"
    end,
    stem = function(path) return (split(path)) end,
    extension = function(path) return select(2, split(path)) end,
    normalize = normalize,
}
