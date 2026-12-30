# Raymarch reference

## Extensions

| Extension | Commands or settings | Use |
| --- | --- | --- |
| Symbols | `symbols:emoji`, `symbols:unicode` | Find a character by name or code point. Press `Return` to paste or `⌘C` to copy. |
| Clipboard | `clipboard:history`, `clipboard:typewrite` | Paste an earlier copy or type the clipboard as keystrokes. |
| macOS | `macos:procs`, `macos:ports` | Find a process by CPU use or see which process owns a port. |
| Caffeinate | `macos:caffeinate` | Keep the Mac and its display awake. It stays on through a restart of Raymarch, until you run it again or click the cup in the menu bar. |
| Spotify | `spotify:play_pause` | Toggle playback. |
| Send to Phone | `[extensions.taildrop]` | Select a file or PDF and press `⌘D` to send it to your phone with Taildrop. |
| Devices | `bluetooth:devices`, `wifi:join` | Connect a paired device or join a network. |
| App removal | `[extensions.uninstall]` | Select an app and press `⌘X`. Review its files before removal. For a Homebrew cask, Raymarch also runs `brew uninstall --zap --force`. |
| Words | `words:dictionary`, `words:synonym_search` | Look up definitions or synonyms in the macOS dictionaries. Press Enter to copy a result. In Dictionary, ⌘C copies the word. Clear the field to revisit up to 30 recent lookups stored locally. Use ⌘K on a recent word to remove it or clear history. Colors distinguish parts of speech and a warm glow marks archaic senses. |
| Semantic search | `[extensions.semantic]` | Find an app or command by meaning with a local embeddings server. |

## Plugins

Each companion is a separate program with its own releases, except Hemogram, which is part of the
Homebrew app. Install one with Homebrew, then turn on its extension in `raymarch:extensions`.
Raymarch works without any of them.

