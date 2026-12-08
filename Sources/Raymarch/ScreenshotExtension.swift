import AppKit
import Vision

/// Screen captures to the clipboard: screenshot:screen (every display), screenshot:area (drag a region)
/// and screenshot:ocr (drag a region, copy the text in it). All need Screen Recording permission;
/// macOS asks the first time.
@MainActor
final class ScreenshotExtension: LauncherExtension {
    static let id = "screenshot"

    var commands: [Command] {
        [Command(id: "screen", title: "screen") { [unowned self] in image(interactive: false) },
         Command(id: "area", title: "area") { [unowned self] in image(interactive: true) },
         Command(id: "ocr", title: "ocr") { [unowned self] in capture() }]
    }

    private static var asked = false

    /// macOS ties the permission to the signature the app had at the grant. After the signature changes
    /// (an ad hoc build replaced by a signed one) the old grant shows as on in System Settings but does
    /// not apply, and its switch does not repair it. So the first refusal after a start removes the
    /// old grant, and macOS asks again for the current signature.
    private static var allowed: Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        // The preflight answer does not change until a restart. screencapture is a new process and gets
        // the current answer, so a grant given after the request applies immediately.
        if asked { return true }
        asked = true
        if let id = Bundle.main.bundleIdentifier {
            let reset = Process()
            reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            reset.arguments = ["reset", "ScreenCapture", id]
            reset.standardOutput = FileHandle.nullDevice
            reset.standardError = FileHandle.nullDevice
            if (try? reset.run()) != nil { reset.waitUntilExit() }
        }
        CGRequestScreenCaptureAccess()
        NSLog("raymarch: grant Screen Recording permission to capture the screen")
        return false
    }

    /// An image of the screen, or of a dragged region, put on the clipboard by screencapture itself.
    private func image(interactive: Bool) {
        guard !running, Self.allowed else { return }
        running = true
        // -c: to the clipboard; -x: no sound; -i: drag a region (space toggles window mode, escape cancels);
        // -o: no window shadow.
        let args = interactive ? ["-c", "-x", "-i", "-o"] : ["-c", "-x"]
        // Give the launcher a moment to fade out so it isn't in the picture.
        DispatchQueue.main.asyncAfter(deadline: .now() + (interactive ? 0 : 0.25)) { [self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = args
            process.terminationHandler = { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self.running = false } }
            }
            do { try process.run() } catch {
                running = false
                NSLog("raymarch: could not start screencapture: \(error)")
            }
        }
    }

    private var running = false

    /// Drag a region; the text Vision recognizes in it is copied.
    private func capture() {
        guard !running, Self.allowed else { return }
        running = true
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("raymarch-ocr-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        // -i: drag a region (space toggles window mode, escape cancels); -x: no sound; -o: no window shadow.
        process.arguments = ["-i", "-x", "-o", file.path]
        process.terminationHandler = { _ in
            let text = Self.recognize(file)
            try? FileManager.default.removeItem(at: file)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.running = false
                    self.finish(text)
                }
            }
        }
        do { try process.run() } catch {
            running = false
            NSLog("raymarch: could not start screencapture: \(error)")
        }
    }

    private func finish(_ text: String?) {
        guard let text else { return } // cancelled
        guard !text.isEmpty else { NSSound.beep(); return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// The recognized lines in reading order; nil when there is no image (the capture was cancelled).
    nonisolated private static func recognize(_ file: URL) -> String? {
        guard let image = NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch {
            NSLog("raymarch: text recognition failed: \(error)")
            return ""
        }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
