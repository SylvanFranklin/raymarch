import AppKit
import Testing
@testable import Raymarch

@MainActor
@Suite(.serialized) struct RegionSelectorTests {
    @Test func captureAndPlaybackKeepOpenOnlyForHotkeys() throws {
        let app = AppDelegate()
        app.activeExtensions = [ScreenshotExtension { nil }, SpotifyExtension()]
        let ids = Set(["screenshot:screen", "screenshot:area", "screenshot:ocr", "spotify:play_pause"])
        #expect(Set(app.commands.filter(\.keepsOpenOnHotkey).map(\.id)) == ids)
        for id in ids {
            let row = try #require(app.appsMode.search(id).first)
            #expect(row.hotkeyTarget == .command(id))
            #expect(!row.keepsOpen)
        }
    }

    @Test func hotkeyPreservesTheCurrentSearchWithoutOpeningAHiddenPanel() {
        _ = NSApplication.shared
        let panel = LauncherPanel(config: .standard)
        defer { panel.dismiss(restoreFocus: false) }
        var visibleAtRun: [Bool] = []
        let command = Command(id: "test", keepsOpenOnHotkey: true) { [unowned panel] in visibleAtRun.append(panel.isVisible) }
        panel.runHotkey(command)
        panel.preview(PanelMode(name: "apps", placeholder: "") { _ in
            PanelResults([PanelItem(title: "First") {}, PanelItem(title: "Second", action: command.run)])
        }, query: "still typing")
        panel.selected = 1
        panel.runHotkey(command)
        #expect(panel.isVisible && panel.query == "still typing" && panel.selected == 1)
        panel.launchSelected()
        #expect(!panel.isVisible)
        #expect(visibleAtRun == [false, true, false])
        panel.preview(panel.mode, query: "  words  ")
        var text: String?
        panel.runHotkey(Command(id: "typed", withText: { text = $0 }) { Issue.record("Expected the typed action") })
        #expect(text == "words" && panel.isVisible)
        panel.runHotkey(Command(id: "always", keepsOpen: true) { visibleAtRun.append(panel.isVisible) })
        panel.runHotkey(Command(id: "ordinary") { visibleAtRun.append(panel.isVisible) })
        #expect(visibleAtRun.suffix(2) == [true, false] && !panel.isVisible)
    }

    // Opt in because these open the real selection panels on every display. No image is captured.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["RAYMARCH_TEST_REGION_SELECTOR"] == "1"))
    func selectionBorrowsFocusFromHotkeyButClosesOnReturn() async throws {
        let app = NSApplication.shared
        let front = NSWorkspace.shared.frontmostApplication
        let launcher = LauncherPanel(config: .standard)
        let selector = launcher.regionSelector
        var closes = 0
        launcher.onVisibilityChange = { if !$0 { closes += 1 } }
        defer {
            selector.cancel()
            launcher.dismiss(restoreFocus: false)
            if app.isActive { front?.activate(options: []) }
        }
        var selections: [CGRect?] = []
        let command = Command(id: "area", keepsOpenOnHotkey: true) { [unowned launcher] in
            launcher.selectRegion(.solid) { selections.append($0) }
        }
        launcher.preview(PanelMode(name: "apps", placeholder: "") { _ in
            PanelResults([PanelItem(title: "area", action: command.run)])
        }, query: "area")
        launcher.makeKey()
        try #require(launcher.isKeyWindow)
        launcher.runHotkey(command)
        try #require(selector.isSelecting && launcher.isVisible && !launcher.isKeyWindow)
        launcher.selectRegion(.dashed) { selections.append($0) }
        selector.cancel()
        #expect(selections == [nil, nil])
        #expect(launcher.isVisible && launcher.isKeyWindow && launcher.query == "area")

        launcher.runHotkey(command)
        let overlay = try #require(app.windows.first { $0.level == .screenSaver && $0.isVisible })
        let view = try #require(overlay.contentView)
        view.mouseDown(with: try mouse(.leftMouseDown, in: overlay, at: 20))
        view.mouseDragged(with: try mouse(.leftMouseDragged, in: overlay, at: 50))
        view.mouseUp(with: try mouse(.leftMouseUp, in: overlay, at: 50))
        #expect(selections.count == 3 && selections[2]?.width == 30)
        #expect(!selector.isSelecting && launcher.isKeyWindow && launcher.isVisible && closes == 0)

        launcher.previousApp = .current
        let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: launcher.windowNumber, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        #expect(launcher.handle(enter) == nil)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        #expect(!launcher.isVisible && selector.isSelecting && closes == 1)
        #expect(selector.previousApp == .current)
        selector.cancel()
        #expect(!launcher.isVisible)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["RAYMARCH_TEST_REGION_SELECTOR"] == "1"))
    func interruptedAndReplacedSelectionsCompleteOnce() throws {
        let app = NSApplication.shared
        let selector = RegionSelector()
        defer { selector.cancel() }
        var cancelled: [RegionSelector.Border] = []
        func begin(_ border: RegionSelector.Border) {
            selector.begin(border: border, color: .white) { rect in
                #expect(rect == nil)
                cancelled.append(border)
            }
        }

        begin(.solid)
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: app)
        #expect(cancelled == [.solid])
        begin(.dashed)
        #expect(cancelled == [.solid])
        let panel = try #require(app.windows.first { $0.level == .screenSaver && $0.isVisible })
        let view = try #require(panel.contentView)
        view.mouseDown(with: try mouse(.leftMouseDown, in: panel, at: 24))
        begin(.solid)
        #expect(panel.isVisible)
        view.mouseUp(with: try mouse(.leftMouseUp, in: panel, at: 24))
        #expect(cancelled == [.solid, .dashed])
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: app)
        selector.cancel()
        #expect(cancelled == [.solid, .dashed, .solid])
    }

    private func mouse(_ type: NSEvent.EventType, in window: NSWindow, at point: CGFloat) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: point, y: point), modifierFlags: [],
                                        timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                        eventNumber: 0, clickCount: 1, pressure: 1))
    }
}
