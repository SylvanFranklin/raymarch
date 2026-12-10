import Foundation

public enum SymbolSkinTone: String, CaseIterable, Sendable {
    case none = ""
    case light
    case mediumLight = "medium-light"
    case medium
    case mediumDark = "medium-dark"
    case dark

    fileprivate var scalar: UInt32? {
        switch self {
        case .none: return nil
        case .light: return 0x1F3FB
        case .mediumLight: return 0x1F3FC
        case .medium: return 0x1F3FD
        case .mediumDark: return 0x1F3FE
        case .dark: return 0x1F3FF
        }
    }
}

public struct SymbolPickerSettings {
    public let cellSize: Int
    public let skinTone: SymbolSkinTone
    public let emojiPlaceholder: String
    public let unicodePlaceholder: String

    public init(_ settings: ExtensionSettings) throws {
        emojiPlaceholder = try settings.string("emoji_placeholder")
        unicodePlaceholder = try settings.string("unicode_placeholder")
        cellSize = try settings.int("cell_size")
        guard cellSize > 0 else { throw ConfigError("extensions.symbols.cell_size must be positive") }
        let tone = try settings.string("skin_tone")
        guard let skinTone = SymbolSkinTone(rawValue: tone) else {
            throw ConfigError("extensions.symbols.skin_tone must be empty, light, medium-light, medium, medium-dark or dark")
        }
        self.skinTone = skinTone
    }
}

/// Which characters a catalog holds: the emoji, or every named Unicode character.
public enum SymbolKind: String, CaseIterable, Sendable {
    case emoji
    case unicode
}

/// The Unicode emoji catalog, or the named Unicode characters with common ones first, in picker order.
public struct SymbolCatalog: Sendable {
    public struct Entry: Equatable, Sendable {
        public let glyph: String
        public let name: String
        public let codePoints: String
    }

    private struct IndexedEntry {
        let entry: Entry
        let name: String
        let searchText: String
        let tones: Set<UInt32>
        let base: String

        init(_ line: Substring) {
            let parts = line.split(separator: "\t")
            let codes = parts[0].split(separator: " ")
            let scalars = codes.map { UnicodeScalar(UInt32($0, radix: 16)!)! }
            let glyph = String(String.UnicodeScalarView(scalars))
            entry = Entry(glyph: glyph, name: String(parts[1]),
                          codePoints: codes.map { "U+" + $0 }.joined(separator: " "))
            name = SymbolCatalog.words(entry.name).joined(separator: " ")
            let keywords = parts.count > 2 ? SymbolCatalog.words(String(parts[2])).joined(separator: " ") : ""
            searchText = name + " " + keywords + " " + codes.joined(separator: " ").lowercased()
            tones = Set(scalars.lazy.map(\.value).filter { (0x1F3FB...0x1F3FF).contains($0) })
            base = String(String.UnicodeScalarView(scalars.filter { $0.value != 0xFE0F && !(0x1F3FB...0x1F3FF).contains($0.value) }))
        }

        init(_ scalar: Unicode.Scalar, name rawName: String) {
            let hex = String(scalar.value, radix: 16, uppercase: true)
            let code = String(repeating: "0", count: max(0, 4 - hex.count)) + hex
            entry = Entry(glyph: String(Character(scalar)), name: rawName.lowercased(), codePoints: "U+" + code)
            name = SymbolCatalog.words(entry.name).joined(separator: " ")
            searchText = name + " " + code.lowercased()
            tones = []
            base = entry.glyph
        }

        var isToneVariant: Bool { !tones.isEmpty && !base.isEmpty }
    }

    private static let emoji = SymbolData.emoji.split(separator: "\n").map(IndexedEntry.init)
    private static let common = SymbolData.common.split(separator: "\n").map(IndexedEntry.init)
    /// Every assigned, printable scalar that has a name, after the common ones. Made once, when first used.
    private static let named: [IndexedEntry] = {
        let skipped: Set<Unicode.GeneralCategory> = [.control, .surrogate, .privateUse, .unassigned, .format,
                                                     .lineSeparator, .paragraphSeparator]
        var found: [IndexedEntry] = []
        found.reserveCapacity(40_000)
        for value in UInt32(0x20)...0x10FFFF {
            guard let scalar = Unicode.Scalar(value) else { continue }
            let properties = scalar.properties
            guard !skipped.contains(properties.generalCategory), let name = properties.name else { continue }
            found.append(IndexedEntry(scalar, name: name))
        }
        return found
    }()

    private let ordered: [IndexedEntry]
    private let entries: [Entry]
    /// The search text of every entry, in order, each ended by a newline, for one fast scan per term.
    private let haystack: [UInt8]
    /// Where each entry's text starts in haystack.
    private let starts: [Int]
    private let byGlyph: [String: Entry]
    private let preferredNames: [String: String]

