# Raymarch 

Raycast lite, declerative toml config, no electron, no accounts
no AI features, fully customizable UI. 

![Apps and commands](docs/screenshots/apps.png)

Medians from `make bench` on an Apple silicon Mac with 111 apps 

| Operation | Time |
| --- | --- |
| Search one query | 5 µs (8 µs) |
| Keystroke to drawn frame | 0.5 ms (0.7 ms) |
| Move the selection to drawn frame | 0.08 ms (0.4 ms) |
| Page down, every row new | 0.45 ms (0.76 ms) |
| Open the panel | 0.42 ms (0.57 ms) |

Run `make bench` to measure against your own apps and PR the result.

## Install

```sh
brew tap sylvanfranklin/raymarch
brew trust sylvanfranklin/raymarch   # newer Homebrew only loads casks from trusted taps
brew install --cask raymarch
```

Apple Silicon, macOS 13 or later. `make release` publishes a new version to the tap.

## Usage

```sh
make run     # start the launcher (default hotkey: alt+space; clipboard history: alt+v)
make check   # validate the config and print where it lives
make test    # run the unit tests
make bench   # time searching, typing, moving the selection and opening against your own apps
make install # build Raymarch.app, install it to ~/Applications and (re)start it
make watch   # reinstall automatically whenever the sources change
```

The config is `$XDG_CONFIG_HOME/raymarch/config.toml` 

## Passwords

Submodule: [raymarch-vault](https://github.com/SylvanFranklin/raymarch-vault) (`Vault/`), a password manager
in Swift. Clone with `git clone --recurse-submodules`, or run `git submodule update --init`.

`[extensions.passwords]` turns it on. Entries are sealed on disk with a key that the master password opens;
the key stays in the macOS keychain. Your devices in one tailnet that run Raymarch keep the same entries:
they sync directly, with no server and no account.

| Command | Does |
| --- | --- |
| `passwords:search` | lists the entries; Enter pastes the password |
| `passwords:username` | the same list; Enter pastes the user name |
| `passwords:add` | makes an entry with a random password |
| `passwords:import_keepassxc` | copies in a KeePassXC database |
| `passwords:import_proton_pass` | copies in a Proton Pass export (Settings › Export, no passphrase) |
| `passwords:sync` | syncs now and lists each device |
| `passwords:lock` | forgets the key on this device |

The first use makes a vault, or joins the one another device of yours has: it asks for that vault's
master password.

## Semantic search

`[extensions.semantic]` finds apps and commands by what they are: "video editor" finds iMovie, "turn off
computer" finds `macos:shut_down`. It needs an OpenAI-compatible embeddings server on this Mac, e.g.
[oMLX](https://github.com/jundot/omlx) with EmbeddingGemma 2 (`url`, `model`). Each app (name, category,
document kinds) and command (name) is embedded once. The matches show after the ones found by name.
Files are not searched.

## Transcription

Plugin: [raymarch-transcribe](https://github.com/SylvanFranklin/raymarch-transcribe), a separate project
that records the microphone and transcribes it on device with Phonon-2 and NVIDIA Parakeet.

```sh
brew install sylvanfranklin/raymarch/raymarch-transcribe
```

`[extensions.transcribe]` runs it. `transcribe:toggle` starts and stops recording, then pastes the
text; `transcribe:history` lists past transcriptions.

The models (820 MB, and 100 MB more with a vocabulary) are fetched the first time. Until they are ready
nothing records: a record command opens `transcribe:models`, which lists each model and its download
progress. A row at the top of the search and the menu bar show the progress too.
