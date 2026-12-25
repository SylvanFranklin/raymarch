<p align="center">
  <a href="#install"><img src="assets/icons/eye_crimson.svg" width="64" alt="Raymarch"></a>&nbsp;
  <a href="https://github.com/SylvanFranklin/raymarch-transcribe"><img src="assets/icons/transcribe.svg" width="64" alt="Raymarch Transcribe"></a>&nbsp;
  <a href="https://github.com/SylvanFranklin/raymarch-cursor-fx"><img src="assets/icons/cursor.svg" width="64" alt="Raymarch Cursor"></a>&nbsp;
  <a href="docs/reference.md#raymarch-vault"><img src="assets/icons/vault.svg" width="64" alt="Raymarch Vault"></a>
</p>
<h1 align="center">Raymarch</h1>
<p align="center">A macOS command palette written in Swift and Blood with Lua scripting.</p>

## Install

Choose one build. Both open with `⌥Space` and run the same Lua commands.

### Blood · Apple silicon

The Homebrew app includes the Blood search engine. You don’t need a separate compiler.

```sh
brew tap sylvanfranklin/raymarch
brew trust sylvanfranklin/raymarch
brew install --cask raymarch
```

### Swift · Apple silicon or Intel

With the Xcode Command Line Tools installed, build with Swift search and install into `~/Applications`.

```sh
git clone https://github.com/SylvanFranklin/raymarch.git
cd raymarch
make USE_BLOOD=0 install
```

## Write a Lua command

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
| <a href="https://github.com/SylvanFranklin/raymarch-transcribe"><img src="assets/icons/transcribe.svg" width="64" alt=""></a> | [Raymarch: Transcribe](https://github.com/SylvanFranklin/raymarch-transcribe) | Dictate on device with `transcribe:record`. |
| <a href="https://github.com/SylvanFranklin/raymarch-cursor-fx"><img src="assets/icons/cursor.svg" width="64" alt=""></a> | [Raymarch: Cursor](https://github.com/SylvanFranklin/raymarch-cursor-fx) | Choose Tentacle or another effect with `cursor:effects`. |
| <img src="assets/icons/vault.svg" width="64" alt=""> | [Raymarch: Vault](docs/reference.md#raymarch-vault) | Find a saved login with `passwords:search`. |

See the [installation and shortcut guide](docs/reference.md#raymarch-cursor-fx).
For development, `git submodule update --init --recursive` checks out the pinned
repositories. Each companion keeps its own Git history. Vault source is private.

[MIT](LICENSE)
