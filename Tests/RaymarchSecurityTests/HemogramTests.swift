#if RAYMARCH_BLOOD && canImport(Hemogram)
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
