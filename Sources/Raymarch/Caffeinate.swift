import AppKit
import RaymarchCore
import IOKit.pwr_mgt

/// Keeps the Mac and its display awake, as `caffeinate -di` does, until turned off. macOS drops the
/// assertion when Raymarch quits, so the choice is saved and `restore` takes it again at the next start.
/// While on, a cup shows in the menu bar; a click on it turns it off.
@MainActor
enum Caffeinate {
    private static var assertion: IOPMAssertionID = 0
    private static var statusItem: NSStatusItem?
    private static let target = Target()

    static var isOn: Bool { assertion != 0 }

    static let savedKey = "caffeinateOn"
    /// Replaced in tests.
    static var defaults = UserDefaults.standard
    static var take: (inout IOPMAssertionID) -> IOReturn = {
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                    "Raymarch: macos:caffeinate" as CFString, &$0)
    }
    /// Told when macOS refuses, with a message for the user.
    static var onFailure: (String) -> Void = { _ in }

    struct Active: Decodable {
        let title, symbol, menuSymbol, tooltip: String
    }
    static let active = try? LuaPlugin.call("macos:caffeinate", "active", true, as: Active.self)

    /// Turns it on again if it was on when Raymarch last stopped, however it stopped.
    static func restore() {
        if defaults.bool(forKey: savedKey) { on() }
    }

    static func on() {
        guard !isOn else { return }
        var id: IOPMAssertionID = 0
        let result = take(&id)
        guard result == kIOReturnSuccess, id != 0 else {
            NSLog("raymarch: caffeinate failed: \(result)")
            onFailure("macOS refused to keep the Mac awake (error \(result))")
            return
        }
        assertion = id
        defaults.set(true, forKey: savedKey)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: active?.menuSymbol ?? "cup.and.saucer.fill", accessibilityDescription: "Caffeinate on")
        item.button?.toolTip = active?.tooltip
        item.button?.target = target
        item.button?.action = #selector(Target.clicked)
        statusItem = item
    }

    static func off() {
        guard isOn else { return }
        IOPMAssertionRelease(assertion)
        assertion = 0
        defaults.removeObject(forKey: savedKey)
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    private final class Target: NSObject {
        @MainActor @objc func clicked() { Caffeinate.off() }
    }
}
