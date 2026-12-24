# Editing Raymarch plugins

For a new command, start with one file in [staging/](../staging/). For a change
to an existing command, look up its ID first. A file beside the user's
`config.toml` takes precedence over the corresponding bundled file.

| ID or change | Where to edit |
| --- | --- |
| `staging:case:snake` | [staging/case.lua](../staging/case.lua) |
| `plugin:example:upper` | `plugins/example.lua` |
| `script:lua:slug` | `commands/slug.lua` beside the config |
| `macos:ports` and other built-ins below | [plugins/macos/ports.lua](macos/ports.lua) for logic, Swift for native behavior |
| Shared Lua helpers and dispatch | [lua/runner.lua](../lua/runner.lua) |
| File discovery and metadata | [LuaCommands.swift](../Sources/RaymarchCore/LuaCommands.swift), [LuaCommandFile.swift](../Sources/RaymarchCore/LuaCommandFile.swift) and [ScriptCommand.swift](../Sources/RaymarchCore/ScriptCommand.swift) |
| Launcher UI and execution | [ScriptCommands.swift](../Sources/Raymarch/ScriptCommands.swift) and [ScriptRunner.swift](../Sources/RaymarchCore/ScriptRunner.swift) |

## Staging a plugin

Save this as `staging/example.lua` in the repository or beside the config.
The filename supplies the plugin ID. The header registers two commands.
Each command inherits the top-level settings and can override them individually.

```lua
--[[raymarch
argument = "Text"
symbol = "textformat"
output = "copy"

[commands.upper]
description = "Copy text with ASCII letters in uppercase."
[commands.length]
description = "Show the length in bytes."
output = "show"
]]
return {
    upper = function(q) return q:upper() end,
    length = function(q) return #q end,
}
```

- Use letters, digits, underscores and hyphens in IDs. Each header entry needs
  a matching function. The optional `name` changes the title, keeping the full ID searchable.
