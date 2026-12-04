# Raymarch

An open-source, declaratively configured launcher for macOS, in the spirit of Raycast.
Written in Swift with AppKit, aiming for simplicity and performance. Everything — appearance,
search locations and keybinds — lives in one TOML file.

## Usage

```sh
make run     # start the launcher (default hotkey: alt+space; clipboard history: alt+v)
make check   # validate the config and print where it lives
make test    # run the unit tests
make bench   # time searching, typing, moving the selection and opening against your own apps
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


### Later
- [ ] Semantic search over files and apps with embedding gemm2
- [ ] Spotify integration
