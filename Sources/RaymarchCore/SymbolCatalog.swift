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

    public init(_ settings: ExtensionSettings) throws {
        cellSize = try settings.int("cell_size")
        guard cellSize > 0 else { throw ConfigError("extensions.symbols.cell_size must be positive") }
        let tone = try settings.string("skin_tone")
        guard let skinTone = SymbolSkinTone(rawValue: tone) else {
            throw ConfigError("extensions.symbols.skin_tone must be empty, light, medium-light, medium, medium-dark or dark")
        }
        self.skinTone = skinTone
    }
}

/// The Unicode emoji catalog and common characters, in picker order.
public struct SymbolCatalog {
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
            searchText = name + " " + keywords
            tones = Set(scalars.lazy.map(\.value).filter { (0x1F3FB...0x1F3FF).contains($0) })
            base = String(String.UnicodeScalarView(scalars.filter { $0.value != 0xFE0F && !(0x1F3FB...0x1F3FF).contains($0.value) }))
        }

        var isToneVariant: Bool { !tones.isEmpty && !base.isEmpty }
    }

    private static let emoji = SymbolData.emoji.split(separator: "\n").map(IndexedEntry.init)
    private static let common = SymbolData.common.split(separator: "\n").map(IndexedEntry.init)

    private let ordered: [IndexedEntry]
    private let entries: [Entry]
    private let byGlyph: [String: Entry]
    private let preferredNames: [String: String]

    public init(skinTone: SymbolSkinTone = .none) {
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
        ordered.append(contentsOf: Self.common)
        ordered.append(contentsOf: demoted)
        ordered.append(contentsOf: variants.filter { !promoted.contains($0.entry.glyph) })

        var seen = Set<String>()
        self.ordered = ordered.filter { seen.insert($0.entry.glyph).inserted }
        entries = self.ordered.map(\.entry)
        byGlyph = Dictionary(uniqueKeysWithValues: entries.map { ($0.glyph, $0) })
        self.preferredNames = preferredNames
    }

    public func search(_ query: String, recent: [String] = []) -> [Entry] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            guard !recent.isEmpty else { return entries }
            let first = recent.compactMap { byGlyph[$0] }
            let seen = Set(first.map(\.glyph))
            return first + entries.filter { !seen.contains($0.glyph) }
        }
        if let exact = byGlyph[text] { return [exact] }

        let terms = Self.words(text)
        guard !terms.isEmpty else { return [] }
        let phrase = terms.joined(separator: " ")
        var exact: [Entry] = []
        var matching: [Entry] = []
        for item in ordered where terms.allSatisfy({ item.searchText.range(of: $0, options: .literal) != nil }) {
            if item.name == phrase || preferredNames[item.entry.glyph] == phrase {
                exact.append(item.entry)
            } else {
                matching.append(item.entry)
            }
        }
        return exact + matching
    }

    public static func recording(_ glyph: String, in recent: [String]) -> [String] {
        [glyph] + recent.lazy.filter { $0 != glyph }.prefix(63)
    }

    private static func words(_ text: String) -> [Substring] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }
    }
}
