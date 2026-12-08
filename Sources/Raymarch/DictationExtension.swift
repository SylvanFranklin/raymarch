import AppKit
import AVFoundation
import RaymarchCore
import RaymarchSpeech

/// Dictation: hold a key, speak, release, and what was said is pasted at the cursor. The speech is
/// recognized on this Mac, in one pass when the key is released. With tap on, a tap of the key starts
/// a recording that the next tap ends. Every dictation is appended to
/// dictation.jsonl, and dictation:history lists them, newest first; choosing one pastes it again.
/// dictation:model lists the models in the models folder; choosing one writes it to the config as model.
@MainActor
final class DictationExtension: LauncherExtension {
    static let id = "dictation"
    private let host: ExtensionHost
    private var key = HoldKey.rightOption
    private var placeholder = ""
    private var hold = DictationHold()
    private var pressed = DispatchTime.now()
    /// Made when the extension is turned on, so that nothing touches the microphone while it is off.
    private var recorder: Recorder?
    private var transcriber = Transcriber()
    /// The folder the model was loaded from.
    private var model: String?
    private var models = ""
    private var monitors: [Any] = []
    /// A short bar at the bottom of the screen while the microphone is open. After a tap the key is no
    /// longer held, and nothing else would say that a recording is still going.
    private lazy var mark: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }()
    private var marked = false
    /// Read each time the list opens.
    private var entries: [Dictation] = []

    init(host: ExtensionHost) { self.host = host }

    func apply(_ s: ExtensionSettings) throws {
        let name = try s.string("key")
        guard let key = HoldKey(rawValue: name) else {
            throw ConfigError("extensions.dictation.key must be one of \(HoldKey.allCases.map(\.rawValue).joined(separator: ", ")), not '\(name)'")
        }
        self.key = key
        placeholder = try s.string("placeholder")
        hold.tapLatches = try s.bool("tap")
        models = try s.path("models")
        let model = try s.path("model")
        if model != self.model {
            // Loading takes a few seconds, so it is done now and the model kept, not at the first dictation.
            self.model = model
            Task { [transcriber] in
                do { try await transcriber.load(from: URL(fileURLWithPath: model)) }
                catch { NSLog("raymarch: could not load the speech model in \(model): \(error)") }
            }
        }
        guard monitors.isEmpty else { return }
        recorder = Recorder()
        // Watching keys in other apps and pasting both need Accessibility; ask for it and the microphone
        // now instead of losing the first dictation to the prompts.
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] in self?.saw($0) } as Any,
            NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] in self?.saw($0); return $0 } as Any,
        ]
    }

    func disable() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        recorder = nil
        showMark()
        transcriber = Transcriber()
        model = nil
        hold = DictationHold()
    }

    var commands: [Command] {
        [Command(id: "history", title: "history") { [unowned self] in
            entries = DictationLog.load(from: DictationLog.storeURL)
            host.present(mode, "")
        }, Command(id: "model", title: "model") { [unowned self] in
            host.present(modelMode, "")
        }]
    }

    // MARK: Holding the key

    private func saw(_ event: NSEvent) {
        if event.type == .flagsChanged, event.keyCode == key.keyCode {
            let down = event.modifierFlags.rawValue & key.downMask != 0
            if down, hold.state == .idle { pressed = .now() }
            handle(down ? .keyDown : .keyUp(after: Double(DispatchTime.now().uptimeNanoseconds - pressed.uptimeNanoseconds) / 1e9))
        } else {
            handle(.otherKey)
        }
    }

    private func handle(_ event: DictationHold.Event) {
        guard let recorder else { return }
        switch hold.handle(event) {
        case .startRecording:
            Task { [transcriber] in await transcriber.wake() }
            do { try recorder.start() } catch {
                NSLog("raymarch: could not record: \(error)")
                NSSound.beep()
                _ = hold.handle(.otherKey)
            }
        case .discardRecording:
            _ = recorder.stop()
        case .stopAndTranscribe:
            let released = DispatchTime.now()
            let recording = recorder.stop()
            Task {
                await finish(recording, releasedAt: released)
                _ = hold.handle(.finished)
            }
        case nil:
            break
        }
        showMark()
    }

    private func showMark() {
        let recording = recorder != nil && (hold.state == .recording || hold.state == .latched)
        guard recording != marked else { return }
        marked = recording
        guard recording, let screen = NSScreen.main else { return mark.orderOut(nil) }
        mark.backgroundColor = host.markColor()
        mark.setFrame(NSRect(x: screen.visibleFrame.midX - 18, y: screen.visibleFrame.minY + 6, width: 36, height: 3), display: true)
        mark.orderFrontRegardless()
    }

    private func finish(_ recording: Recorder.Recording, releasedAt released: DispatchTime) async {
        func milliseconds(since start: DispatchTime) -> Double {
            Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e6
        }
        let text: String
        do {
            text = try await transcriber.transcribe(recording.samples, sampleRate: recording.sampleRate)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            // A tap of the key records too little to transcribe, which is not worth a sound.
            if recording.seconds >= 0.3 {
                NSLog("raymarch: could not transcribe: \(error)")
                NSSound.beep()
            }
            return
        }
        guard !text.isEmpty else { return }
        let decoded = DispatchTime.now()
        let decodeMilliseconds = milliseconds(since: released)
        paste(text)
        let dictation = Dictation(date: Date(), text: text, app: NSWorkspace.shared.frontmostApplication?.localizedName ?? "",
                                  audioSeconds: recording.seconds, decodeMilliseconds: decodeMilliseconds,
                                  pasteMilliseconds: milliseconds(since: decoded))
        AppDelegate.ioQueue.async {
            do { try DictationLog.append(dictation, to: DictationLog.storeURL) }
            catch { NSLog("raymarch: could not write the dictation: \(error)") }
        }
    }

    // MARK: Pasting

    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    /// Pastes through the clipboard and puts back what was on it. Both writes are marked transient,
    /// so clipboard managers (the clipboard extension among them) record neither.
    private func paste(_ text: String) {
        let pasteboard = NSPasteboard.general
        let before = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        pasteboard.declareTypes([.string, Self.transient], owner: nil)
        pasteboard.setString(text, forType: .string)
        pasteboard.setString("", forType: Self.transient)
        let written = pasteboard.changeCount
        host.pasteAtOnce()
        // Long enough for the app in front to have read the clipboard.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard pasteboard.changeCount == written else { return } // something else was copied meanwhile
            pasteboard.clearContents()
            let items = before.map { types in
                let item = NSPasteboardItem()
                for (type, data) in types { item.setData(data, forType: type) }
                return item
            }
            items.first?.setString("", forType: Self.transient)
            pasteboard.writeObjects(items)
        }
    }

    // MARK: Models

    private var modelMode: PanelMode {
        PanelMode(name: "dictation-model", placeholder: "", search: { [unowned self] q in
            let directory = URL(fileURLWithPath: models)
            let symbol = host.symbol(Self.qualified("model"), "cpu")
            let found = Transcriber.models(in: directory)
                .filter { q.isEmpty || Fuzzy.score(q, $0) != nil }
                .map { (url: directory.appendingPathComponent($0), name: $0) }
            return PanelResults(count: found.count) { [unowned self] i in
                let current = found[i].url.standardizedFileURL.path == model.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
                return PanelItem(title: found[i].name, iconPath: nil, symbol: symbol, kind: current ? ItemKind(label: "in use", standalone: true) : nil) { [unowned self] in
                    let path = (found[i].url.path as NSString).abbreviatingWithTildeInPath
                    if let message = host.setConfig("extensions.dictation", "model", path) { NSLog("raymarch: dictation: \(message)") }
                }
            }
        }, onClose: { [unowned self] in
            host.root("")
        })
    }

    // MARK: History

    /// Dictations beside a detail pane: the whole text above where and when it was said.
    private var mode: PanelMode {
        PanelMode(name: "dictation", placeholder: placeholder, search: { [unowned self] q in
            let found = DictationLog.search(entries, q)
            let now = Date()
            let symbol = host.symbol(Self.qualified("history"), "waveform")
            return PanelResults(count: found.count) { [unowned self] i in
                let entry = found[i]
                let when = Self.relative.localizedString(for: entry.date, relativeTo: now)
                return PanelItem(title: entry.preview, iconPath: nil, symbol: symbol,
                                 kind: ItemKind(label: entry.app.isEmpty ? when : "\(entry.app), \(when)", standalone: true),
                                 detail: { Self.detail(entry) }) { [unowned self] in
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(entry.text, forType: .string)
                    host.paste()
                }
            }
        }, onClose: { [unowned self] in
            host.root("")
        }, showsDetail: true)
    }

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    private static let dictatedFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f
    }()

    private static func detail(_ entry: Dictation) -> PanelDetail {
        var info: [(label: String, value: String, iconPath: String?)] = []
        if !entry.app.isEmpty { info.append(("App", entry.app, nil)) }
        info.append(("Dictated", dictatedFormat.string(from: entry.date), nil))
        return PanelDetail(id: entry.text + "\u{1}" + entry.date.description, preview: .text(entry.text), information: info)
    }
}
