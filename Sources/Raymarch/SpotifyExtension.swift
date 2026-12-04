import Foundation

/// Controls Spotify over Apple Events; the first use asks for Automation permission.
@MainActor
final class SpotifyExtension: LauncherExtension {
    static let id = "spotify"
    private static let queue = DispatchQueue(label: "raymarch.spotify")

    var commands: [Command] {
        [Command(id: "play_pause", title: "Spotify Play/Pause") { Self.tell("playpause") }]
    }

    /// Sends Spotify a command, launching it first if it is not running.
    private static func tell(_ command: String) {
        queue.async {
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"Spotify\" to \(command)")?.executeAndReturnError(&error)
            if let error { NSLog("raymarch: spotify \(command) failed: \(error)") }
        }
    }
}
