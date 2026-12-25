# Raymarch

Command palette with Lua scripting.

```sh
brew tap sylvanfranklin/raymarch
brew trust sylvanfranklin/raymarch
brew install --cask raymarch
```

Save as `~/.config/raymarch/commands/slug.lua`:

```lua
--[[raymarch
name = "Copy Slug"
argument = "Text"
output = "copy"
]]
return raymarch.query:lower():gsub("[^a-z0-9]+", "-"):gsub("^%-", ""):gsub("%-$", "")
```

Press `⌥Space` and run **Copy Slug**.

[Examples](examples/lua/) · [Plugin guide](plugins/) · [Reference](docs/reference.md)

[Raymarch Cursor FX](https://github.com/SylvanFranklin/raymarch-cursor-fx) is an optional companion. [Enable its menu and bind individual effects](docs/reference.md#raymarch-cursor-fx).

[MIT](LICENSE)
