#if RAYMARCH_BLOOD && canImport(Hemogram)
import AppKit
import Hemogram
import RaymarchCore

/// hemogram:open lists the running apps by memory, with the Hemogram islands around the launcher. The Blood
/// core in extensions/hemogram samples and diagnoses; this connects it to the panel.
@MainActor
final class HemogramExtension: LauncherExtension {
    static let id = "hemogram"
    static let modeName = "hemogram"

    private let host: ExtensionHost
    private let monitor = Monitor()
    private lazy var stage: Stage = {
        let s = Stage()
        s.onPick = { [weak self] pid in
            guard let self, let name = apps[pid]?.localizedName else { return }
            // A second click on the same app shows the whole list again.
            host.setQuery(query == name ? "" : name)
        }
        return s
    }()
    private var refresh = 1.5
    private var background = 60
    private var apps: [Int32: NSRunningApplication] = [:]
    private var subjects: [Int32: Stage.Subject] = [:]
    private var reading: Reading?
    private var query = ""
    private var live: Task<Void, Never>?
    private var watch: Task<Void, Never>?

    init(host: ExtensionHost) { self.host = host }

    func apply(_ settings: ExtensionSettings) throws {
        let refresh = try settings.double("refresh"), background = try settings.int("background")
        guard (0.5...60).contains(refresh) else { throw ConfigError("'extensions.hemogram.refresh' must be 0.5 to 60") }
        guard background == 0 || (10...3600).contains(background) else {
            throw ConfigError("'extensions.hemogram.background' must be 0, or 10 to 3600")
        }
        self.refresh = refresh
        stage.drift = try settings.bool("drift")
        guard background != self.background || watch == nil else { return }
        self.background = background
        watch?.cancel()
        watch = background == 0 ? nil : Task { [weak self] in
            while !Task.isCancelled {
                if let self, live == nil { await sample() }
                try? await Task.sleep(for: .seconds(background))
            }
        }
    }

    func disable() {
        watch?.cancel()
        watch = nil
        close()
    }

    var commands: [Command] {
        [Command(id: "open", keepsOpen: true) { [unowned self] in host.present(mode, "") }]
    }

    var mode: PanelMode {
        PanelMode(name: Self.modeName, placeholder: "search running apps", search: { [unowned self] q in
            query = q
            if live == nil { open() }
            guard let reading else { return PanelResults([PanelItem(title: "Counting…", keepsOpen: true, busy: true) {}]) }
            return rows(reading, matching: q.trimmingCharacters(in: .whitespaces))
        }, onClose: host.backToRoot, showsDetail: true, onLeave: { [unowned self] in close() })
    }

    // MARK: Sampling

    private func open() {
        live = Task { [weak self] in
            // The first sample may span a minute of background, so a short one follows for current rates.
            var wait = 0.3
            while !Task.isCancelled {
                await self?.sample()
                guard !Task.isCancelled, let self else { return }
                show()
                try? await Task.sleep(for: .seconds(wait))
                wait = refresh
            }
        }
    }

    private func close() {
        live?.cancel()
        live = nil
        stage.hide()
    }

    /// The apps in the ⌘Tab switcher are the ones with the regular activation policy.
    private func sample() async {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        guard let next = await monitor.sample(running.map(\.processIdentifier)) else { return }
        reading = next
        apps = Swift.Dictionary(running.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        subjects = subjects.filter { apps[$0.key] != nil }
        for (pid, app) in apps where subjects[pid] == nil {
            subjects[pid] = .init(name: app.localizedName ?? "PID \(pid)", icon: app.icon)
        }
    }

    private func show() {
        guard let reading, let window = host.window() else { return }
        host.refresh(Self.modeName)
        let a = host.appearance()
        let font = NSFont(name: a.font, size: a.fontSize) ?? .systemFont(ofSize: a.fontSize)
        let look = Look(background: NSColor(a.background), foreground: NSColor(a.foreground), dimmed: NSColor(a.dimmed),
                        accent: NSColor(a.accent), border: NSColor(a.border), borderWidth: a.borderWidth,
                        cornerRadius: a.cornerRadius, font: font)
        stage.show(reading, subjects: subjects, look: look, beside: window)
    }

    // MARK: Rows

    private func rows(_ reading: Reading, matching q: String) -> PanelResults {
        let shown = reading.apps.filter { q.isEmpty || (subjects[$0.pid]?.name ?? "").localizedCaseInsensitiveContains(q) }
        let strays = reading.strays.prefix(40).filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }
        guard !shown.isEmpty || !strays.isEmpty else {
            stage.select(nil)
            return PanelResults([PanelItem(title: "No running app matches", symbol: "drop", keepsOpen: true) {}])
        }
        let ids = shown.map { "app \($0.pid)" } + strays.map { "stray \($0.pid)" }
        return PanelResults(count: ids.count, selectionIDs: ids) { [unowned self] i in
            i < shown.count ? row(shown[i], in: reading) : row(strays[i - shown.count], in: reading)
        }
    }

    private func row(_ app: Reading.App, in reading: Reading) -> PanelItem {
        let running = apps[app.pid], name = subjects[app.pid]?.name ?? "PID \(app.pid)"
        var item = PanelItem(title: name, iconPath: running?.bundleURL?.path,
                             kind: ItemKind(label: Format.bytes(app.footprint), standalone: true), restoresFocus: false,
                             detail: { [unowned self] in
            // Asked for the selected row only, so the islands follow the selection.
            stage.select(app.pid)
            return detail(app, in: reading)
        }) { running?.activate(options: []) }
        if let path = running?.bundleURL?.path {
            item.quit = { AppDelegate.control(AppEntry(name: name, path: path), $0) }
            item.isRunning = { running?.isTerminated == false }
        }
        return item
    }

    private func detail(_ app: Reading.App, in reading: Reading) -> PanelDetail {
        let lines = app.helpers.prefix(60).map { h in
            Self.column(Format.bytes(h.footprint), 8) + Self.column(Format.percent(h.cpu), 6) + "  " + h.name
        }
        let growth = app.span < 60 ? "wait 1 min" : "\(app.growth < 0 ? "" : "+")\(Format.bytes(app.growth)) in \(Format.time(app.span))"
        return PanelDetail(id: "hemogram \(app.pid) \(reading.number)", preview: .terminal(lines.joined(separator: "\n")),
                           group: "hemogram \(app.pid)", information: [
            ("Share of memory", Format.percent(100 * Double(app.footprint) / Double(max(1, reading.total))), nil),
            ("CPU", Format.percent(app.cpu), nil),
            ("Processes", "\(app.processes)", nil),
            ("Growth", growth, nil),
            ("Disk", Format.bytes(app.read + app.written) + "/s", nil),
        ])
    }

    /// A process that no app owns. It only shows: macos:procs can end one.
    private func row(_ stray: Reading.Helper, in reading: Reading) -> PanelItem {
        PanelItem(title: stray.name.isEmpty ? "PID \(stray.pid)" : stray.name, symbol: "gearshape",
                  kind: ItemKind(label: Format.bytes(stray.footprint), standalone: true), keepsOpen: true,
                  detail: { [unowned self] in
            stage.select(nil)
            return PanelDetail(id: "hemogram \(stray.pid) \(reading.number)", preview: .text("A background process. No app in the ⌘Tab switcher owns it."),
                               wrapsWords: true, information: [
                ("CPU", Format.percent(stray.cpu), nil), ("PID", "\(stray.pid)", nil),
            ])
        }) {}
    }

    private static func column(_ s: String, _ width: Int) -> String { String(repeating: " ", count: max(0, width - s.count)) + s }
}
#endif
