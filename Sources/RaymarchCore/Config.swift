import Foundation

public struct ConfigError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

public struct RGBA: Equatable {
    public var r, g, b, a: Double

    /// Parses "#RRGGBB" or "#RRGGBBAA".
    public init(hex: String) throws {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let v = UInt64(s, radix: 16) else {
            throw ConfigError("invalid color '\(hex)', expected #RRGGBB or #RRGGBBAA")
        }
        let full = s.count == 6 ? (v << 8) | 0xFF : v
        r = Double((full >> 24) & 0xFF) / 255
        g = Double((full >> 16) & 0xFF) / 255
        b = Double((full >> 8) & 0xFF) / 255
        a = Double(full & 0xFF) / 255
    }
}

public struct Config {
    public struct Search {
        public var paths: [String]
        public var maxDepth: Int
        /// Show the app list before anything is typed.
        public var expanded: Bool
        /// Order results by how often and recently they were launched.
        public var rankByUsage: Bool
    }

    public struct Appearance {
        public var width: Double
        /// Full height when expanded; the most it grows to otherwise.
        public var height: Double
        public var topOffset: Double
        public var rowHeight: Double
        public var padding: Double
        public var font: String
        public var fontSize: Double
        public var background: RGBA
        public var foreground: RGBA
        public var dimmed: RGBA
        /// Color of UI accents; for now the command symbols.
        public var accent: RGBA
        /// Title and spinner of an agent that is working, as Herdr shows one.
        public var working: RGBA
        public var selection: RGBA
        public var border: RGBA
        public var borderWidth: Double
        public var cornerRadius: Double
        /// Noise blended into the background with soft light; 0 leaves it flat.
        public var grain: Double
        /// A 2 pt bar at the left edge of the selected row; nil for none.
        public var marker: RGBA?
        public var showIcons: Bool
        /// The bar along the bottom showing the actions shortcut and messages.
        public var footer: Bool
        /// Which bottom corner the actions menu opens in: "left" or "right".
        public var actionsMenu: String
        public var placeholder: String
    }

    public struct Keybinds {
        public var next: [KeyCombo]
        public var previous: [KeyCombo]
        public var launch: [KeyCombo]
        public var close: [KeyCombo]
        /// Open the actions menu for the selected item.
        public var actions: [KeyCombo]
        /// Skip the menu and record a hotkey for the selected item.
        public var setHotkey: [KeyCombo]
        /// Quit the selected app if it is running.
        public var quit: [KeyCombo]
        /// Force quit the selected app if it is running.
        public var forceQuit: [KeyCombo]
        /// Quit the selected app and open it again once it has exited.
        public var restart: [KeyCombo]
        /// Make the text and rows bigger (fewer rows fit) or smaller (more fit), or go back to the configured size.
        public var zoomIn: [KeyCombo]
        public var zoomOut: [KeyCombo]
        public var zoomReset: [KeyCombo]
        /// Move the list and the selection up or down by a third of the rows on screen.
        public var scrollUp: [KeyCombo]
        public var scrollDown: [KeyCombo]
        /// Show or hide coding agents (Rex, Herdr) in the root search.
        public var toggleAgents: [KeyCombo]
    }

    public struct ColorPicker {
        /// nil when no global shortcut is set.
        public var hotkey: KeyCombo?
        public var format: ColorFormat
        public var maxItems: Int
        public var placeholder: String
    }

    /// The app icon, drawn from a geometric template when the bundle is built.
    public struct Icon: Equatable {
        public enum Style: String, CaseIterable { case march, orbit, rings, prism, grid, chevron, sphere }
        public enum Shape: String, CaseIterable { case squircle, circle, square }
        public var style: Style
        public var shape: Shape
        public var background: RGBA
        public var foreground: RGBA
        public var accent: RGBA
    }