- A handler receives the query string and the `raymarch` API. The same API is available
  globally. Read `raymarch.id`, `raymarch.plugin` and `raymarch.command` for the full
  ID, filename stem and function name. See the [API reference](../docs/reference.md#lua-plugins)
  for script settings, result lists and clipboard helpers.
- Only the header runs through the TOML parser at discovery. On invocation the
  launcher sends that same file snapshot to a separate Lua process. Install
  only trusted plugins. They run with your account's access.
- A local file replaces the whole plugin, including its command list. Delete
  the local copy to restore the bundled file. With `live_reload` on, the installed
  app watches the config directory. `make run` also watches repository plugins.
- Promote a plugin by moving its file to `plugins/`. Its ID prefix changes
  from `staging:` to `plugin:`. Update aliases, hotkeys and disabled IDs accordingly.

Run these checks from a checkout after `make setup`.

```sh
make test-lua
make check
swift run raymarch --try-plugin staging:example:upper "Hello"
```

`make check` validates the metadata and compiles files without running their
handlers. `--try-plugin` executes one trusted command and prints its output.
It skips the launcher's copy, paste and notification steps. Any side effects
inside the Lua code still happen. Commands requiring confirmation must run in
the launcher. Add examples and edge cases to [Tests/Lua](../Tests/Lua/).
`make test` runs the Lua and Swift suites.

## Staged commands

Type `staging:` to browse, or search by a shorter phrase such as `case snake`.

| Plugin | Commands |
| --- | --- |
| [calendar](../staging/calendar.lua) | `weekday`, `day_of_year`, `month_end`, `add_days`, `days_between` |
| [case](../staging/case.lua) | `snake`, `kebab`, `constant`, `camel`, `pascal` |
| [clock](../staging/clock.lua) | `utc`, `local_time`, `unix`, `from_unix`, `to_unix` |
| [colors](../staging/colors.lua) | `to_rgb`, `to_hex`, `invert`, `contrast`, `text_color` |
| [counts](../staging/counts.lua) | `words`, `characters`, `bytes`, `lines`, `frequency` |
| [display](../staging/display.lua) | `aspect_ratio`, `megapixels`, `pixel_density`, `scale_width`, `scale_height` |
| [duration](../staging/duration.lua) | `seconds`, `clock`, `hours`, `iso8601`, `sum` |
| [escapes](../staging/escapes.lua) | `shell`, `json`, `csv`, `regex`, `lua` |
| [html](../staging/html.lua) | `escape`, `unescape`, `paragraph`, `list`, `preformatted` |
| [lines](../staging/lines.lua) | `sort`, `unique`, `reverse`, `nonempty`, `number` |
| [markdown](../staging/markdown.lua) | `quote`, `tasks`, `code`, `fence`, `bold` |
| [paths](../staging/paths.lua) | `basename`, `parent`, `stem`, `extension`, `normalize` |
| [prose](../staging/prose.lua) | `single_line`, `unwrap`, `straighten`, `typeset`, `trim_lines` |
| [radix](../staging/radix.lua) | `binary`, `decimal`, `hex`, `octal`, `roman` |
| [random](../staging/random.lua) | `uuid`, `integer`, `dice`, `choose`, `shuffle` |
| [stats](../staging/stats.lua) | `sum`, `mean`, `median`, `range`, `stdev` |
| [storage](../staging/storage.lua) | `bytes`, `decimal`, `binary`, `download_time`, `bitrate` |
| [unicode](../staging/unicode.lua) | `codepoints`, `from_codepoints`, `bytes`, `from_bytes`, `utf16` |
| [units](../staging/units.lua) | `distance`, `mass`, `temperature`, `speed`, `area` |
| [urls](../staging/urls.lua) | `encode`, `decode`, `clean`, `base`, `parameters` |

## Bundled native integrations

Nested files here are named after their commands. For example, [macos/ports.lua](macos/ports.lua)
implements the parser and filter for `macos:ports`. Raymarch packages this tree in
`Raymarch.app/Contents/Resources/plugins`. The app uses its embedded Lua 5.4
runtime, so built-ins work without a system Lua installation.

| Modules | Lua handles | Swift handles |
| --- | --- | --- |
| [macOS](macos/) | Process and port parsing and filtering, sleep timing, power events, Trash and caffeine actions | Refresh, PID verification, confirmations, Apple Events and power assertions |
| [Downloads](downloads/) and [PDFs](pdf/) | File selection, deduplication and ordering | Filesystem access, media types, previews, Finder and Locator |
| [Clipboard](clipboard/) and [Spotify](spotify/) | Keystroke planning and playback commands | Grapheme boundaries, Escape, Accessibility and Automation |
| [Wi-Fi](wifi/) and [Bluetooth](bluetooth/) | Device ranking, network selection and battery labels | Hardware access, passwords and connection requests |
| [Words](words/) | Grouping synonyms and removing usage labels | Dictionary access and Unicode matching |
| [Homebrew](brew/) | Command parsing, arguments, progress labels and completion text | Job lifetime, output capture and log views |
| [Taildrop](taildrop/) | Target selection and transfer arguments | File picker and subprocesses |
| [Rex](rex/) and [Herdr](herdr/) | Session parsing, agent states and CLI requests | Refresh, previews, messaging UI and subprocesses |

## Editing a built-in

Return a table of named functions. Each takes one value and returns one value.
The Swift adapter calls a function with `LuaPlugin.call` and specifies its expected
result type. For example, this is the input and output of the caffeine toggle.

```lua
local plan = dofile("plugins/macos/caffeinate.lua").run(false)
assert(plan.awake == true)
```

The bridge accepts strings (including NUL), booleans, numbers, arrays and
string-keyed tables. Use dense arrays starting at 1. An empty table becomes an
empty array. Return nil for an absent optional result. Batch a list into one
call, since each invocation gets a fresh state. Available libraries are base,
math, string, table and utf8. Modules have no file, process or network API.
Pass data as values and keep native actions in the adapter.

Register a new ID in [LuaPlugin.swift](../Sources/RaymarchCore/LuaPlugin.swift),
add its command and semantic description, and test its behavior in
[RaymarchCoreTests](../Tests/RaymarchCoreTests/). Run `make test` and `make check`.
After pulling a change to the Lua submodule, run `git submodule update --init`.

## Personalizing a command

A user override is a standalone [Lua command](../docs/reference.md#lua-plugins). It runs
only when invoked and replaces the whole command, including its panel. Use
[the examples](../examples/lua/) for these scripts. The bundled modules above
are internal to Raymarch and run during scans and searches.
