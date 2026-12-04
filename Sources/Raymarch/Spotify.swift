import Foundation

/// Controls Spotify over Apple Events; the first use asks for Automation permission.
enum Spotify {
    private static let queue = DispatchQueue(label: "raymarch.spotify")

    /// Toggles play/pause, launching Spotify first if it is not running.
    static func playPause() {
        queue.async {
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"Spotify\" to playpause")?.executeAndReturnError(&error)
            if let error { NSLog("raymarch: spotify play/pause failed: \(error)") }
        }
    }
}
