import AppKit

/// The Trash of every disk.
enum Trash {
    /// Asks Finder to empty the Trash, as Finder > Empty Trash does, with no question. macOS asks one time
    /// to let Raymarch control Finder. The items can't be got back.
    static func empty() {
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"Finder\" to empty trash")?.executeAndReturnError(&error)
            if let error { NSLog("raymarch: empty_trash: \(error[NSAppleScript.errorMessage] ?? error)") }
        }
    }
}
