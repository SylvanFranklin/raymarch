import Foundation

/// Spotlight queries for file names, and the filtering and ranking of what comes back.
public enum FileSearch {
    /// A Spotlight query matching names with a word starting with any typed word. Spotlight cannot search
    /// the folders of a path, so the other words are checked afterwards with `matches`: "proj home" asks
    /// for names with "proj" or "home" and keeps ~/projects/homelab. Word-start matching uses Spotlight's
    /// index, unlike a substring match, so it answers in milliseconds. Apps are left out: the launcher
    /// lists those already. nil when nothing is typed.
    public static func query(for text: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace).map { escape(String($0)) }.filter { !$0.isEmpty }
        guard !words.isEmpty else { return nil }
        let names = words.map { "kMDItemFSName == \"\($0)*\"cdw" }.joined(separator: " || ")
        return "(\(names)) && kMDItemContentType != \"com.apple.application-bundle\""
    }

    /// Backslashes the characters Spotlight treats specially inside a quoted value.
    static func escape(_ word: String) -> String {
        var out = ""
        for ch in word {
            if ch == "\"" || ch == "\\" || ch == "*" || ch == "?" { out.append("\\") }
            out.append(ch)
        }
        return out
    }

    /// Whether a path is somewhere people don't keep their own files: hidden folders (and files),
    /// or under a folder named in `excluded` (e.g. "Library", "node_modules").
    public static func isNoise(_ path: String, excluded: Set<String>) -> Bool {
        for part in path.split(separator: "/") where part.hasPrefix(".") || excluded.contains(String(part)) { return true }
        return false
    }

    public struct Hit: Equatable, Sendable {
        public let path: String
        public let lastUsed: Date?
        public let modified: Date?
        public init(path: String, lastUsed: Date?, modified: Date?) {
            self.path = path
            self.lastUsed = lastUsed
            self.modified = modified
        }
        public var name: String { (path as NSString).lastPathComponent }
    }

    // Spotlight's "d" modifier also applies when we check the path and rank its matches.
    private static func folded(_ text: String) -> String {
        text.utf8.allSatisfy { $0 < 128 } ? text : text.folding(options: .diacriticInsensitive, locale: nil)
    }

    /// Best first: names that start with what was typed, then names matching more of the typed words,
    /// then files opened from the launcher often and lately (`usage`, a score by path), then
    /// files under an earlier folder of `prefer`, so one copy of a file kept in several places leads.
    /// Then ones opened most recently, ones changed most recently, and shorter names.
    public static func rank(_ hits: [Hit], for text: String, prefer: [String] = [],
                            usage: (String) -> Double = { _ in 0 }) -> [Hit] {
        let typed = folded(text.trimmingCharacters(in: .whitespaces)).lowercased()
        let words = typed.split(whereSeparator: \.isWhitespace)
        guard hits.count > 1 else { return hits }
        let keyed = hits.map { h in
            let name = folded(h.name)
            return (hit: h, prefix: name.lowercased().hasPrefix(typed), words: words.count { hasWord(name, $0) },
             usage: usage(h.path),
             place: prefer.firstIndex { h.path == $0 || h.path.hasPrefix($0 + "/") } ?? prefer.count)
        }
        return keyed.sorted { x, y in
            if x.prefix != y.prefix { return x.prefix }
            if x.words != y.words { return x.words > y.words }
            if x.usage != y.usage { return x.usage > y.usage }
            if x.place != y.place { return x.place < y.place }
            let a = x.hit, b = y.hit
            if a.lastUsed != b.lastUsed { return a.lastUsed ?? .distantPast > b.lastUsed ?? .distantPast }
            if a.modified != b.modified { return a.modified ?? .distantPast > b.modified ?? .distantPast }
            return a.name.count < b.name.count
        }.map(\.hit)
    }

    /// The folders above a path up to `home`, nearest first; none for a path outside it. Opening a file
    /// counts for these too, as zoxide counts a visit, so the folders worked in rise.
    public static func folders(above path: String, home: String) -> [String] {
        guard path.hasPrefix(home + "/") else { return [] }
        var out: [String] = [], dir = (path as NSString).deletingLastPathComponent
        while dir.count > home.count {
            out.append(dir)
            dir = (dir as NSString).deletingLastPathComponent
        }
        return out
    }

    /// Whether a path matches typed text: each word starts a word of the path below `home` (a folder or
    /// the name), and at least one starts a word of the name, as the query asked. What Spotlight returns
    /// is filtered with this, and so are earlier results while a new query runs, so the list never blinks.
    public static func matches(_ path: String, _ text: String, home: String) -> Bool {
        let words = folded(text).lowercased().split(whereSeparator: \.isWhitespace)
        let below = folded(path.hasPrefix(home + "/") ? String(path.dropFirst(home.count)) : path)
        let name = (below as NSString).lastPathComponent
        return words.contains { hasWord(name, $0) } && words.allSatisfy { hasWord(below, $0) }
    }

    /// Whether a word of `s` starts with `word` (lowercase). Words start after punctuation, between
    /// letters and digits, and at a capital after a lowercase letter.
    static func hasWord(_ s: String, _ word: Substring) -> Bool {
        let chars = Array(s), lower = Array(s.lowercased()), w = Array(word)
        guard chars.count == lower.count else { return s.lowercased().contains(word) }
        return chars.indices.contains { i in
            guard i + w.count <= lower.count, lower[i..<i + w.count].elementsEqual(w) else { return false }
            guard i > 0 else { return true }
            let a = chars[i - 1], b = chars[i]
            return !(a.isLetter || a.isNumber) || a.isNumber != b.isNumber || (a.isLowercase && b.isUppercase)
        }
    }

    /// The folder a file is in, with the home folder shown as "~".
    public static func folder(of path: String, home: String) -> String {
        let dir = (path as NSString).deletingLastPathComponent
        if dir == home { return "~" }
        return dir.hasPrefix(home + "/") ? "~" + dir.dropFirst(home.count) : dir
    }
}
