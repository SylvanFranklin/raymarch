import Foundation
import Testing
@testable import RaymarchCore

@Suite struct SystemSettingsTests {
    let terms: [String: Any] = [
        "mouseTab": ["localizableStrings": [
            ["title": "Mouse sensitivity", "index": "double-click, click, track, speed, cursor, pointer"],
            ["title": "Mouse buttons", "index": "primary, secondary, scroll, wheel"],
            ["title": "Mouse buttons", "index": "duplicate"],
        ]],
    ]

    var entries: [SystemSettings.Entry] {
        [SystemSettings.Entry(title: "Mouse", pane: "Mouse", paneID: "com.apple.Mouse-Settings.extension", anchor: nil)]
            + SystemSettings.options(pane: "Mouse", paneID: "com.apple.Mouse-Settings.extension", searchTerms: terms)
            + [SystemSettings.Entry(title: "Wallpaper", pane: "Wallpaper", paneID: "com.apple.Wallpaper-Settings.extension", anchor: nil)]
    }

    @Test func readsOptionsOncePerTitle() {
        let opts = SystemSettings.options(pane: "Mouse", paneID: "m", searchTerms: terms)
        #expect(opts.map(\.title) == ["Mouse sensitivity", "Mouse buttons"])
        #expect(opts[0].anchor == "mouseTab")
        #expect(opts[0].url?.absoluteString == "x-apple.systempreferences:m?mouseTab")
    }

    @Test func ranksPanesThenOptionsThenKeywords() {
        #expect(SystemSettings.search("mouse", in: entries, limit: 5).map(\.title) == ["Mouse", "Mouse buttons", "Mouse sensitivity"])
        #expect(SystemSettings.search("pointer", in: entries, limit: 5).map(\.title) == ["Mouse sensitivity"])
        #expect(SystemSettings.search("mouse scroll", in: entries, limit: 5).map(\.title) == ["Mouse buttons"])
        #expect(SystemSettings.search("wallp", in: entries, limit: 5).first?.title == "Wallpaper")
        #expect(SystemSettings.search(" ", in: entries, limit: 5).isEmpty)
    }

    @Test func languageFallbacks() {
        #expect(SystemSettings.candidates(["en-GB", "fr"]) == ["en_GB", "en", "fr", "en_AU"])
    }

    @Test func readsTheInstalledPanes() {
        let all = SystemSettings.load(languages: ["en"])
        // Only meaningful on a Mac with System Settings extensions (macOS 13+).
        guard !all.isEmpty else { return }
        #expect(all.contains { $0.title == "Wallpaper" && $0.anchor == nil })
        #expect(all.contains { $0.anchor != nil })
    }
}
