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
        public var maxResults: Int
    }

    public struct Appearance {
        public var width: Double
        public var rowHeight: Double
        public var padding: Double
        public var font: String
        public var fontSize: Double
        public var background: RGBA
        public var foreground: RGBA
        public var dimmed: RGBA
        public var selection: RGBA
        public var cornerRadius: Double
        public var showIcons: Bool
        public var placeholder: String
    }

    public struct Keybinds {
        public var next: [KeyCombo]
        public var previous: [KeyCombo]
        public var launch: [KeyCombo]
        public var close: [KeyCombo]
    }

    public var hotkey: KeyCombo
    public var search: Search
    public var appearance: Appearance
    public var keybinds: Keybinds

    /// The default config; it is also written out verbatim on first run, so it doubles as documentation.
    public static let defaultTOML = """
    # Raymarch configuration. Any key left out falls back to the default shown here.

    # Global shortcut that shows/hides the launcher.
    hotkey = "alt+space"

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
    max_results = 8

    [appearance]
    width = 640
    row_height = 40
    padding = 10
    font = ""            # empty = system font
    font_size = 18
    background = "#1e1e2ef2"
    foreground = "#cdd6f4"
    dimmed = "#7f849c"
    selection = "#45475a"
    corner_radius = 14
    show_icons = true
    placeholder = "Search apps…"

    # Keys inside the launcher. Each action takes a list of combos.
    [keybinds]
    next = ["down", "ctrl+n", "tab"]
    previous = ["up", "ctrl+p", "shift+tab"]
    launch = ["return"]
    close = ["escape"]

    """

    public static var standard: Config { try! parse("") }

    /// Parses user TOML layered over the defaults.
    public static func parse(_ text: String) throws -> Config {
        let defaults = try TOMLParser.parse(defaultTOML)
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
        search = Search(
            paths: try strings("search", "paths"),
            maxDepth: try get("search", "max_depth", \.int),
            maxResults: max(1, try get("search", "max_results", \.int))
        )
        appearance = Appearance(
            width: try num("width"),
            rowHeight: try num("row_height"),
            padding: try num("padding"),
            font: try get("appearance", "font", \.string),
            fontSize: try num("font_size"),
            background: try color("background"),
            foreground: try color("foreground"),
            dimmed: try color("dimmed"),
            selection: try color("selection"),
            cornerRadius: try num("corner_radius"),
            showIcons: try get("appearance", "show_icons", \.bool),
            placeholder: try get("appearance", "placeholder", \.string)
        )
        keybinds = Keybinds(
            next: try combos("next"),
            previous: try combos("previous"),
            launch: try combos("launch"),
            close: try combos("close")
        )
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
