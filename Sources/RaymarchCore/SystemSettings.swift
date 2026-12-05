import Foundation

/// The panes of System Settings and the options inside them, read from the settings extensions macOS
/// ships (/System/Library/ExtensionKit/Extensions): each names its pane, its icon and, in a
/// .searchTerms file per language, the options it has with the words System Settings' own search uses.
public enum SystemSettings {
    public struct Entry: Sendable, Equatable {
        /// The option, or the pane's own name for the pane itself.
        public let title: String
        /// The pane it is in, e.g. "Trackpad".
        public let pane: String
        /// The pane's extension bundle id, e.g. "com.apple.Trackpad-Settings.extension".
        public let paneID: String
        /// Where in the pane the option is; nil for the pane itself.
        public let anchor: String?
        /// Lowercased words that also find it, e.g. "tap, click, scroll".
        public let keywords: String
        /// The pane's SF Symbol, e.g. "magicmouse.fill".
        public let symbol: String?

        public init(title: String, pane: String, paneID: String, anchor: String?, keywords: String = "", symbol: String? = nil) {
            self.title = title
            self.pane = pane
            self.paneID = paneID
            self.anchor = anchor
            self.keywords = keywords.lowercased()
            self.symbol = symbol
        }

        /// Opens System Settings at the pane, and at the option where it supports that.
        public var url: URL? {
            URL(string: "x-apple.systempreferences:" + paneID + (anchor.map { "?" + $0 } ?? ""))
        }
    }

    public static let extensionsDirectory = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions")

    /// Every pane and option installed, in the first of `languages` each pane is translated into.
    public static func load(from directory: URL = extensionsDirectory,
                            languages: [String] = Locale.preferredLanguages) -> [Entry] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return [] }
        var entries: [Entry] = []
        var seenPanes = Set<String>()
        for name in names.sorted() where name.hasSuffix(".appex") {
            let contents = directory.appendingPathComponent(name).appendingPathComponent("Contents")
            guard let info = NSDictionary(contentsOf: contents.appendingPathComponent("Info.plist")) as? [String: Any],
                  let attributes = info["EXAppExtensionAttributes"] as? [String: Any],
                  (attributes["EXExtensionPointIdentifier"] as? String)?.hasPrefix("com.apple.Settings.extension") == true,
                  let settings = attributes["SettingsExtensionAttributes"] as? [String: Any],
                  let id = info["CFBundleIdentifier"] as? String else { continue }
            if settings["allowsXAppleSystemPreferencesURLScheme"] as? Bool == false { continue }
            let resources = contents.appendingPathComponent("Resources")
            // Only panes with a translated name are ones System Settings lists; the rest are internal.
            guard let loctable = NSDictionary(contentsOf: resources.appendingPathComponent("InfoPlist.loctable")) as? [String: Any],
                  let pane = localized(loctable, languages)?["CFBundleDisplayName"] as? String,
                  !pane.isEmpty, seenPanes.insert(id).inserted else { continue }
            let icons = (info["CFBundleIcons"] as? [String: Any])?["ISGraphicIconConfiguration"] as? [String: Any]
            let symbol = icons?["ISSymbolName"] as? String
            entries.append(Entry(title: pane, pane: pane, paneID: id, anchor: nil, symbol: symbol))
            if let terms = searchTerms(in: resources, file: settings["searchTermsFileName"] as? String, languages) {
                entries += options(pane: pane, paneID: id, symbol: symbol, searchTerms: terms)
            }
        }
        return entries
    }

    /// The options in one pane's .searchTerms: anchor → {localizableStrings: [{title, index}]}.
    public static func options(pane: String, paneID: String, symbol: String? = nil, searchTerms: [String: Any]) -> [Entry] {
        var out: [Entry] = []
        var seen = Set<String>()
        for anchor in searchTerms.keys.sorted() {
            guard let strings = (searchTerms[anchor] as? [String: Any])?["localizableStrings"] as? [[String: Any]] else { continue }
            for s in strings {
                guard let title = (s["title"] as? String)?.trimmingCharacters(in: .whitespaces), !title.isEmpty,
                      title != pane, seen.insert(title.lowercased()).inserted else { continue }
                out.append(Entry(title: title, pane: pane, paneID: paneID, anchor: anchor,
                                 keywords: s["index"] as? String ?? "", symbol: symbol))
            }
        }
        return out
    }

    /// Entries for a query, best first: by name (panes before their options), then by the pane's name
    /// or a keyword, then by every word of the query appearing somewhere in the entry.
    public static func search(_ query: String, in entries: [Entry], limit: Int) -> [Entry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        let words = q.split(separator: " ").map(String.init)
        var hits: [(entry: Entry, score: Int)] = []
        for e in entries {
            var best = Fuzzy.score(q, e.title).map { $0 + (e.anchor == nil ? 100 : 0) } ?? -1
            if best < 1000 {
                if e.keywords.split(separator: ",").contains(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix(q) }) {
                    best = max(best, 800)
                } else if e.anchor != nil, words.count > 1 || q.count >= 3 {
                    let text = (e.title + " " + e.pane + " " + e.keywords).lowercased()
                    if words.allSatisfy({ text.contains($0) }) { best = max(best, 600) }
                }
            }
            if best > 0 { hits.append((e, best)) }
        }
        hits.sort { $0.score != $1.score ? $0.score > $1.score : $0.entry.title.count < $1.entry.title.count }
        return hits.prefix(limit).map(\.entry)
    }

    private static func localized(_ table: [String: Any], _ languages: [String]) -> [String: Any]? {
        for lang in candidates(languages) { if let t = table[lang] as? [String: Any] { return t } }
        return nil
    }

    private static func searchTerms(in resources: URL, file: String?, _ languages: [String]) -> [String: Any]? {
        guard let file else { return nil }
        for lang in candidates(languages) {
            let url = resources.appendingPathComponent("\(lang).lproj/\(file).searchTerms")
            if let d = NSDictionary(contentsOf: url) as? [String: Any] { return d }
        }
        return nil
    }

    /// "en-GB" → en_GB, en; always ending in en, then the other Englishes: panes developed in English
    /// often have no "en" entry, only en_GB and en_AU.
    static func candidates(_ languages: [String]) -> [String] {
        var out: [String] = []
        for l in languages {
            let full = l.replacingOccurrences(of: "-", with: "_")
            out.append(full)
            if let base = full.split(separator: "_").first { out.append(String(base)) }
        }
        out.append("en")
        if out.contains(where: { $0.hasPrefix("en") }) { out += ["en_GB", "en_AU"] }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }
}
