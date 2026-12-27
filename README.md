<p align="center">
  <img src="assets/icons/eye_dark.png" width="64" alt="Raymarch in dark">&nbsp;
  <img src="assets/icons/eye_green.png" width="64" alt="Raymarch in green">&nbsp;
  <img src="assets/icons/eye_crimson.png" width="64" alt="Raymarch in crimson">
</p>
<h1 align="center">Raymarch</h1>
<p align="center">A macOS command palette written in Swift and Blood with Lua scripting.</p>

## Install

On macOS, both builds open with `⌥Space` and run the same Lua commands.
For the experimental Blood port, see [Linux](#linux).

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

### Linux

**Experimental and untested on physical Linux desktops.** We’ve checked
X11 and Wayland in Linux virtual machines. The Blood port omits Lua
commands and macOS plugins.

Clone the `port/linux-blood` branch from either mirror.

**GitHub**

```sh
git clone --branch port/linux-blood --single-branch https://github.com/SylvanFranklin/raymarch.git raymarch-linux
cd raymarch-linux
```

**Tangled**

```sh
git clone --branch port/linux-blood --single-branch https://knot1.tangled.sh/sylvan.tngl.sh/raymarch raymarch-linux
cd raymarch-linux
```

Follow the Linux dependency instructions on [GitHub](https://github.com/SylvanFranklin/raymarch/tree/port/linux-blood#linux-dependencies)
or [Tangled](https://tangled.org/sylvan.tngl.sh/raymarch/tree/port%2Flinux-blood#linux-dependencies).
They cover Blood 0.0.25, Clang 19+, wgpu-native v29, Vulkan and the Debian 13
packages. Then build and launch Raymarch from the checkout.

```sh
blood pkg fetch
blood build --release -o ./raymarch
./raymarch --check
mkdir -p "$HOME/.local/bin"
install -m 755 ./raymarch "$HOME/.local/bin/raymarch"
"$HOME/.local/bin/raymarch" --show
```

Bind `/home/me/.local/bin/raymarch --toggle` to a desktop shortcut, replacing
`/home/me` with your home directory. Escape hides the palette. Ctrl-Q quits.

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
| <img src="assets/icons/hemogram.svg" width="64" alt=""> | [Raymarch: Hemogram](docs/reference.md#raymarch-hemogram) | Audit apps, memory, core clocks and the battery with `hemogram:open`. |

See the [installation and shortcut guide](docs/reference.md#raymarch-cursor-fx).
Hemogram is part of the Homebrew app. For development,
`git submodule update --init extensions/transcribe extensions/cursor-fx` checks out the pinned
repositories. Each companion keeps its own Git history. Vault and Hemogram source is private.

[MIT](LICENSE)
