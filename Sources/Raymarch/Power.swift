import AppKit

/// Sleeps, restarts or shuts down the Mac.
enum Power {
    /// Sleeps the display and system right away.
    static func sleep() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = ["sleepnow"]
        do { try task.run() } catch { NSLog("raymarch: sleep failed: \(error)") }
    }

    /// Asks loginwindow to restart; apps may still ask to save their documents.
    static func restart() { send("rest") }

    /// Asks loginwindow to shut down; apps may still ask to save their documents.
    static func shutDown() { send("shut") }

    /// Sends a core-suite event to loginwindow, as in Apple's QA1134.
    private static func send(_ code: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.loginwindow")
            let event = NSAppleEventDescriptor(eventClass: fourCC("aevt"), eventID: fourCC(code),
                                               targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID),
                                               transactionID: AETransactionID(kAnyTransactionID))
            do { _ = try event.sendEvent(options: [.noReply], timeout: 10) }
            catch { NSLog("raymarch: power event \(code) failed: \(error)") }
        }
    }

    private static func fourCC(_ s: String) -> FourCharCode {
        s.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }
}
