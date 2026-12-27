<p align="center">
  <img src="assets/icons/eye_dark.png" width="64" alt="Raymarch in dark">&nbsp;
  <img src="assets/icons/eye_green.png" width="64" alt="Raymarch in green">&nbsp;
  <img src="assets/icons/eye_crimson.png" width="64" alt="Raymarch in crimson">
</p>
<h1 align="center">Raymarch in Blood</h1>
<p align="center">A keyboard launcher for Linux and macOS.</p>

Type an app name, an alias, a file, a URL or a calculation. Press Enter to open
the selection or copy the answer. The same Blood code handles search, settings,
history, the window, input, drawing and desktop integration on both platforms.

**Experimental and untested on physical Linux desktops.** Linux testing so
far has used virtual machines. See [Install on Linux](#install-on-linux)
for the X11 and Wayland setup.

## Build and run

Use [Blood 0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25)
with its matching `std-store` directory. The workspace pins that version.
On Apple silicon, install the Xcode Command Line Tools 16.3 or newer. On
Linux, install the [Linux dependencies](#linux-dependencies) first.

```sh
blood pkg fetch
blood test
blood build --release -o ./raymarch
./raymarch --check
./raymarch --show
```

For development, `blood run -- --show` works from the repository root.
`make build` writes `.build/raymarch`. The optional `make setup`, `make test`,
`make check`, `make run` and `make snapshot` targets use the same workspace.

With a desktop session and working renderer, run `make test-window` or
`RAYMARCH_TEST_UI=1 BLOOD_NO_VERDICT_CACHE=1 blood test -k "native hidden panel"`.
This checks the native window, input and local control socket in a hidden
panel without registering a shortcut, opening results or writing the clipboard.

The first launch stays running when you dismiss the palette. This keeps the
keyboard shortcut and Linux clipboard available. From a second terminal,
`./raymarch --toggle` shows or hides the existing window, `./raymarch --show "files"`
opens with a selected query, and `./raymarch --quit` ends the session. Use
`--background` in your desktop's startup applications to start hidden.

- **Linux** — Bind an absolute path such as `/home/me/.local/bin/raymarch --toggle`
  to a desktop shortcut. For Sway, use `bindsym Mod1+space exec /home/me/.local/bin/raymarch --toggle`.
  On Wayland the launcher uses layer-shell when available. Other compositors
  manage placement and focus as a regular window.
- **macOS** — Option-Space toggles the running launcher. If another app owns
  that shortcut, change `hotkey` in the config or use `--toggle`. Set
  `hotkey = ""` to disable registration. Restart after changing the global shortcut.

To try this branch with empty settings and history, set `XDG_CONFIG_HOME`
and `XDG_DATA_HOME` to absolute temporary directories for the launcher
and any control commands.

## Install on Linux

Start in the root of a `port/linux-blood` checkout. No submodules are required.

### Linux dependencies

The Linux window uses Blood's [UI package](https://github.com/anomalyco/blood/tree/v0.0.25/pkg/ui),
Clang 19 or newer, wgpu-native v29 and a Vulkan driver. GIO reads desktop
entries and opens apps, files and web links. Pango and Cairo draw emoji.
The following package names are for Debian 13.

```sh
sudo apt-get update
sudo apt-get install git ca-certificates curl unzip clang lld pkg-config \
  libglib2.0-dev libpango1.0-dev libcairo2-dev libwayland-dev libxkbcommon-dev \
  libxcb1-dev libxcb-randr0-dev libfreetype-dev libharfbuzz-dev libfontconfig-dev \
  libvulkan1 mesa-vulkan-drivers fonts-dejavu-core fonts-noto-color-emoji
```

If you need Blood, download the [official installer](https://github.com/anomalyco/blood/blob/v0.0.25/tools/install/install.sh)
and install the version pinned by this checkout.

```sh
mkdir -p .build
curl -fL https://raw.githubusercontent.com/anomalyco/blood/v0.0.25/tools/install/install.sh \
  -o .build/install-blood.sh && sh .build/install-blood.sh --version 0.0.25
export PATH="$HOME/.blood/bin:$PATH"
blood --version
```

If your distribution lacks wgpu-native v29, the following installs the
[upstream v29.0.1.1 release](https://github.com/gfx-rs/wgpu-native/releases/tag/v29.0.1.1)
under `/usr/local`. Run this before building. Blood UI can compile without
graphics headers, in which case opening a window or saving a snapshot fails.

```sh
(
  set -eu
  arch=$(uname -m)
  case "$arch" in
    aarch64) digest=015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a ;;
    x86_64)  digest=95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a ;;
    *) exit 1 ;;
  esac
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  cd "$tmp"
  curl -fL -o wgpu.zip "https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-linux-$arch-release.zip"
  echo "$digest  wgpu.zip" | sha256sum --check
  unzip -q wgpu.zip
  sudo install -d /usr/local/include/webgpu /usr/local/lib
  sudo install -m 644 include/webgpu/*.h /usr/local/include/webgpu/
  sudo install -m 755 lib/libwgpu_native.so /usr/local/lib/
  sudo ldconfig
)
```

### Install the launcher

Build the launcher, check the app index and install it for your user.

```sh
blood pkg fetch
blood build --release -o ./raymarch
./raymarch --check
mkdir -p "$HOME/.local/bin"
install -m 755 ./raymarch "$HOME/.local/bin/raymarch"
"$HOME/.local/bin/raymarch" --show
```

Escape hides the palette. Bind `/home/me/.local/bin/raymarch --toggle` to a
desktop shortcut, replacing `/home/me` with your home directory. Ctrl-Q quits.

## Using the palette

Use Ctrl on Linux and Command on macOS for the shortcuts marked **Mod**.

| Key | Action |
| --- | --- |
| Up, Down, Tab, Shift-Tab | Move the selection |
| Page Up, Page Down | Move by one screen |
| Enter | Run, open, browse a folder or copy a result |
| Escape | Go back one level or hide the launcher |
| Mod-K | Filter the action menu, pin, bury, copy or open a containing folder |
| Mod-Shift-C | Copy the selected result or path |
| Mod-D | Save or remove the selected link |
| Mod-E | Edit aliases for the current app, command or web link |
| Mod-B | Bury the selected app or command |
| Mod-R | Reload settings and rebuild the index |
| Mod-Q | Quit the portable launcher |

Try `2 * (3 + 4)^2 / 7`, `~/Downloads` or `localhost:3000`. Type
`gh github.com` and press Mod-D to save a link. Typing `gh` finds it first.
`links:search` lists saved links. `symbols:emoji` and `symbols:unicode` search
by name, keyword or code point. Use `raymarch:dredge` to restore buried
items, `raymarch:usage` to review launches, and `raymarch:settings` to open
the TOML file with the desktop's default handler.

```sh
./raymarch --search "2^8"
./raymarch --snapshot palette.png "symbols"
```

`--search` writes tab-separated ID, title and detail without opening results.
Temporary results such as calculations have an empty ID. `--search` and
`--check` work without a running display. `--snapshot` renders a PNG offscreen.

## Settings and data

Raymarch reads `$XDG_CONFIG_HOME/raymarch/config.toml`, normally
`~/.config/raymarch/config.toml`. `RAYMARCH_CONFIG` selects an existing file.
Missing settings use defaults. The launcher refreshes settings and rescans
when shown. Here is a minimal configuration.

```toml
close_on_focus_loss = true
hotkey = "alt+space"

[search]
expanded = true
any_word_order = true
rank_by_usage = true
keep_query = false
link_aliases = true
max_depth = 2
fallbacks = ["files:search", "symbols:emoji"]

[keybinds]
next = ["down", "tab", "ctrl+n"]
previous = ["up", "shift+tab", "ctrl+p"]
actions = ["cmd+k"]

[appearance]
placeholder = "Search apps and commands"
accent = "#b5cd88"
top_offset = 137
show_icons = true
eye = true

[aliases.apps]
Firefox = ["ff", "browser"]

[aliases.commands]
"symbols:emoji" = "smile"

[extensions.files]
paths = ["~/Downloads", "~/Documents", "~/Desktop"]
exclude = ["Library", "node_modules", "target"]
min_length = 2
max_results = 8

[link_groups.work]
"Issue tracker" = "https://example.org/issues"

[snippets]
"Sign off" = "Best wishes"
```

- `work:search` opens the link group. Selecting **Sign off** copies the snippet.
- `search.fallbacks` lists searchable commands to append when they do not
  already match. For example, select the emoji fallback after typing
  `sunflower` to open the picker with that query.
- `[keybinds]` accepts arrays of shortcuts for `next`, `previous`, `page_up`,
  `page_down`, `launch`, `actions`, `copy_result`, `save_link`, `set_alias`, `bury`, `reload`,
  `quit_launcher`, `back`, `clear` and `close`. On Linux, `cmd` maps to Ctrl.
  For Escape to go back in a submenu, clear a nonempty root query, and
  otherwise hide the launcher, set `back`, `clear` and `close` to `["escape"]`.
- Linux scans `applications` under `XDG_DATA_HOME` and `XDG_DATA_DIRS`.
  User desktop files mask system entries by desktop ID. macOS scans app
  bundles in the system and user Applications directories and includes Finder.
  Set `search.paths` to override both or use `search.linux_paths` and
  `search.macos_paths` for separate lists. A shared config containing only
  the original Mac app roots uses the XDG defaults on Linux.
- File indexing visits up to 512 directories and 10,000 entries, descending
  five levels. Hidden names and directory symlinks are skipped. Paste an
  absolute or `~/` path to reach an unindexed item. Use `files:search` to
  browse all indexed items. Set `enabled = false` in `[extensions.files]`,
  `[extensions.symbols]` or `[extensions.calculator]` to disable that feature.
- `[commands] disabled` and `[buried] commands` accept command IDs.
  `[buried] apps` takes app names. Theme keys include `background`,
  `foreground`, `dimmed`, `selection`, `border` and `accent`.
- Usage, alias edits, pins, hidden items and bookmarks go in
  `$XDG_DATA_HOME/raymarch/portable.json` (normally under `~/.local/share`).
  A new profile starts with supported web links from a neighboring
  `links.json`. The original links and usage files are left untouched.
  Mod-E takes a comma-separated list for apps and commands or one alias for
  a link. Choose **Use configured aliases** in Actions to remove a local
  override and use the TOML entries again.

## Scope of this branch

[Sources/Palette](Sources/Palette) and [Sources/RayBlood](Sources/RayBlood)
plus the root Blood manifests and lockfile are sufficient to build. The
compiler builds its platform UI backend from source. The app calls desktop
libraries in-process, including Launch Services on macOS. It needs no
prebuilt Raymarch app, command-line helpers, Swift toolchain, Lua runtime
or Git submodules. Opening an app uses the desktop's normal launch mechanism.

The Swift and Lua sources, companion plugins, macOS-specific automation and
visual effects remain outside this build. The existing Homebrew release
and installation workflow belong to the original macOS branch.

[MIT](LICENSE) · [Unicode data license](assets/Unicode-LICENSE.txt)