    public var hotkey: KeyCombo
    /// Register the installed app as a login item; ignored when not running from an .app bundle.
    public var launchAtLogin: Bool
    public var search: Search
    public var appearance: Appearance
    public var keybinds: Keybinds
    public var colorPicker: ColorPicker
    public var icon: Icon
    /// Symbols for built-in commands, keyed by command id; commands without one show "?".
    public var commandSymbols: [String: String]
    /// Global hotkeys set for apps, keyed by app name as written.
    public var appHotkeys: [String: KeyCombo]
    /// Global hotkeys set for commands, keyed by command id.
    public var commandHotkeys: [String: KeyCombo]
    /// Shortcuts that open apps elsewhere (e.g. AeroSpace), shown beside them; keyed by lowercased app name.
    public var appShortcuts: [String: String]
    /// Window manager configs whose app shortcuts are imported for display.
    public var shortcutImports: [String]
    /// [extensions.<id>] tables by id; each extension reads its own.
    public var extensions: [String: ExtensionSettings]

    /// The default config; it is also written out verbatim on first run, so it doubles as documentation.
    public static let defaultTOML = """
    # Raymarch configuration. Any key left out falls back to the default shown here.

    # Global shortcut that shows/hides the launcher.
    hotkey = "alt+space"

    # Start Raymarch when you log in. Applies to the installed app (make install), not make run.
    launch_at_login = true

    [search]
    # Directories scanned for .app bundles. "~" expands to your home directory.
    paths = [
      "/Applications",
      "/System/Applications",
      "/System/Applications/Utilities",
      "~/Applications",
    ]
    # How many directory levels below each path to descend.
    max_depth = 2
    # true = list every app as soon as the launcher opens; false = only after typing.
    expanded = true
    # Put frequently and recently launched apps and commands first.
    rank_by_usage = true

    # Colors are #RRGGBB or #RRGGBBAA.
    [appearance]
    # Size and place match Raycast's default window: 750x474, centered,
    # its top edge top_offset points below the top of the screen.
    width = 750
    height = 474
    top_offset = 137
    row_height = 34
    padding = 8
    font = "Menlo"       # empty = system font
    font_size = 16
    background = "#000000"
    foreground = "#d3c6aa"
    dimmed = "#859289"
    accent = "#a7c080"   # UI accents, currently the command symbols
    working = "#dbbc7f"  # title and spinner of a coding agent that is working (rex, herdr)
    selection = "#4d4c43"
    border = "#343f44"
    border_width = 1
    corner_radius = 12
    grain = 0            # noise blended into the background: 0 = flat, 0.06 = a fine paper grain
    marker = ""          # color of a 2 pt bar at the left edge of the selected row; empty = none
    show_icons = true
    footer = true        # bar along the bottom: messages and the actions shortcut
    actions_menu = "right" # corner the actions and hotkey popups open in: left or right
    placeholder = "search apps"

    # Keys inside the launcher. Each action takes a list of combos.
    [keybinds]
    next = ["down", "ctrl+n", "tab"]
    previous = ["up", "ctrl+p", "shift+tab"]
    launch = ["return"]
    close = ["escape"]
    actions = ["cmd+k"]      # menu of actions for the selected item
    set_hotkey = ["cmd+b"]   # record a global hotkey for the selected item, skipping the menu
    quit = ["cmd+q"]         # quit the selected app if it is running
    force_quit = ["cmd+f"]   # force quit the selected app if it is running
    restart = ["cmd+r"]      # quit the selected app and reopen it
    zoom_in = ["cmd+=", "cmd+shift+="]  # bigger text and rows; fewer rows fit
    zoom_out = ["cmd+-"]                # smaller text and rows; more rows fit
    zoom_reset = ["cmd+0"]              # back to the sizes under [appearance]
    scroll_up = ["ctrl+u"]              # up a third of the rows on screen
    scroll_down = ["ctrl+d"]            # down a third of the rows on screen
    toggle_agents = ["ctrl+a"]          # show or hide coding agents (rex, herdr) in the root search

    # Global hotkeys for apps (by name) and commands (by id). Set them from the launcher with
    # Actions > Set Hotkey or set_hotkey; Raymarch writes them here.
    [hotkeys.apps]

    [hotkeys.commands]
    "clipboard:history" = "alt+v"   # an empty string turns a default hotkey off

    # Color picker: "Pick Color" shows a magnifier; clicking copies the color under it.
    # Picked colors are kept in "Color History", in $XDG_DATA_HOME/raymarch/colors.json.
    [color_picker]
    hotkey = ""          # e.g. "alt+c"; empty = only from the launcher
    format = "hex"       # hex (#A7C080), rgb (rgb(167, 192, 128)) or hsl (hsl(83, 34%, 63%))
    max_items = 50
    placeholder = "search colors"

    # The app icon shown in Finder, Spotlight and the launcher: a simple geometric figure.
    # It is drawn into the bundle when the app is built, so run make install after changing it.
    # Preview it with: raymarch --icon icon.png (or --icon-sheet sheet.png for every style).
    [icon]
    style = "march"      # march, orbit, rings, prism, grid, chevron or sphere
    shape = "squircle"   # squircle, circle or square
    background = ""      # empty = appearance.background
    foreground = ""      # empty = appearance.foreground
    accent = ""          # empty = appearance.accent

    # Built-in commands are listed in the launcher next to apps. Give each a symbol:
    # an SF Symbol name (e.g. "arrow.clockwise") or any short text such as an emoji.
    # Symbols are drawn in appearance.accent. Commands without a symbol show "?".
    # Browse names in the SF Symbols app.
    [commands.symbols]
    pick_color = "eyedropper"
    color_history = "paintpalette"
    sleep = "moon"
    restart = "restart"
    shut_down = "power"
    # Extension commands are named "<extension>:<command>", quoted as keys.
    "raymarch:reload" = "arrow.clockwise"
    "clipboard:history" = "clipboard"
    "dictionary:search" = "book"
    "raymarch:settings" = "gearshape"
    "raymarch:keybinds" = "keyboard"
    "rex:agents" = "sparkles"
    "herdr:agents" = "sparkles"
    "brew:install" = "shippingbox"
    "brew:uninstall" = "trash"
    "brew:upgrade" = "arrow.triangle.2.circlepath"
    "system_settings:search" = "gearshape.2"
    "screenshot:screen" = "display"
    "screenshot:area" = "rectangle.dashed"
    "screenshot:ocr" = "text.viewfinder"
    "keepassxc:search" = "key"
    "spotify:play_pause" = "playpause"
    "dictation:history" = "waveform"
    "taildrop:send" = "paperplane"
    "taildrop:receive" = "tray.and.arrow.down"
    "taildrop:clipboard" = "doc.on.clipboard"
    "airdrop:clipboard" = "doc.on.clipboard"
    "airdrop:send" = "airplayaudio"

    # Extensions: optional features, each under [extensions.<name>] and off unless enabled = true.
    # Their commands are listed with the others as "<extension>:<command>", e.g. "keepassxc:search",
    # and take hotkeys under [hotkeys.commands] like any other: "keepassxc:search" = "cmd+shift+k".
    # Raymarch itself: raymarch:reload re-reads this file even if it looks unchanged, and raymarch:settings
    # and raymarch:keybinds search the settings and the shortcuts: Enter flips a true/false one or types a
    # new value, written into this file.
    [extensions.raymarch]
    enabled = true

    # Clipboard history: copied text is remembered; clipboard:history browses it.
    # Copies marked as concealed (e.g. by password managers) are never recorded.
    [extensions.clipboard]
    enabled = true
    max_items = 200
    # Keep history across restarts, in $XDG_DATA_HOME/raymarch/clipboard.json (~/.local/share by default).
    persist = true
    # Paste into the frontmost app after choosing an entry (needs Accessibility permission).
    # When false, or without permission, the entry is only copied.
    paste = true
    placeholder = "search clipboard"

    # Dictionary: dictionary:search looks up what you type, or the selected word, in the macOS dictionaries.
    # Names are as shown in Dictionary.app's settings; part of a name is enough.
    [extensions.dictionary]
    enabled = true
    definitions = ""     # empty = the system default dictionary
    thesaurus = ""       # empty = the first thesaurus found, e.g. "Oxford American Writer’s Thesaurus"
    placeholder = "define a word"

    # Files: names from the Spotlight index, listed after apps and commands as you type. Each word typed
    # matches the start of a word in the name, so "inv 24" finds "Invoice-2024.pdf".
    [extensions.files]
    enabled = true
    paths = ["~"]                        # folders searched, with everything under them
    exclude = ["Library", "node_modules"] # folders skipped wherever they are; hidden ones always are
    max_results = 8
    min_length = 2                       # characters typed before files are searched

    # Rex: rex:agents lists the coding agents running in Rex's terminals, blocked ones first, and keeps
    # the list current while open. Enter on an agent opens a prompt: type a message to send it, or with
    # nothing typed, Enter shows the agent in Rex. Agents that report their status to Rex
    # are always found; ones that don't are found by the program names under agents.
    [extensions.rex]
    enabled = false
    agents = ["claude", "codex", "gemini", "opencode", "aider", "amp", "cursor-agent", "goose", "crush"]
    cli = ""             # the rex command; empty = find it on the PATH or inside Rex.app
    refresh = 2          # seconds between updates while the list is open
    in_root = true       # agents are rows at the top of the root search (only working ones until you type), in place of rex:agents

    # Herdr: herdr:agents lists the coding agents running in Herdr, the ones that need you first. Enter on
    # one opens a prompt: type a message to send it, or press Enter on nothing to show the agent in Herdr.
    [extensions.herdr]
    enabled = false
    cli = ""             # herdr-core; empty = hc or herdr-core in ~/.local/bin, /opt/homebrew/bin or /usr/local/bin
    app_cli = ""         # herdr-app, which focuses the agent in the window; empty = found the same way
    refresh = 2          # seconds between updates while the list is open
    in_root = true       # agents are rows at the top of the root search (only working ones until you type), in place of herdr:agents

    [extensions.calculator]
    # Typed arithmetic such as 2 * (3 + 4) ^ 2 shows its answer as the first row; Enter copies it.
    enabled = true

    # Homebrew: brew:install and brew:uninstall open the search on "brew install " / "brew uninstall ";
    # type a name and choose the entry to run it in place. brew:upgrade upgrades every outdated formula and cask.
    [extensions.brew]
    enabled = true

    # System Settings: system_settings:search searches the panes of System Settings and the options in
    # them, the same ones its own search finds, and opens the one you choose. With nothing typed it lists the panes.
    [extensions.system_settings]
    enabled = false
    in_search = true     # also show the best matches in the main search, after apps and commands
    max_results = 3      # how many the main search shows
    min_length = 2       # characters typed before the main search shows any

    # Screenshots to the clipboard: screenshot:screen (every display), screenshot:area (drag a region)
    # and screenshot:ocr (drag a region, copy its text). Needs Screen Recording permission.
    [extensions.screenshot]
    enabled = true

    # KeePassXC: keepassxc:search lists a KeePassXC database's entries; Enter pastes the password.
    # Needs keepassxc-cli (brew install --cask keepassxc). The master password is asked for once and
    # kept in the macOS keychain; a wrong one is forgotten and asked for again.
    [extensions.keepassxc]
    enabled = false
    database = ""        # e.g. "~/Passwords.kdbx"
    key_file = ""        # empty = none
    paste = true         # paste into the frontmost app; false only copies (pasting needs Accessibility)
    clear_after = 30     # seconds until the copied password is cleared from the clipboard; 0 = never
    placeholder = "search passwords"

    # Spotify: spotify:play_pause toggles playback. The first use asks for Automation permission.
    [extensions.spotify]
    enabled = false

    # Dictation: hold the key, speak, release, and what you said is pasted at the cursor. The speech is
    # recognized on this Mac by Parakeet, through FluidAudio; model is the folder holding the Core ML
    # models from huggingface.co/FluidInference/parakeet-tdt-0.6b-v2-coreml, which Raymarch does not fetch.
    # Needs Microphone and Accessibility permission. Each dictation is appended to
    # $XDG_DATA_HOME/raymarch/dictation.jsonl; dictation:history lists them, newest first, and Enter pastes one again.
    [extensions.dictation]
    enabled = false
    key = "right_option" # held alone: right_option, right_command, right_control, right_shift or fn
    tap = false          # true: a tap of the key also starts a dictation, which the next tap ends, leaving the hands free
    model = "~/Library/Application Support/FluidAudio/Models/parakeet-tdt-0.6b-v2-coreml"
    placeholder = "search dictations"

    # Ask: type # and a question, e.g. "# capital of france". Enter closes the launcher and runs command
    # with the question as its last argument; what it prints is copied when it finishes, and is the first
    # row the next time the launcher opens. ## runs deep_command. A command that fails prints why.
    [extensions.ask]
    enabled = false
    command = []         # e.g. ["/usr/bin/python3", "~/bin/answer.py"]
    deep_command = []    # empty = the same as command

    # Taildrop through the tailscale CLI: taildrop:send sends the files selected in Finder (or copied
    # files, or ones picked in an open panel) to a device you choose; taildrop:receive moves waiting
    # files into download_dir; taildrop:clipboard sends the clipboard (copied files, or text or an image
    # as a new file) without looking at Finder. Reading the Finder selection asks for Automation permission once.
    [extensions.taildrop]
    enabled = false
    cli = ""                      # empty = /opt/homebrew/bin/tailscale, /usr/local/bin or Tailscale.app
    download_dir = "~/Downloads"

    # AirDrop: airdrop:clipboard sends the clipboard (copied files as they are, a link as a link, text or
    # an image as a new file); airdrop:send sends the files selected in Finder, or copied files, or ones
    # picked in an open panel. Either opens the AirDrop window to choose who gets it.
    [extensions.airdrop]
    enabled = true

    # Shortcuts that open apps outside Raymarch are shown next to the app as key caps, so you learn them.
    # They are reminders only: Raymarch never registers them.
    [apps]
    # Window manager configs to import app shortcuts from (AeroSpace, skhd); missing files are skipped.
    import = [
      "~/.config/aerospace/aerospace.toml",
      "~/.aerospace.toml",
      "~/.config/skhd/skhdrc",
      "~/.skhdrc",
    ]

    # Extra or overriding shortcuts by app name, as listed in the launcher. Separate keys with spaces.
    [apps.shortcuts]
    # Safari = "⌥ W"

    """

