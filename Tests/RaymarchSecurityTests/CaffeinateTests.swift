import Foundation
import IOKit.pwr_mgt
import Testing
@testable import Raymarch

@MainActor
@Suite(.serialized) struct CaffeinateTests {
    /// Runs `body` with settings of its own, and turns Caffeinate off and puts everything back after.
    private func isolated(_ body: (UserDefaults) throws -> Void) throws {
        let name = "raymarch-caffeinate-\(UUID().uuidString)"
        let own = try #require(UserDefaults(suiteName: name))
        let (defaults, take, onFailure) = (Caffeinate.defaults, Caffeinate.take, Caffeinate.onFailure)
        Caffeinate.defaults = own
        defer {
            Caffeinate.off()
            (Caffeinate.defaults, Caffeinate.take, Caffeinate.onFailure) = (defaults, take, onFailure)
            own.removePersistentDomain(forName: name)
        }
        try body(own)
    }

    @Test func staysOnThroughARestartUntilTurnedOff() throws {
        try isolated { own in
            Caffeinate.restore()
            #expect(!Caffeinate.isOn) // never turned on
            Caffeinate.on()
            #expect(Caffeinate.isOn && own.bool(forKey: Caffeinate.savedKey))
            Caffeinate.off()
            #expect(!Caffeinate.isOn && !own.bool(forKey: Caffeinate.savedKey))
            Caffeinate.restore()
            #expect(!Caffeinate.isOn) // turned off by the user
            own.set(true, forKey: Caffeinate.savedKey) // as a copy that was stopped leaves it
            Caffeinate.restore()
            #expect(Caffeinate.isOn)
        }
    }

    @Test func saysSoWhenMacOSRefuses() throws {
        try isolated { own in
            var messages: [String] = []
            Caffeinate.onFailure = { messages.append($0) }
            Caffeinate.take = { _ in kIOReturnNoResources }
            Caffeinate.on()
            #expect(!Caffeinate.isOn && messages.count == 1)
            #expect(!own.bool(forKey: Caffeinate.savedKey))
            // A refusal at a restart keeps the choice for the next one.
            own.set(true, forKey: Caffeinate.savedKey)
            Caffeinate.restore()
            #expect(!Caffeinate.isOn && messages.count == 2)
            #expect(own.bool(forKey: Caffeinate.savedKey))
        }
    }
}