| Plugin | Install | Extension | Use |
| --- | --- | --- | --- |
| Raymarch: Vault | `brew install sylvanfranklin/raymarch/raymarch-vault` | `[extensions.passwords]` | A password manager. It syncs across your tailnet and fills logins in Chromium browsers. |
| [Raymarch: Transcribe](https://github.com/SylvanFranklin/raymarch-transcribe) | `brew install sylvanfranklin/raymarch/raymarch-transcribe` | `[extensions.transcribe]` | Dictation on device. The first model download is about 820 MB. |
| [Raymarch: Cursor](https://github.com/SylvanFranklin/raymarch-cursor-fx) | `brew install sylvanfranklin/raymarch/raymarch-cursor-fx` | `[extensions.cursor]` | Six click-through cursor effects for macOS 14 and later. |
| Raymarch: Hemogram | In the Homebrew app | `[extensions.hemogram]` | An audit of running apps, memory, core clocks and the battery. |

<a id="raymarch-hemogram"></a>

### Raymarch: Hemogram

The Homebrew app includes Hemogram. Turn on **hemogram** in `raymarch:extensions`, then run
`hemogram:open`. The launcher lists the running apps by memory. Islands around it show the memory,
CPU cores, core clocks, battery and a diagnosis. Smaller screens show fewer islands.

The source of Hemogram is not public, so a build from a clone of this repository does not have the command.

<a id="raymarch-vault"></a>

### Raymarch: Vault

| Commands | Use |
| --- | --- |
| `passwords:search`, `passwords:username`, `passwords:add` | Paste a password or username, or create a login. |
| `passwords:import`, `passwords:audit`, `passwords:sync`, `passwords:lock` | Import logins, review weak or reused passwords, sync across your tailnet, or lock this device. |
| `passwords:browser_setup`, `passwords:sites` | Set up autofill in a Chromium browser or open a saved site. |

The source of raymarch-vault is not public. The Homebrew formula installs a signed binary.

**Browser setup.** Run `passwords:browser_setup`. Open `chrome://extensions`, enable **Developer mode**, select **Load unpacked**, and choose the folder shown in Finder. Press `⌘⇧L` to fill the last login used on a site. Entries match exact origins; choose a login in the popup search to explicitly link another origin.

**Vault security.** The master password is asked once every 7 days (`extensions.passwords.unlock_days`; 0 = until quit). The unlock lasts across sleep, screen lock and restarts: the vault key stays in a keychain item that only Raymarch reads without a prompt, and Raymarch gives it only to the raymarch-vault it came from (checked by code signature). `auto_lock_after` (seconds of inactivity) and `lock_on_sleep` lock sooner; both are off by default. `passwords:lock` locks and removes the kept key. The browser extension fills with ⌘↩ and needs no prompt when a signed Chromium browser started its host; any other caller gets a Touch ID prompt (`browser_confirm = true` prompts for the browser too). For a compromised key, use the vault CLI’s `recover NEW_DIRECTORY` command to create a fresh key and sync identity; changing the master password alone does not revoke a stolen key.

**Audit actions.** On an individual password in `passwords:audit`, open `⌘K` for **Dismiss from Audit** (`⌘⇧D`) or **Set as Guaranteed Current** (`⌘⇧G`). Dismissal keeps the password saved; `passwords:search` offers **Restore to Audit**. Confirmation records your assertion, ranks it before guesses, and leaves weakness/reuse warnings active. Reviews are encrypted and synced, and expire when credentials change.

<a id="raymarch-transcribe"></a>

### Raymarch: Transcribe

| Commands | Use |
| --- | --- |
| `transcribe:record`, `transcribe:history`, `transcribe:models` | Dictate, browse past transcripts, or check model downloads. |

<a id="raymarch-cursor-fx"></a>

### Raymarch: Cursor

Cursor FX is off by default. Install it with the formula above, enable **cursor** in
`raymarch:extensions`, then run **cursor:effects**. Selecting an effect starts the menu bar app
in the background. The checkmark follows its selection. **None** removes the overlay.
Raymarch uses the running companion first. When starting it, Raymarch looks for
`~/Applications/Raymarch Cursor FX.app` before checking Homebrew and Launch Services.

With Cursor FX 0.1.1 or later, pressing an effect’s shortcut turns it on or switches
straight to it from another effect. Press the same shortcut again to turn it off.
Choosing the current effect in the menu keeps it on. The **None** shortcut always
turns effects off. Update an existing installation with `brew upgrade raymarch-cursor-fx`.

With Cursor FX 0.1.2 or later, cracking **Whip** while Herdr is frontmost briefly
glitches its focused local pane. Hold either mouse button for a stronger burst.
To turn this off, select Whip and uncheck **Glitch Active Herdr Pane** in the
Cursor FX menu bar app. This works independently of Raymarch’s Herdr extension.

Cursor FX 0.1.3 adds **Distort Herdr Text and Graphics** under that setting.
Turn it on to split letters, borders and other terminal graphics into moving
strips. For each strike Herdr exports a temporary image of its window. Cursor FX
removes the file after reading it and draws only the focused pane. This option
starts off, so ordinary scanlines require only layout and focus information.

To work on the companion from a Raymarch checkout, run
`git submodule update --init -- extensions/cursor-fx` and `make -C extensions/cursor-fx test`.
The core build skips this checkout and ships without the effect assets.

For example, add these entries to the matching tables in your config. The shortcuts are optional.

```toml
[extensions.cursor]
enabled = true

[hotkeys.commands]
"cursor:effects/Octopus" = "alt+shift+o"
"cursor:effects/Whip" = "alt+shift+w"
"cursor:effects/None" = "alt+shift+n"
```

## Configuration

Open `raymarch:settings` or edit `$XDG_CONFIG_HOME/raymarch/config.toml`. To add a command that speaks the text you enter, add:

```toml
[scripts.say]
name = "Speak text"
run = "say -- {query}"
argument = "text to speak"
```

To group web links under one command, add a table under `[link_groups]`. The example below adds `work:search`, which lists its links. Type to filter them and press `Return` to open one:

```toml
[link_groups.work]
"Issue tracker" = "https://tracker.example.com"
"Build status" = "https://ci.example.com"
```

### Screenshot and Spotify hotkeys

Hotkeys for `screenshot:screen`, `screenshot:area`, `screenshot:ocr` and `spotify:play_pause`
leave the launcher open with your search and selection intact. This works for both global
hotkeys (`[hotkeys.commands]`) and launcher shortcuts (`[hotkeys.launcher]`).
To close the launcher before running one of these commands, search for it and press **Return**.

### Submenu hotkeys

Highlight a fixed choice, a link in a link group, or an entry in Raymarch’s settings,
keybinds or extensions list. Press **⌘H** (or use **Actions → Set Hotkey**).
In any list, click the hotkey shown on a row to record another one.
Press the shortcut once and wait, or tap the last key twice to record a double press.
**Escape** cancels recording. **Actions → Remove Hotkey** clears just that row.

In `[hotkeys.commands]`, append `/` and the exact row title to the parent command ID.
A shortcut on the parent still opens the menu. Submenu shortcuts select the named row
directly, even when the launcher is closed. Renaming or removing the row, or disabling
its parent, leaves the old shortcut inactive. Single presses also work in `[hotkeys.launcher]`.

```toml
[scripts.theme]
name = "Copy theme"
choices = ["Day", "Night"]
run = "printf %s {query}"
output = "copy"

[hotkeys.commands]
"script:theme/Night" = "ctrl+alt+n"
"work:search/Issue tracker" = "ctrl+alt+i"
```

For a double press like `alt+shift+w w`, release W and tap it again within 650 ms.
You can hold Option and Shift throughout or release them after the first W.
Holding W down never completes the shortcut. Each global shortcut needs its own first key combination.

### Lua plugins

Raymarch ships with Lua and [built-in modules](../plugins/). To add your own
command, save a Lua file in the `commands` folder next to `config.toml`.
Raymarch reads the TOML header to register it and starts a separate Lua
process when you select it.

#### Staged and stable plugins

Staging starts empty. To try a plugin without rebuilding, save a file in the
`staging` folder beside your config, usually `~/.config/raymarch/staging/`.
The [example plugin](../plugins/README.md#staging-a-plugin) adds
`staging:example:upper` and `staging:example:length`.

Use `raymarch:extensions` to switch staging on or off. To hide selected plugins,
list their filenames without the extension in your config.

```toml
[extensions.staging]
enabled = true
disabled = ["example"]
```

Use the full ID for aliases, hotkeys and individual entries in `commands.disabled`.
Move your plugin into `plugins/` to expose its commands as `plugin:<plugin>:<command>`.

#### Standalone commands

The [Lua examples](../examples/lua/) are ready to copy into your commands folder.

| Plugin | What it does | Output mode |
| --- | --- | --- |
| [Lua Ports](../examples/lua/ports.lua) | Find the process listening on a TCP port, like `macos:ports`. | `items` |
| [Lua Activity](../examples/lua/activity.lua) | Filter a snapshot of running processes sorted by CPU use, like `macos:procs`. | `show` |
| [Copy Slug](../examples/lua/slug.lua) | Turn “My First Post” into `my-first-post` and copy it. | `copy` |

To try Lua Ports, run these commands from the repository root. Substitute
`activity.lua` or `slug.lua` to install another example.

```sh
dir="${XDG_CONFIG_HOME:-$HOME/.config}/raymarch/commands"
mkdir -p "$dir"
cp -i examples/lua/ports.lua "$dir/"
```

Open **Lua Ports** and type a port number, process name or PID. The plugin runs
`lsof` once and returns a row for each listening TCP address and process.
Raymarch filters the rows locally. Press Return to copy a row or ⌘K to copy
just the PID or address. Reopen the command to refresh the list.

#### Override a built-in

To replace `macos:ports` while keeping its aliases, usage history and shortcuts,
put a standalone command at `plugins/macos/ports.lua` next to your config.

```sh
dir="${XDG_CONFIG_HOME:-$HOME/.config}/raymarch/plugins/macos"
mkdir -p "$dir"
cp -i examples/lua/ports.lua "$dir/ports.lua"
```

This example replaces the live process panel with a read-only snapshot.
Remove the override to restore the original. Only IDs in the [bundled
directory](../plugins/) support overrides. Extension toggles and disabled commands
still apply. Other features of the extension remain active.

#### Write a command

Save this file as `~/.config/raymarch/commands/slug.lua`
(or use `$XDG_CONFIG_HOME/raymarch/commands/`). Search for **Copy Slug** and enter some text.

```lua
--[[raymarch
name = "Copy Slug"
description = "Turn a title into a lowercase URL slug and copy it to the clipboard."
argument = "Text"
output = "copy"
symbol = "link"
]]
return raymarch.query:lower():gsub("[^a-z0-9]+", "-"):gsub("^%-", ""):gsub("%-$", "")
```

Each top-level `.lua` file adds one command. Use letters, digits, hyphens and underscores
in the filename. Its ID is `script:lua:slug` for aliases, hotkeys, symbols and disabling.
Delete the file to remove the command. With `live_reload` on, saves take effect automatically.

- Add a short `description` using words you would search for. With semantic search
  enabled, Raymarch sends the command name and description to your configured
  embeddings server. Editing the description updates the index on the next search.
  The same optional field works in `[scripts.<id>]` for shell commands.
- The optional TOML header starts on the first line. It accepts `name`, `description`, `symbol`, `argument`
  (prompt label), `confirm`, `timeout` (seconds, default 30), `cwd` and `output`.
- Use `choices = ["Day", "Night"]` in place of `argument` for a searchable submenu. Each title must be
  unique and fit on one line. Selecting it passes the exact title to `raymarch.query` and honors `confirm`.
  These menus support [submenu hotkeys](#submenu-hotkeys), for example `"script:lua:theme/Night"`.
  Use `choice_preference = "domain:key"` to check the title matching a macOS string preference.
  Choices work with any output except `items` and `search`.
- `raymarch.query` holds the input verbatim or an empty string. `raymarch.directory` is
  the commands folder. For shared code, put a module in `commands/lib/text.lua` and
  call `require("lib.text")`. Files in subdirectories never appear as commands.
- Return text, a number or a list of lines. Printed output also counts. The default
  `show` opens a filterable list. Other modes are `copy`, `paste`, `notify` and `silent`.
- Discovery runs in the background. Only invoking a command starts a fresh Lua process.
  To support installed Lua modules, Raymarch checks `/opt/homebrew/bin`,
  `/usr/local/bin` and `/opt/local/bin` before using the bundled interpreter.
  Bundled plugins use the shipped Lua interpreter first. For a development
  build, `make run`, `make test` and `make check` build the pinned interpreter.
  Run `raymarch --check` to validate headers and compile command files without executing them.

For a filterable list of links, use **items**. The script runs once when opened.
Raymarch filters the returned titles and addresses locally.

```lua
--[[raymarch
name = "Project Links"
output = "items"
argument = "Filter links"
]]
return {
    {title = "Issues", url = "https://example.org/issues"},
    {title = "Docs", url = "https://example.org/docs"}
}
```

Use **search** for live results. Raymarch waits for a 150 ms pause in typing,
runs at most one query at a time per panel, and discards stale results. The argument
sets the search placeholder. Return a list of records with a required title and
optional label, detail text, and HTTP or HTTPS URL. Enter opens the URL or copies
the title. The detail pane appears in search mode. Helpers can write the same
records as one JSON array to stdout. Keep diagnostic messages on stderr.

#### Helpers and actions

- `raymarch.exec({"/usr/bin/printf", "%s", raymarch.query})` returns stdout.
  Pass each argument separately. On failure it returns `nil`, an error and stdout.
- `raymarch.open(target)` opens a file or URL with the default macOS application.
- `raymarch.clipboard.read()` and `raymarch.clipboard.write(text)` access plain text.
- In `items` or `search`, give each row an optional SF Symbol and a list of actions.
  Return runs the first action. The others appear in ⌘K. Each action takes
  either text to copy or an HTTP or HTTPS URL to open.

```lua
return {{
    title = "Raymarch", symbol = "link",
    actions = {
        {title = "Open Repository", url = "https://github.com/SylvanFranklin/raymarch"},
        {title = "Copy Install Command", copy = "brew install --cask raymarch"}
    }
}}
```

Only install trusted scripts. They run with your account's access. Keep untrusted
input out of shell commands such as `os.execute`.

## Self-modify

Open `ai:self_modify`, describe a change and press Return to start an agent in
Rex. Automatic asks the agent to check existing settings, use Lua for individual
commands and reserve Swift changes for shared behavior or native features.
Select a target in the list or type its prefix to choose explicitly.

| Example request | Target |
| --- | --- |
| `plugin: add a command to sort lines by length` | Create or extend a Lua plugin. New commands start in [staging](../plugins/README.md). |
| `staging:example:upper support accented letters` | Edit a staged command. A leading `plugin:<plugin>:<command>` also selects Lua. |
| `core: add a shared row action for all plugins` | Refactor the launcher or its Swift API. |

The same prefixes work when a launcher hotkey sends typed text directly to
self-modify. The target guides the agent and does not limit its permissions.
The default model is Claude Opus 5.6. Set `self_modify_model` under `[extensions.raymarch]`
to override it, or set it to `""` to use the agent’s own default.
Set `self_modify_dir` under `[extensions.raymarch]` to your source checkout
if Raymarch cannot find it. The target instructions follow your configured
`self_modify_context`.

## Development

```sh
git clone https://github.com/SylvanFranklin/raymarch.git
cd raymarch
make setup
make run
```

Run `make setup` in each new worktree to check out the pinned Lua library.
[Plugins](#plugins) are separate programs: the launcher builds and passes its tests without them.

### Testing embedded search

On Apple silicon, the Make targets build [Blood 0.0.22](https://github.com/anomalyco/blood/releases/tag/v0.0.22)
code from [Sources/RayBlood](../Sources/RayBlood/) and link it into the launcher.
Put `blood` on your build machine's `PATH`. The app itself needs no Blood installation.
The build sets the deployment target to macOS 13 to match Raymarch.

Blood scores a packed index with one byte per character. ASCII keeps its ordinary bytes.
Each index also assigns codes to its first 127 distinct non-ASCII characters, including
accented letters, ideographs and emoji. Swift handles queries containing other characters
or carriage returns, and applies usage boosts and tie-breaking. If a Blood call fails,
Swift repeats the query. `--check` tests a prefix match and prints which engine ran.

The same index ranks app and command names, saved links, menu items, System Settings,
agents, PDFs, transcript history, clipboard previews, actions and fuzzy pickers. PDF scans
index filenames without the extension. Transcript history indexes the original text while
the mode is open. Password lists index titles and usernames. The site list also searches
visited URLs, and the audit searches finding labels. The password indexes are discarded
when the view closes or the vault changes. KeePassXC reads entry paths from its CLI
each time the picker opens and discards the listing and index on exit.

Most lists break equal scores by shorter UTF-8 length, then original order. Clipboard
history keeps recency ties and the actions menu keeps menu order. Spotlight file queries,
literal filters, symbol keyword lookup, semantic search and live script results keep their
own matching rules.

```sh
make test
make bench-search
make app
.build/Raymarch.app/Contents/MacOS/raymarch --check
RAYMARCH_SEARCH=swift .build/Raymarch.app/Contents/MacOS/raymarch --check
```

`make bench-search` compares both engines on the same app names and built-in
command IDs using fixed usage bonuses. It checks result order and times ranking
without starting the launcher. `make app` leaves the bundle in `.build` and the
installed launcher running. Set `RAYMARCH_SEARCH=swift` to select Swift in that
same binary. To build without Blood, use `make USE_BLOOD=0 build` or
`make USE_BLOOD=0 test`. Direct SwiftPM builds and Intel Macs use Swift by default.

For an isolated comparison using generated filenames and transcripts, build the native
library with `make blood` and run the release test below. It verifies full result order
before reporting median time per query for unprepared Swift, indexed Swift and Blood.

```sh
RAYMARCH_BENCH_SEARCH_MODES=1 swift test -c release \
  -Xswiftc -DRAYMARCH_BLOOD -Xswiftc "-I$PWD/.build/blood" \
  -Xlinker "$PWD/.build/blood/libRayBlood.a" --filter SearchPerformanceTests
```

### Development commands

| Command | Use |
| --- | --- |
| `make check` | Validate the config and print its path. |
| `make test-lua` | Run only the Lua plugin tests. |
| `swift run raymarch --try-plugin staging:example:upper Hello` | Run the [example plugin](../plugins/README.md#staging-a-plugin) after saving it. |
| `make test`, `make bench` | Run tests or measure launcher performance on your Mac. |
| `make install` | Integrate the current branch into local `main`, build, install, and restart. |
| `make watch` | Reinstall after source changes. |
