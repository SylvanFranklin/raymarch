<img src="assets/icons/eye_dark.svg" width="88" alt="">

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

## Companions

| | Project | Try it |
| --- | --- | --- |
| <img src="assets/icons/transcribe.svg" width="44" alt=""> | [Raymarch: Transcribe](extensions/transcribe) | Dictate on device with `transcribe:record`. |
| <img src="assets/icons/cursor.svg" width="44" alt=""> | [Raymarch: Cursor](extensions/cursor-fx) | Choose Tentacle or another effect with `cursor:effects`. |
| <img src="assets/icons/vault.svg" width="44" alt=""> | [Raymarch: Vault](docs/reference.md#raymarch-vault) | Find a saved login with `passwords:search`. |

See the [installation and shortcut guide](docs/reference.md#raymarch-cursor-fx).
For development, `git submodule update --init --recursive` checks out the pinned
repositories. Each companion keeps its own Git history. Vault source is private.

[MIT](LICENSE)