    public init(_ kind: SymbolKind = .emoji, skinTone: SymbolSkinTone = .none) {
        if kind == .unicode {
            var seen = Set<String>()
            ordered = (Self.common + Self.named).filter { seen.insert($0.entry.glyph).inserted }
            entries = ordered.map(\.entry)
            byGlyph = Dictionary(entries.map { ($0.glyph, $0) }, uniquingKeysWith: { first, _ in first })
            preferredNames = [:]
            (haystack, starts) = Self.index(ordered)
            return
        }
        let variants = Self.emoji.filter(\.isToneVariant)
        let preferred = skinTone.scalar.map { tone in
            Dictionary(variants.filter { $0.tones == [tone] }.map { ($0.base, $0) },
                       uniquingKeysWith: { first, _ in first })
        } ?? [:]
        var promoted = Set<String>()
        var demoted: [IndexedEntry] = []
        var preferredNames: [String: String] = [:]
        var ordered: [IndexedEntry] = []
        for item in Self.emoji where !item.isToneVariant {
            if let variant = preferred[item.base], promoted.insert(variant.entry.glyph).inserted {
                ordered.append(variant)
                preferredNames[variant.entry.glyph] = item.name
                demoted.append(item)
            } else {
                ordered.append(item)
            }
        }
        ordered.append(contentsOf: demoted)
        ordered.append(contentsOf: variants.filter { !promoted.contains($0.entry.glyph) })

        var seen = Set<String>()
        self.ordered = ordered.filter { seen.insert($0.entry.glyph).inserted }
        entries = self.ordered.map(\.entry)
        byGlyph = Dictionary(uniqueKeysWithValues: entries.map { ($0.glyph, $0) })
        self.preferredNames = preferredNames
        (haystack, starts) = Self.index(self.ordered)
    }

    private static func index(_ items: [IndexedEntry]) -> ([UInt8], [Int]) {
        var bytes: [UInt8] = []
        var starts: [Int] = []
        starts.reserveCapacity(items.count)
        for item in items {
            starts.append(bytes.count)
            bytes.append(contentsOf: item.searchText.utf8)
            bytes.append(10)
        }
        return (bytes, starts)
    }

    /// Indexes of the entries whose search text has every term.
    private func matches(_ terms: [Substring]) -> [Int] {
        var found: [Int]?
        for term in terms {
            let needle = Array(term.utf8)
            var allowed: [Bool]?
            if let found {
                var mask = [Bool](repeating: false, count: starts.count)
                for index in found { mask[index] = true }
                allowed = mask
            }
            var hits: [Int] = []
            haystack.withUnsafeBytes { hay in
                needle.withUnsafeBytes { pin in
                    guard let base = hay.baseAddress, let nb = pin.baseAddress else { return }
                    var at = 0
                    while at < hay.count, let p = memmem(base + at, hay.count - at, nb, pin.count) {
                        let offset = base.distance(to: p)
                        var low = 0, high = starts.count - 1
                        while low < high {
                            let mid = (low + high + 1) / 2
                            if starts[mid] <= offset { low = mid } else { high = mid - 1 }
                        }
                        if allowed?[low] ?? true { hits.append(low) }
                        at = low + 1 < starts.count ? starts[low + 1] : hay.count
                    }
                }
            }
            found = hits
            if hits.isEmpty { break }
        }
        return found ?? []
    }

    public func search(_ query: String, recent: [String] = []) -> [Entry] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            guard !recent.isEmpty else { return entries }
            let first = recent.compactMap { byGlyph[$0] }
            let seen = Set(first.map(\.glyph))
            return first + entries.filter { !seen.contains($0.glyph) }
        }
        let glyph = byGlyph[text]
        if let glyph, !text.unicodeScalars.allSatisfy({ $0.isASCII && $0.properties.isAlphabetic || ("0"..."9").contains($0) }) {
            return [glyph]
        }
        if let scalar = Self.codePoint(text), let exact = byGlyph[String(Character(scalar))] { return [exact] }

        let terms = Self.words(text)
        guard !terms.isEmpty else { return [] }
        let phrase = terms.joined(separator: " ")
        var exact: [Entry] = []
        var matching: [Entry] = []
        for index in matches(terms) {
            let item = ordered[index]
            if item.entry == glyph { continue }
            if item.name == phrase || preferredNames[item.entry.glyph] == phrase {
                exact.append(item.entry)
            } else {
                matching.append(item.entry)
            }
        }
        return (glyph.map { [$0] } ?? []) + exact + matching
    }

    /// "U+2318", "u+2318" or "0x2318" as a scalar.
    static func codePoint(_ text: String) -> Unicode.Scalar? {
        let lower = text.lowercased()
        guard let prefix = ["u+", "0x"].first(where: lower.hasPrefix) else { return nil }
        return UInt32(lower.dropFirst(prefix.count), radix: 16).flatMap(Unicode.Scalar.init)
    }

    public static func recording(_ glyph: String, in recent: [String]) -> [String] {
        [glyph] + recent.lazy.filter { $0 != glyph }.prefix(63)
    }

    private static func words(_ text: String) -> [Substring] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }
    }
}
