import AppKit
import RaymarchCore

/// Speech to text with NVIDIA Parakeet, run on device by raymarch-transcribe, a separate tool.
/// transcribe:record records while its hotkey is held; letting go transcribes, copies the text and pastes
/// it into the frontmost app. Run from the launcher it starts, and its row at the top stops it.
/// transcribe:history lists past transcriptions; transcribe:paste_last pastes the newest one.
@MainActor
final class TranscribeExtension: LauncherExtension {
    static let id = "transcribe"
    private static let modeName = "transcribe"

    private let host: ExtensionHost
    private var cli = "", placeholder = "", device = ""
    private var paste = true, sounds = true, keepOpen = true

    private enum Recording { case idle, recording(Process), transcribing }
    private var recording = Recording.idle
    /// Why the last recording failed, shown at the top of the root search until the panel closes.
    private var failure: String?

    private enum History { case loading, loaded([Transcript]), failed(String) }
    private var history = History.loading

    init(host: ExtensionHost) { self.host = host }

    func apply(_ s: ExtensionSettings) throws {
        cli = try s.path("cli")
        paste = try s.bool("paste")
        sounds = try s.bool("sounds")
        keepOpen = try s.bool("keep_open")
        device = try s.string("device")
        placeholder = try s.string("placeholder")
    }

    func disable() {
        if case .recording(let p) = recording { p.terminate() }
        recording = .idle
    }

    func panelDidClose() { failure = nil }

    var commands: [Command] {
        [Command(id: "record", title: "record", keepsOpen: keepOpen, release: { [unowned self] in release() }) { [unowned self] in toggle() },
         Command(id: "history", title: "history") { [unowned self] in openHistory() },
         Command(id: "paste_last", title: "paste_last") { [unowned self] in pasteLast() }]
    }

    /// raymarch-transcribe: the configured path, else ~/.local/bin, /opt/homebrew/bin or /usr/local/bin.
    private var executable: String? {
        if !cli.isEmpty { return FileManager.default.isExecutableFile(atPath: cli) ? cli : nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
            .map { $0 + "/raymarch-transcribe" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static let missing = "raymarch-transcribe not found: make install in its project, or set extensions.transcribe.cli"

    // MARK: Recording

    private func toggle() {
        switch recording {
        case .idle: start()
        case .recording(let p): stop(p)
        case .transcribing: break
        }
    }

    /// The record hotkey was let go.
    private func release() {
        if case .recording(let p) = recording { stop(p) }
    }

    private func pasteLast() {
        guard let exe = executable else { fail(Self.missing); return }
        Task { [weak self] in
            let reply = await Subprocess.run(exe, ["last"])
            guard let self else { return }
            let text = String(decoding: reply.data, as: UTF8.self).trimmingCharacters(in: .newlines)
            guard reply.ok, !text.isEmpty else { fail("no transcriptions yet"); return }
            copyAndPaste(text)
        }
    }

    private func copyAndPaste(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        if paste { host.paste() }
    }

    private func start() {
        guard let exe = executable else { fail(Self.missing); return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["record", "--device", device]
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        p.terminationHandler = { p in
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let errors = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let ok = p.terminationStatus == 0
            Task { @MainActor [weak self] in self?.finish(ok: ok, data: data, errors: errors) }
        }
        do { try p.run() } catch { fail("could not start raymarch-transcribe: \(error.localizedDescription)"); return }
        failure = nil
        recording = .recording(p)
        play("Tink")
        host.refresh("apps")
    }

    private func stop(_ p: Process) {
        recording = .transcribing
        play("Pop")
        p.interrupt()
        host.refresh("apps")
    }

    private func finish(ok: Bool, data: Data, errors: String) {
        recording = .idle
        host.refresh("apps")
        guard ok, let entry = Transcripts.recorded(data) else {
            let why = errors.split(separator: "\n").last { $0.hasPrefix("raymarch-transcribe:") }
            fail(why.map(String.init) ?? "transcription failed")
            return
        }
        guard !entry.text.isEmpty else { NSLog("raymarch: transcribe heard nothing"); return }
        copyAndPaste(entry.text)
        if case .loaded = history { history = .loading }
    }

    private func fail(_ message: String) {
        recording = .idle
        failure = message
        host.refresh("apps")
        NSLog("raymarch: transcribe: \(message)")
        play("Basso")
    }

    private func play(_ sound: String) {
        if sounds { NSSound(named: sound)?.play() }
    }

    /// While recording or transcribing, a row at the top of the root search says so; Enter stops.
    func lead(for query: String) -> [PanelItem] {
        guard query.isEmpty else { return [] }
        let kind = ItemKind(label: "Transcribe", standalone: true)
        switch recording {
        case .recording:
            return [PanelItem(title: "Recording… Enter stops and transcribes", iconPath: nil,
                              symbol: host.symbol(Self.qualified("record"), "mic"), kind: kind) { [unowned self] in toggle() }]
        case .transcribing:
            return [PanelItem(title: "Transcribing…", iconPath: nil, kind: kind, keepsOpen: true, busy: true) {}]
        case .idle:
            guard let failure else { return [] }
            return [PanelItem(title: failure, iconPath: nil, symbol: "xmark.octagon", kind: kind, keepsOpen: true) {}]
        }
    }

    // MARK: History

    private func openHistory() {
        history = .loading
        host.present(mode, "")
        guard let exe = executable else { history = .failed(Self.missing); host.refresh(Self.modeName); return }
        Task { [weak self] in
            let reply = await Subprocess.run(exe, ["history", "--json"], errors: true)
            guard let self else { return }
            history = reply.ok ? .loaded(Transcripts.history(reply.data))
                : .failed(String(decoding: reply.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
            host.refresh(Self.modeName)
        }
    }

    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f
    }()

    private var mode: PanelMode {
        PanelMode(name: Self.modeName, placeholder: placeholder, search: { [unowned self] q in
            switch history {
            case .loading:
                return PanelResults([PanelItem(title: "Loading transcriptions…", iconPath: nil, keepsOpen: true, busy: true) {}])
            case .failed(let message):
                return PanelResults([PanelItem(title: message.isEmpty ? "raymarch-transcribe failed" : message, iconPath: nil,
                                               symbol: "xmark.octagon", keepsOpen: true) {}])
            case .loaded(let all):
                let shown = q.trimmingCharacters(in: .whitespaces).isEmpty ? all
                    : Fuzzy.rank(q, all, limit: .max, name: { $0.text })
                let symbol = host.symbol(Self.qualified("history"), "text.quote")
                return PanelResults(count: shown.count) { [unowned self] i in
                    let t = shown[i]
                    let title = t.text.replacingOccurrences(of: "\n", with: " ")
                    return PanelItem(title: title, iconPath: nil, symbol: symbol, detail: {
                        PanelDetail(id: t.id, preview: .text(t.text), information: [
                            ("Recorded", Self.dateFormat.string(from: t.date), nil),
                            ("Length", Transcripts.duration(t.duration), nil),
                            ("Words", String(t.text.split(whereSeparator: \.isWhitespace).count), nil),
                        ])
                    }) { [unowned self] in
                        copyAndPaste(t.text)
                    }
                }
            }
        }, onClose: { [unowned self] in
            host.root("")
        }, showsDetail: true)
    }
}
