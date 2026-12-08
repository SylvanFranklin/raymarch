import AppKit
import RaymarchCore

/// uninstall:app removes an app and what it left behind. It lists the apps; Enter on one shows what
/// goes: the app, and its files in ~/Library (settings, caches, containers, saved state, logs, launch
/// agents). Enter on a file keeps it or marks it again; Enter on the first row uninstalls. An app that
/// a Homebrew cask installed is removed with brew (uninstall --zap), so Homebrew knows; what is left
/// after that, and every other app, goes to the Trash, so it can be put back. An item that Raymarch
/// may not move is given to Finder, which asks for an administrator. Apps of macOS are not listed.
@MainActor
final class UninstallExtension: LauncherExtension {
    static let id = "uninstall"
    private static let listName = "uninstall", reviewName = "uninstall-review"
    private let host: ExtensionHost
    private var usesBrew = true
    private var casks = AppUninstall.Casks()

    init(host: ExtensionHost) { self.host = host }

    func apply(_ s: ExtensionSettings) throws { usesBrew = try s.bool("brew") }

    var commands: [Command] {
        [Command(id: "app", title: "app", keepsOpen: true) { [unowned self] in
            casks = usesBrew ? AppUninstall.casks() : AppUninstall.Casks()
            host.present(listMode, "")
        }]
    }

    // MARK: The list of apps

    private struct App {
        let path: String
        let name: String
    }

