# Raymarch

An open-source, declaratively configured launcher for macOS, in the spirit of Raycast.
Written in Swift with AppKit, aiming for simplicity and performance. Everything (appearance,
search locations and keybinds) lives in one TOML file.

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

## Performance

Raymarch is built to feel instant: the panel stays prepared in the background, so the hotkey only has to show it,
and every keystroke is searched and drawn well inside a single 120 Hz frame (8.3 ms). Search runs over a
prebuilt index, results are made only for the rows on screen, and app icons are decoded once and cached as pixels.
The installed app uses about 23 MB of memory while idle.

Medians from `make bench` on an Apple silicon Mac with 111 apps indexed (p95 in parentheses):

| Operation | Time |
| --- | --- |
| Search one query | 5 µs (8 µs) |
| Keystroke to drawn frame | 0.5 ms (0.7 ms) |
| Move the selection to drawn frame | 0.08 ms (0.4 ms) |
| Page down, every row new | 0.45 ms (0.76 ms) |
| Open the panel | 0.42 ms (0.57 ms) |

Run `make bench` to measure against your own apps.

### Later
- [ ] Semantic search over files and apps with embedding gemm2
- [ ] Spotify integration
- [ ] brew installer

## Screenshots

![Apps and commands](docs/screenshots/apps.png)
![Searching](docs/screenshots/search.png)
![Calculator](docs/screenshots/calculator.png)
![Opening a URL](docs/screenshots/url.png)
![Actions menu](docs/screenshots/actions.png)