    public static var standard: Config { try! parse("") }

    /// Parses user TOML layered over the defaults.
    /// The defaults never change, so they are parsed once rather than on every load.
    private static let parsedDefaults = Result { try TOMLParser.parse(defaultTOML) }

    public static func parse(_ text: String) throws -> Config {
        let defaults = try parsedDefaults.get()
        let user: [String: TOMLValue]
        do { user = try TOMLParser.parse(text) } catch let e as TOMLError { throw ConfigError(e.description) }
        return try Config(TOMLValue.merge(defaults, user))
    }

    public static func load(from url: URL) throws -> Config {
        try parse(try String(contentsOf: url, encoding: .utf8))
    }

    init(_ t: [String: TOMLValue]) throws {
        let root = TOMLValue.table(t)
        func get<T>(_ section: String?, _ key: String, _ f: (TOMLValue) -> T?) throws -> T {
            let node = section.map { root[$0]?[key] } ?? root[key]
            let name = section.map { "\($0).\(key)" } ?? key
            guard let node else { throw ConfigError("missing '\(name)'") }
            guard let v = f(node) else { throw ConfigError("'\(name)' has the wrong type") }
            return v
        }
        func strings(_ s: String, _ k: String) throws -> [String] {
            try get(s, k) { v -> [String]? in
                guard let a = v.array else { return nil }
                let strs = a.compactMap(\.string)
                return strs.count == a.count ? strs : nil
            }
        }
        func combos(_ k: String) throws -> [KeyCombo] { try strings("keybinds", k).map(KeyCombo.init(parsing:)) }
        func color(_ k: String) throws -> RGBA { try RGBA(hex: try get("appearance", k, \.string)) }
        func num(_ k: String) throws -> Double { try get("appearance", k, \.double) }

        hotkey = try KeyCombo(parsing: try get(nil, "hotkey", \.string))
        launchAtLogin = try get(nil, "launch_at_login", \.bool)
        search = Search(
            paths: try strings("search", "paths"),
            maxDepth: try get("search", "max_depth", \.int),
            expanded: try get("search", "expanded", \.bool),
            rankByUsage: try get("search", "rank_by_usage", \.bool)
        )
        appearance = Appearance(
            width: try num("width"),
            height: try num("height"),
            topOffset: try num("top_offset"),
            rowHeight: try num("row_height"),
            padding: try num("padding"),
            font: try get("appearance", "font", \.string),
            fontSize: try num("font_size"),
            background: try color("background"),
            foreground: try color("foreground"),
            dimmed: try color("dimmed"),
            accent: try color("accent"),
            working: try color("working"),
            selection: try color("selection"),
            border: try color("border"),
            borderWidth: try num("border_width"),
            cornerRadius: try num("corner_radius"),
            grain: try num("grain"),
            marker: try { () throws -> RGBA? in
                let hex = try get("appearance", "marker", \.string)
                return hex.isEmpty ? nil : try RGBA(hex: hex)
            }(),
            showIcons: try get("appearance", "show_icons", \.bool),
            footer: try get("appearance", "footer", \.bool),
            actionsMenu: try { () throws -> String in
                let side = try get("appearance", "actions_menu", \.string)
                guard side == "left" || side == "right" else {
                    throw ConfigError("appearance.actions_menu must be left or right, not '\(side)'")
                }
                return side
            }(),
            placeholder: try get("appearance", "placeholder", \.string)
        )
        keybinds = Keybinds(
            next: try combos("next"),
            previous: try combos("previous"),
            launch: try combos("launch"),
            close: try combos("close"),
            actions: try combos("actions"),
            setHotkey: try combos("set_hotkey"),
            quit: try combos("quit"),
            forceQuit: try combos("force_quit"),
            restart: try combos("restart"),
            zoomIn: try combos("zoom_in"),
            zoomOut: try combos("zoom_out"),
            zoomReset: try combos("zoom_reset"),
            scrollUp: try combos("scroll_up"),
            scrollDown: try combos("scroll_down"),
            toggleAgents: try combos("toggle_agents")
        )
        func hotkeys(_ key: String) throws -> [String: KeyCombo] {
            try stringTable("hotkeys", key).filter { !$0.value.isEmpty }.mapValues(KeyCombo.init(parsing:))
        }
        let colorHotkey = try get("color_picker", "hotkey", \.string)
        let formatName = try get("color_picker", "format", \.string)
        guard let format = ColorFormat(rawValue: formatName.lowercased()) else {
            throw ConfigError("color_picker.format must be hex, rgb or hsl, not '\(formatName)'")
        }
        colorPicker = ColorPicker(
            hotkey: colorHotkey.isEmpty ? nil : try KeyCombo(parsing: colorHotkey),
            format: format,
            maxItems: max(1, try get("color_picker", "max_items", \.int)),
            placeholder: try get("color_picker", "placeholder", \.string)
        )
        func iconColor(_ k: String, _ fallback: RGBA) throws -> RGBA {
            let hex = try get("icon", k, \.string)
            return hex.isEmpty ? fallback : try RGBA(hex: hex)
        }
        func choice<T: RawRepresentable & CaseIterable>(_ k: String, _: T.Type) throws -> T where T.RawValue == String {
            let name = try get("icon", k, \.string)
            guard let v = T(rawValue: name.lowercased()) else {
                throw ConfigError("icon.\(k) must be one of \(T.allCases.map(\.rawValue).joined(separator: ", ")), not '\(name)'")
            }
            return v
        }
        icon = Icon(
            style: try choice("style", Icon.Style.self),
            shape: try choice("shape", Icon.Shape.self),
            background: try iconColor("background", appearance.background),
            foreground: try iconColor("foreground", appearance.foreground),
            accent: try iconColor("accent", appearance.accent)
        )
        func stringTable(_ section: String, _ key: String) throws -> [String: String] {
            try get(section, key) { v -> [String: String]? in
                guard let t = v.table else { return nil }
                let strs = t.compactMapValues(\.string)
                return strs.count == t.count ? strs : nil
            }
        }
        commandSymbols = try stringTable("commands", "symbols")
        appHotkeys = try hotkeys("apps")
        commandHotkeys = try hotkeys("commands")
        shortcutImports = try strings("apps", "import")
        var exts: [String: ExtensionSettings] = [:]
        for (id, value) in root["extensions"]?.table ?? [:] {
            guard let table = value.table else { throw ConfigError("'extensions.\(id)' must be a table") }
            exts[id] = ExtensionSettings(id: id, table: table)
        }
        extensions = exts
        appShortcuts = Swift.Dictionary(try stringTable("apps", "shortcuts").map { ($0.key.lowercased(), $0.value) },
                                        uniquingKeysWith: { a, _ in a })
    }
}

public enum ConfigLocation {
    public static var url: URL {
        let env = ProcessInfo.processInfo.environment
        let base = env["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config")
        return base.appendingPathComponent("raymarch/config.toml")
    }

    /// Writes the default config if none exists yet.
    @discardableResult
    public static func ensureExists() throws -> URL {
        let url = self.url
        if !FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Config.defaultTOML.write(to: url, atomically: true, encoding: .utf8)
        }
        return url
    }
}
