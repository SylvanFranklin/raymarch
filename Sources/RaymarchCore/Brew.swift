import Foundation

/// Reading `brew install` / `brew uninstall` / `brew upgrade` searches and output, for the brew entry in the launcher.
public enum Brew {
    public enum Action: String, Sendable {
        case install, uninstall, upgrade

        /// Words for the entry: "Install", "Installing", "Installed"; "Upgrade", "Upgrading", "Upgraded".
        public var verb: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
        private var stem: String { verb.hasSuffix("e") ? String(verb.dropLast()) : verb }
        public var ongoing: String { stem + "ing" }
        public var past: String { stem + "ed" }
    }

    /// The action and the words after it in a search, e.g. (.install, ["--cask", "firefox"]); nil when
    /// the query isn't a brew install/uninstall or names nothing yet. "remove" and "rm" mean uninstall.
    /// "brew upgrade" needs no name: on its own it upgrades everything.
    public static func command(fromQuery query: String) -> (action: Action, args: [String])? {
        // Nearly every search is not a brew command: tell from its first letter, before splitting it up.
        if let first = query.utf8.first(where: { $0 > 0x20 }), first < 0x80, first | 0x20 != UInt8(ascii: "b") { return nil }
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count >= 2, words[0].lowercased() == "brew" else { return nil }
        let action: Action
        switch words[1].lowercased() {
        case "install": action = .install
        case "uninstall", "remove", "rm": action = .uninstall
        case "upgrade": action = .upgrade
        default: return nil
        }
        guard words.count >= 3 || action == .upgrade else { return nil }
        return (action, Array(words.dropFirst(2)))
    }

    /// A short status for one line of brew output; nil for lines not worth showing.
    public static func status(forLine raw: String) -> String? {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return nil }
        if line.hasPrefix("==> ") {
            let rest = String(line.dropFirst(4))
            if rest.hasPrefix("Downloading ") { return "Downloading " + downloadName(String(rest.dropFirst(12))) }
            if rest.hasPrefix("Pouring ") {
                let file = rest.dropFirst(8)
                return "Pouring " + (file.components(separatedBy: "--").first ?? String(file))
            }
            return shorten(rest)
        }
        if line.hasPrefix("🍺") {
            let rest = line.dropFirst().trimmingCharacters(in: .whitespaces)
            // "/opt/homebrew/Cellar/wget/1.24.5: 92 files, 4.5MB"
            let parts = rest.components(separatedBy: ": ")
            let path = parts[0].split(separator: "/").map(String.init)
            if let i = path.firstIndex(where: { $0 == "Cellar" || $0 == "Caskroom" }), i + 2 < path.count {
                let detail = parts.count > 1 ? " (\(parts[1]))" : ""
                return "Installed \(path[i + 1]) \(path[i + 2])" + detail
            }
            return shorten(rest)
        }
        // "Uninstalling /opt/homebrew/Cellar/wget/1.24.5... (92 files, 4.5MB)"
        if line.hasPrefix("Uninstalling /") {
            let rest = line.dropFirst("Uninstalling ".count)
            let pathPart = rest.components(separatedBy: "...").first ?? String(rest)
            let detail = rest.range(of: "(").map { " " + rest[$0.lowerBound...] } ?? ""
            let path = pathPart.split(separator: "/").map(String.init)
            if let i = path.firstIndex(where: { $0 == "Cellar" || $0 == "Caskroom" }), i + 2 < path.count {
                return "Removed \(path[i + 1]) \(path[i + 2])" + detail
            }
            return shorten(String(line))
        }
        if line.hasPrefix("Warning: ") { return shorten(String(line.dropFirst(9))) }
        if line.hasPrefix("Error: ") { return shorten(String(line.dropFirst(7))) }
        return nil
    }

    /// Whether a line reports a failure, so it can be shown as the reason once brew exits.
    public static func isError(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).hasPrefix("Error: ")
    }

    /// The package a download URL is for: the name before "blobs" on ghcr.io, otherwise the file name.
    private static func downloadName(_ url: String) -> String {
        let path = (URL(string: url)?.path ?? url).split(separator: "/").map(String.init)
        if let i = path.firstIndex(of: "blobs"), i > 0 { return path[i - 1] }
        return path.last ?? url
    }

    private static func shorten(_ s: String, to limit: Int = 60) -> String {
        s.count > limit ? String(s.prefix(limit - 1)) + "…" : s
    }
}
