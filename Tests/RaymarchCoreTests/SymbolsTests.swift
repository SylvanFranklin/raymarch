import Testing
@testable import RaymarchCore

@Suite struct SymbolsTests {
    private static let catalog = SymbolCatalog()

    @Test func searchesNamesAndKeywords() {
        let catalog = Self.catalog
        #expect(catalog.search("HEART").contains { $0.glyph == "❤️" })
        #expect(catalog.search("smile").contains { $0.glyph == "😀" })
        #expect(catalog.search("arrow left").contains { $0.glyph == "←" })
        #expect(catalog.search("check mark").contains { $0.glyph == "✓" })
        #expect(catalog.search("Sterling").contains { $0.glyph == "£" })
        #expect(catalog.search("keyboard command").first?.glyph == "⌘")
        #expect(catalog.search("Greek omega").contains { $0.glyph == "Ω" })
        #expect(catalog.search("box drawing").contains { $0.glyph == "└" })
        #expect(catalog.search("integral math").contains { $0.glyph == "∫" })
        #expect(catalog.search("zzyzxyz").isEmpty)
    }

    @Test func includesSequencesAndComponents() {
        let catalog = Self.catalog
        #expect(SymbolData.emoji.split(separator: "\n").count == 3972)
        #expect(catalog.search("🫪").first?.name == "distorted face")
        #expect(catalog.search("lighthouse").first?.codePoints == "U+1F6D9")
        #expect(catalog.search("Omani rial").first?.codePoints == "U+20C4")
        #expect(catalog.search("🇺🇸").first?.codePoints == "U+1F1FA U+1F1F8")
        #expect(catalog.search("1️⃣").first?.codePoints == "U+0031 U+FE0F U+20E3")
        #expect(catalog.search("👨‍👩‍👧‍👦").first?.codePoints == "U+1F468 U+200D U+1F469 U+200D U+1F467 U+200D U+1F466")
        #expect(catalog.search("🏻").first?.codePoints == "U+1F3FB")
        #expect(catalog.search("⌘").first?.codePoints == "U+2318")
    }

    @Test func prefersConfiguredSkinTone() {
        let catalog = SymbolCatalog(skinTone: .mediumDark)
        #expect(catalog.search("thumbs up").first?.glyph == "👍🏾")
        #expect(catalog.search("thumbs up light").first?.glyph == "👍🏻")
        #expect(Self.catalog.search("thumbs up").first?.glyph == "👍")
        #expect(catalog.search("").count == Self.catalog.search("").count)
    }

    @Test func keepsRecentGlyphsFirstOnlyForEmptyQueries() {
        let catalog = Self.catalog
        let recent = SymbolCatalog.recording("✓", in: ["⌘", "✓"])
        #expect(recent == ["✓", "⌘"])
        #expect(catalog.search(" ", recent: ["removed"] + recent).prefix(2).map(\.glyph) == recent)
        #expect(catalog.search("", recent: recent).filter { $0.glyph == "✓" }.count == 1)
        #expect(catalog.search("heart", recent: recent) == catalog.search("heart"))
        #expect(SymbolCatalog.recording("✓", in: (0..<100).map(String.init)).count == 64)
    }

    @Test func settingsAndCommandDefaults() throws {
        let defaults = Config.standard
        let settings = try #require(defaults.extensions["symbols"])
        #expect(settings.enabled)
        #expect(try SymbolPickerSettings(settings).cellSize == 52)
        #expect(try SymbolPickerSettings(settings).skinTone == SymbolSkinTone.none)
        #expect(defaults.commandSymbols["symbols:search"] == "face.smiling")
        #expect(CommandDescriptions.all["symbols:search"] != nil)

        let changed = try Config.parse("""
        [extensions.symbols]
        cell_size = 64
        skin_tone = "medium-light"
        """)
        let custom = try SymbolPickerSettings(#require(changed.extensions["symbols"]))
        #expect(custom.cellSize == 64)
        #expect(custom.skinTone == .mediumLight)

        let invalid = try Config.parse("[extensions.symbols]\ncell_size = 0")
        let invalidSize = try #require(invalid.extensions["symbols"])
        #expect(throws: ConfigError.self) { try SymbolPickerSettings(invalidSize) }
    }
}
