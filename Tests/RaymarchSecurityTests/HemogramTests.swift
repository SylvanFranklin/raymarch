#if RAYMARCH_HEMOGRAM
import AppKit
import Hemogram
import RaymarchCore
import Testing
@testable import Raymarch

@MainActor
struct HemogramTests {
    @Test func offByDefaultAndListedWhenOn() throws {
        #expect(Config.standard.extensions["hemogram"]?.enabled == false)
        let app = AppDelegate()
        app.config = try Config.parse("[extensions.hemogram]\nenabled = true\nbackground = 0")
        #expect(app.commands.contains { $0.id == "hemogram:open" })
        app.config = try Config.parse("[extensions.hemogram]\nenabled = true\nrefresh = 0")
        #expect(!app.commands.contains { $0.id == "hemogram:open" })
    }

    @Test func countsThisProcess() async throws {
        let monitor = Monitor(), pid = ProcessInfo.processInfo.processIdentifier
        _ = await monitor.sample([pid])
        let reading = try #require(await monitor.sample([pid, -5]))
        let app = try #require(reading.apps.first)
        #expect(reading.apps.count == 1)
        #expect(app.pid == pid)
        #expect(app.helpers.contains { $0.pid == pid && $0.footprint > 0 })
        #expect(app.footprint == app.helpers.reduce(0) { $0 + $1.footprint })
        #expect(!reading.strays.contains { $0.pid == pid })
        #expect(reading.used < reading.total)
        #expect(!reading.findings.isEmpty)
        #expect(reading.clocks.up > 0 && reading.clocks.asleep < reading.clocks.up)
        for c in reading.clocks.clusters { #expect(c.top > 1000 && c.now <= c.top) }
        if let battery = reading.battery { #expect((0...100).contains(battery.charge)) }
    }

    @Test func islandsAttachTakeClicksAndLeave() async throws {
        guard let screen = NSScreen.main else { return }
        let pid = ProcessInfo.processInfo.processIdentifier
        let reading = try #require(await Monitor().sample([pid]))
        let area = screen.visibleFrame
        // Never ordered in, so the test shows nothing.
        let panel = NSWindow(contentRect: NSRect(x: area.midX - 200, y: area.midY - 50, width: 400, height: 260),
                             styleMask: .borderless, backing: .buffered, defer: true)
        let look = Look(background: .black, foreground: .white, dimmed: .gray, accent: .red, border: .gray,
                        borderWidth: 1, cornerRadius: 8, font: .systemFont(ofSize: 12))
        let stage = Stage()
        var picked: Int32?
        stage.onPick = { picked = $0 }
        stage.show(reading, subjects: [pid: .init(name: "Test", icon: nil)], look: look, beside: panel)
        let window = try #require(panel.childWindows?.first), root = try #require(window.contentView)
        #expect(!window.canBecomeKey)
        #expect(root.subviews.count > 10)
        // The space of the launcher itself has no island.
        #expect(root.hitTest(NSPoint(x: area.width / 2, y: area.height / 2)) === root)
        for island in root.subviews where picked == nil {
            let p = NSPoint(x: island.frame.midX, y: island.frame.midY)
            guard let hit = root.hitTest(p) else { continue }
            hit.mouseDown(with: try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        #expect(picked == pid)
        stage.hide()
        #expect(panel.childWindows?.isEmpty != false)
        #expect(root.subviews.isEmpty)
    }

    @Test func compactNumbers() {
        #expect(Format.bytes(0.0) == "0 B")
        #expect(Format.bytes(812.0 * 1_048_576) == "812 MB")
        #expect(Format.bytes(1.5 * 1_073_741_824) == "1.50 GB")
        #expect(Format.bytes(-2048.0) == "-2 KB")
        #expect(Format.percent(0.4) == "<1%")
    }
}
#endif