    private var apps: [App] {
        let all = host.catalog()
        var out: [App] = []
        for (key, name) in zip(all.keys, all.names) where key.hasPrefix("app:") {
            let path = String(key.dropFirst(4))
            if path.hasPrefix("/System/") || path == Bundle.main.bundlePath { continue }
            out.append(App(path: path, name: name))
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Also what --snapshot --uninstall draws.
    var listMode: PanelMode {
        let all = apps
        if casks.byApp.isEmpty, usesBrew { casks = AppUninstall.casks() }
        return PanelMode(name: Self.listName, placeholder: "uninstall an app") { [unowned self] q in
            let shown = q.trimmingCharacters(in: .whitespaces).isEmpty ? all : Fuzzy.rank(q, all, limit: .max, name: { $0.name })
            if shown.isEmpty { return PanelResults([PanelItem(title: "No app matches", iconPath: nil, symbol: "questionmark.app", keepsOpen: true) {}]) }
            return PanelResults(count: shown.count) { [unowned self] i in
                let app = shown[i]
                let cask = casks.byApp[(app.path as NSString).lastPathComponent.lowercased()]
                return PanelItem(title: app.name, iconPath: app.path, kind: ItemKind(label: cask.map { "Homebrew: \($0)" } ?? "Uninstall", standalone: true),
                                 keepsOpen: true) { [unowned self] in review(app) }
            }
        } onClose: { [unowned self] in
            host.root("")
        }
    }

    // MARK: One app

    private struct Target {
        let app: App
        let bundleID: String?
        let cask: String?
        var leftovers: [URL]
    }

    private enum Phase {
        case review
        case working(String)
        case done([Row])
    }

    private struct Row {
        var title: String
        var symbol: String
        var label = ""
        var path: String? = nil
    }

    private var target: Target?
    private var phase = Phase.review
    private var keep: Set<URL> = []
    private var sizes: [URL: Int64] = [:]

    private func review(_ app: App) {
        prepare(app)
        host.show(reviewMode, "")
    }

    /// The view of one app, for --snapshot --uninstall PATH.
    func reviewMode(forAppAt path: String) -> PanelMode {
        if casks.byApp.isEmpty, usesBrew { casks = AppUninstall.casks() }
        prepare(App(path: path, name: ((path as NSString).lastPathComponent as NSString).deletingPathExtension))
        return reviewMode
    }

    /// Finds what the app left, and starts to measure it.
    private func prepare(_ app: App) {
        let id = Bundle(path: app.path)?.bundleIdentifier
        if let why = AppUninstall.refusal(appPath: app.path, bundleID: id) {
            target = nil
            phase = .done([Row(title: "\(app.name) can't be uninstalled: \(why)", symbol: "xmark.octagon")])
            return
        }
        let others = Set(apps.filter { $0.path != app.path }.compactMap { Bundle(path: $0.path)?.bundleIdentifier })
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let left = id.map { AppUninstall.leftovers(bundleID: $0, name: app.name, library: library, others: others) }
            ?? AppUninstall.leftovers(bundleID: "", name: app.name, library: library)
        let t = Target(app: app, bundleID: id, cask: casks.token(appPath: app.path, bundleID: id), leftovers: left)
        target = t
        phase = .review
        keep = []
        sizes = [:]
        let urls = [URL(fileURLWithPath: app.path)] + left
        Task {
            for url in urls {
                let n = await Task.detached(priority: .utility) { Self.size(of: url) }.value
                guard target?.app.path == app.path else { return }
                sizes[url] = n
                host.refresh(Self.reviewName)
            }
        }
    }

    private static func text(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    /// --snapshot --uninstall PATH --run uninstalls that app and draws the result.
    func runForSnapshot() -> PanelMode {
        perform()
        return reviewMode
    }

    private var reviewMode: PanelMode {
        PanelMode(name: Self.reviewName, placeholder: "uninstall \(target?.app.name ?? "")") { [unowned self] _ in
            switch phase {
            case .working(let status):
                return PanelResults([PanelItem(title: "Uninstalling \(target?.app.name ?? "")", iconPath: nil,
                                               kind: ItemKind(label: status, standalone: true), keepsOpen: true, busy: true) {}])
            case .done(let rows):
                return PanelResults(rows.map { r in
                    PanelItem(title: r.title, iconPath: nil, symbol: r.symbol, kind: r.label.isEmpty ? nil : ItemKind(label: r.label, standalone: true),
                              keepsOpen: true) {
                        if let path = r.path { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                    }
                })
            case .review:
                guard let t = target else { return .empty }
                let appURL = URL(fileURLWithPath: t.app.path)
                let going = [appURL] + t.leftovers.filter { !keep.contains($0) }
                let known = going.compactMap { sizes[$0] }
                let total = known.count == going.count ? Self.text(known.reduce(0, +)) : "…"
                // brew's zap would take a file that is marked to stay.
                let how = t.cask == nil ? "to the Trash" : keep.isEmpty ? "brew --zap, then the Trash" : "brew, then the Trash"
                var rows = [PanelItem(title: "Uninstall \(t.app.name)", iconPath: nil, symbol: host.symbol(Self.qualified("app"), "xmark.bin"),
                                      kind: ItemKind(label: "\(going.count) \(going.count == 1 ? "item" : "items"), \(total): \(how)", standalone: true), keepsOpen: true) { [unowned self] in perform() },
                            PanelItem(title: (t.app.path as NSString).abbreviatingWithTildeInPath, iconPath: t.app.path,
                                      kind: ItemKind(label: sizes[appURL].map(Self.text) ?? "…", standalone: true), keepsOpen: true) {}]
                for url in t.leftovers {
                    let kept = keep.contains(url)
                    let size = sizes[url].map(Self.text) ?? "…"
                    rows.append(PanelItem(title: (url.path as NSString).abbreviatingWithTildeInPath, iconPath: kept ? nil : url.path, symbol: "minus.circle",
                                          kind: ItemKind(label: kept ? "Stays (↩ removes it)" : "\(size) (↩ keeps it)", standalone: true),
                                          keepsOpen: true) { [unowned self] in
                        if kept { keep.remove(url) } else { keep.insert(url) }
                        host.refresh(Self.reviewName)
                    })
                }
                if t.leftovers.isEmpty {
                    rows.append(PanelItem(title: "No other files of it were found in ~/Library", iconPath: nil, symbol: "info.circle", keepsOpen: true) {})
                }
                return PanelResults(rows)
            }
        } onClose: { [unowned self] in
            if case .working = phase { host.root(""); return }
            if case .done = phase { host.root(""); return }
            host.show(listMode, "")
        }
    }

    // MARK: Removing

    private func say(_ status: String) {
        phase = .working(status)
        host.refresh(Self.reviewName)
    }

    private func perform() {
        guard let t = target, case .review = phase else { return }
        let kept = keep, usesBrew = usesBrew
        let appURL = URL(fileURLWithPath: t.app.path)
        say("Quitting it…")
        Task {
            await Self.quit(path: t.app.path, bundleID: t.bundleID)
            var rows: [Row] = []
            if let cask = t.cask, usesBrew {
                say("brew uninstall \(cask)…")
                let args = ["uninstall", "--cask"] + (kept.isEmpty ? ["--zap"] : []) + [cask]
                let problem = await Task.detached(priority: .userInitiated) { Self.brew(args) }.value
                if let problem {
                    rows.append(Row(title: "Homebrew did not remove \(cask): \(problem)", symbol: "exclamationmark.triangle", label: "Moved to the Trash instead"))
                } else {
                    rows.append(Row(title: "Homebrew removed the cask \(cask)", symbol: "shippingbox"))
                }
            }
            say("Moving files to the Trash…")
            let items = ([appURL] + t.leftovers).filter { !kept.contains($0) && FileManager.default.fileExists(atPath: $0.path) }
            let failed = await Task.detached(priority: .userInitiated) { Self.trash(items) }.value
            let moved = items.count - failed.count
            let gone = !FileManager.default.fileExists(atPath: t.app.path)
            var first = Row(title: gone ? "Uninstalled \(t.app.name)" : "\(t.app.name) is still there", symbol: gone ? "checkmark.circle" : "xmark.octagon")
            if moved > 0 { first.label = "\(moved) \(moved == 1 ? "item" : "items") in the Trash" }
            rows.insert(first, at: 0)
            for f in failed {
                rows.append(Row(title: "Not removed: \((f.url.path as NSString).abbreviatingWithTildeInPath)", symbol: "exclamationmark.triangle",
                                label: f.reason, path: f.url.path))
            }
            for url in t.leftovers where kept.contains(url) {
                rows.append(Row(title: "Stays: \((url.path as NSString).abbreviatingWithTildeInPath)", symbol: "minus.circle", path: url.path))
            }
            guard target?.app.path == t.app.path else { return }
            phase = .done(rows)
            host.refresh(Self.reviewName)
        }
    }

    /// Asks the app to quit, and ends it after 3 seconds if it is still running.
    private static func quit(path: String, bundleID: String?) async {
        func running() -> [NSRunningApplication] {
            NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path == path || (bundleID != nil && $0.bundleIdentifier == bundleID) }
        }
        guard !running().isEmpty else { return }
        running().forEach { $0.terminate() }
        for _ in 0..<30 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            if running().isEmpty { return }
        }
        running().forEach { $0.forceTerminate() }
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    /// Runs brew with no questions; nil when it succeeded, else why it did not.
    private nonisolated static func brew(_ args: [String]) -> String? {
        guard let path = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return "Homebrew was not found"
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["NONINTERACTIVE"] = "1"
        env["HOMEBREW_NO_ENV_HINTS"] = "1"
        env["HOMEBREW_NO_COLOR"] = "1"
        env["HOMEBREW_NO_AUTOREMOVE"] = "1"
        // With no terminal, sudo can't ask: a cask that needs an administrator fails, and the Trash takes over.
        env["SUDO_ASKPASS"] = "/usr/bin/false"
        p.environment = env
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return error.localizedDescription }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        guard p.terminationStatus != 0 else { return nil }
        let lines = text.split(separator: "\n").map(String.init)
        return lines.last(where: Brew.isError).flatMap(Brew.status(forLine:)) ?? "brew exited with status \(p.terminationStatus)"
    }

    /// Moves each item to the Trash. One that this app may not move (an app of another owner, a protected
    /// container) goes to Finder, which can ask for an administrator. Returns the ones that stayed.
    private nonisolated static func trash(_ items: [URL]) -> [(url: URL, reason: String)] {
        var failed: [(URL, String)] = []
        for url in items {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            } catch {
                let quoted = url.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-e", "tell application \"Finder\" to delete (POSIX file \"\(quoted)\" as alias)"]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                let ran = (try? p.run()) != nil
                if ran { p.waitUntilExit() }
                if !ran || p.terminationStatus != 0 || FileManager.default.fileExists(atPath: url.path) {
                    failed.append((url, (error as NSError).localizedFailureReason ?? error.localizedDescription))
                }
            }
        }
        return failed
    }

    /// The space a file or a folder takes on disk.
    private nonisolated static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        func one(_ u: URL) -> Int64 {
            let v = try? u.resourceValues(forKeys: keys)
            return Int64(v?.totalFileAllocatedSize ?? v?.fileAllocatedSize ?? 0)
        }
        var total = one(url)
        if let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) {
            for case let u as URL in walk { total += one(u) }
        }
        return total
    }
}
