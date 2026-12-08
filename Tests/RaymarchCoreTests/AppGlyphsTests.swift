import Testing
@testable import RaymarchCore

@Suite struct AppGlyphsTests {
    @Test func readsNamesAlternativesAndPrefixes() {
        let g = AppGlyphs(script: """
        function __icon_map() {
            case "$1" in
           "Spotifast")
                icon_result=":spotify:"
                ;;
           "Activity Monitor" | "Aktivitätsanzeige")
                icon_result=":activity_monitor:"
                ;;
           "Adobe Bridge"*)
                icon_result=":adobe_bridge:"
                ;;
           *)
                icon_result=":default:"
                ;;
            esac
        }
        """)
        #expect(g.glyph(for: "Spotifast") == ":spotify:")
        #expect(g.glyph(for: "Aktivitätsanzeige") == ":activity_monitor:")
        #expect(g.glyph(for: "Adobe Bridge 2026") == ":adobe_bridge:")
        #expect(g.glyph(for: "Rex") == nil)
        #expect(AppGlyphs(script: "").isEmpty)
    }
}
