# Raymarch

An open-source, declaratively configured launcher for macOS, in the spirit of Raycast.
Written in Swift with AppKit, aiming for simplicity and performance. Everything — appearance,
search locations and keybinds — lives in one TOML file.

## Usage

```sh
make run     # start the launcher (default hotkey: alt+space; clipboard history: alt+v)
make check   # validate the config and print where it lives
make test    # run the unit tests
make install # build Raymarch.app, install it to ~/Applications and (re)start it
make watch   # reinstall automatically whenever the sources change
```

`make install` is the update path: run it again after any change (or leave `make watch` running) and the
installed app is rebuilt, swapped in place and restarted. It is signed with your first code-signing identity
(override with `SIGN_IDENTITY`), which keeps Accessibility permission across updates; without one it is signed ad
hoc and macOS asks again after each install. With `launch_at_login = true` (the default) the installed app
registers itself as a login item.

The config is read from `$XDG_CONFIG_HOME/raymarch/config.toml` (default `~/.config/raymarch/config.toml`)
and is created with documented defaults on first run. Edits are picked up the next time the panel opens.

## To-do

### Prototype: app opener
- [x] Swift package with a core library (config, search) and an AppKit executable
- [x] Minimal dependency-free TOML parser
- [x] Config file with defaults merged under user values
- [x] Configurable global hotkey to toggle the panel
- [x] Configurable search paths and depth for `.app` bundles
- [x] Fuzzy search and launch of apps
- [x] Configurable appearance (size, font, colors, corner radius, icons, placeholder)
- [x] Configurable in-panel keybinds (next, previous, launch, close)
- [x] Expanded mode that lists apps before typing, with a scrolling list
- [x] Black, monospace default theme matching the Herdr ghostty-black look
- [x] Raycast's window size and position, rounded corners
- [x] Icons pre-rendered at row size and cached in memory and on disk
- [x] Package as a proper `.app` bundle and launch at login (`make install`, `make watch`)
- [ ] Watch the config file and reload live
- [ ] Show config errors in the UI instead of only the log
- [x] Rank results by launch frequency / recency (`search.rank_by_usage`)

### Commands
- [x] Color picker (system magnifier, copies hex/rgb/hsl, color history with swatches, optional hotkey)
- [x] Reload config command
- [x] Command symbols (`[commands.symbols]`, SF Symbols by default, drawn in `appearance.accent`)
- [x] Clipboard history (own hotkey, fuzzy search, paste on select, skips password-manager copies)
- [ ] Spotify control
- [x] Dictionary definitions and synonym lookup (macOS dictionaries, configurable dictionary and thesaurus)
- [ ] Bind any command to a hotkey from the GUI and write it back to the config

### Later
- [ ] Semantic search over files and apps using a local Gemma embedding model
