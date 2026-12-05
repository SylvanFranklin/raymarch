import AppKit
import RaymarchCore

/// rex:agents lists the coding agents running in Rex's terminals, the ones that need you first, and
/// keeps the list current while it is open. Enter on an agent opens a prompt: type a message and Enter
/// sends it to the agent, or with nothing typed, shows the agent's terminal in Rex. Agents are found
/// by what they report to Rex (working, blocked, idle) or, for ones that report nothing, by the
/// program's name.
@MainActor
final class RexExtension: LauncherExtension {
    static let id = "rex"
    private static let modeName = "rex-agents"
    private let host: ExtensionHost
    private var known: Set<String> = []
    private var cliSetting = ""
    private var interval = 2.0
    /// Agents are rows of the root search instead of a list behind rex:agents.
    private var inRoot = true

    private enum State {
        case loading
        case loaded([RexAgents.Agent])
        case failed(String)
    }
    private var state = State.loading
    private var polling = false
    private let home = NSHomeDirectory()

    init(host: ExtensionHost) { self.host = host }

    func apply(_ s: ExtensionSettings) throws {
        known = Set(try s.strings("agents").map { $0.lowercased() })
        cliSetting = try s.path("cli")
        interval = max(0.5, try s.double("refresh"))
        inRoot = try s.bool("in_root")
    }

    func panelDidClose() { polling = false }
    func disable() { polling = false }

    var commands: [Command] {
        inRoot ? [] : [Command(id: "agents", title: "agents", keepsOpen: true) { [unowned self] in
            if case .failed = state { state = .loading }
            openList()
        }]
    }

    /// The rex command: the configured one, one on the PATH, or the one inside Rex.app.
    private var cli: String? {
        if !cliSetting.isEmpty { return FileManager.default.isExecutableFile(atPath: cliSetting) ? cliSetting : nil }
        let candidates = ["/opt/homebrew/bin/rex", "/usr/local/bin/rex", home + "/.local/bin/rex"]
        if let found = candidates.first(where: FileManager.default.isExecutableFile(atPath:)) { return found }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.superlogical.rex") else { return nil }
        let bundled = app.appendingPathComponent("Contents/Helpers/Rex Server.rex/Contents/MacOS/rex").path
        return FileManager.default.isExecutableFile(atPath: bundled) ? bundled : nil
    }

    /// Agents in the root search, kept current while the launcher is open.
    func lead(for query: String) -> [PanelItem] {
        guard inRoot else { return [] }
        if !polling { polling = true; load() }
        guard case .loaded(let agents) = state else { return [] }
        return AgentRows.matching(query, agents, title: title).map(item)
    }

    /// Back to where the agent was chosen: the root search, or the list.
    private func back() {
        if inRoot { host.root("") } else { openList() }
    }

    private var mode: PanelMode {
        PanelMode(name: Self.modeName, placeholder: "search agents", search: { [unowned self] q in
            switch state {
            case .loading:
                return PanelResults([PanelItem(title: "Looking for agents…", iconPath: nil, keepsOpen: true, busy: true) {}])
            case .failed(let message):
                return PanelResults([PanelItem(title: message, iconPath: nil, symbol: "xmark.octagon", keepsOpen: true) {}])
            case .loaded(let agents):
                guard !agents.isEmpty else {
                    return PanelResults([PanelItem(title: "No agents running in Rex", iconPath: nil, symbol: "moon.zzz", keepsOpen: true) {}])
                }
                let shown = q.trimmingCharacters(in: .whitespaces).isEmpty ? agents
                    : Fuzzy.rank(q, agents, limit: .max, name: { self.title($0) })
                return PanelResults(count: shown.count) { [unowned self] i in item(shown[i]) }
            }
        }, onClose: { [unowned self] in
            polling = false
            host.root("")
        })
    }

    /// What the agent is doing, from the title it gave its terminal, and where; its harness is the icon.
    private func title(_ a: RexAgents.Agent) -> String {
        let place = a.cwd.map { ($0 as NSString).lastPathComponent } ?? a.terminal.sessionLabel
        return "\(a.title ?? a.app) · \(place)"
    }

    private func item(_ a: RexAgents.Agent) -> PanelItem {
        AgentRows.item(title: title(a), harness: a.app, status: a.state, host: AgentRows.rexID) { [unowned self] in
            polling = false
            host.present(messageMode(a), "")
        }
    }

    /// Type a message for one agent: the first row sends it, the other shows the agent in Rex.
    private func messageMode(_ a: RexAgents.Agent) -> PanelMode {
        PanelMode(name: "rex-message", placeholder: "message \(a.app) in \(a.terminal.sessionLabel)", search: { [unowned self] q in
            let text = q.trimmingCharacters(in: .whitespacesAndNewlines)
            let showRow = PanelItem(title: "Show \(a.app) in Rex", iconPath: nil, symbol: "macwindow",
                                 kind: ItemKind(label: a.state), restoresFocus: false) { [unowned self] in show(a.terminal) }
            guard !text.isEmpty else { return PanelResults([showRow]) }
            let sendRow = PanelItem(title: "Send to \(a.app): \(text)", iconPath: nil, symbol: "paperplane", keepsOpen: true) { [unowned self] in
                send(text, to: a.terminal)
                back()
            }
            return PanelResults([sendRow, showRow])
        }, onClose: { [unowned self] in back() })
    }

    private func openList() {
        polling = true
        load()
        host.present(mode, "")
    }

    /// Types the message into the agent's terminal, then presses Enter to submit it.
    private func send(_ text: String, to t: RexAgents.Terminal) {
        guard let cli else { return }
        Task {
            let typed = await Self.rex(cli, ["send", "-s", t.sessionID, "-b", t.blockID, text])
            guard typed.ok else { NSLog("raymarch: rex send failed"); return }
            // A moment for the agent's input box to take the text before Enter submits it.
            try? await Task.sleep(for: .milliseconds(80))
            _ = await Self.rex(cli, ["send-key", "-s", t.sessionID, "-b", t.blockID, "enter"])
        }
    }

    // MARK: Talking to Rex

    private struct Reply: Sendable {
        let ok: Bool
        let data: Data
    }

    /// Runs the rex command off the main thread; never starts a Rex server that isn't running.
    nonisolated private static func rex(_ cli: String, _ args: [String]) async -> Reply {
        await withCheckedContinuation { done in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: cli)
            p.arguments = ["--autostart=false", "--timeout", "3s"] + args
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            p.standardInput = FileHandle.nullDevice
            p.terminationHandler = { p in
                let data = out.fileHandleForReading.readDataToEndOfFile()
                done.resume(returning: Reply(ok: p.terminationStatus == 0, data: data))
            }
            do { try p.run() } catch { done.resume(returning: Reply(ok: false, data: Data())) }
        }
    }

    /// Every session's terminals, then each terminal's status and processes, all at once.
    nonisolated private static func agents(_ cli: String, known: Set<String>) async -> [RexAgents.Agent]? {
        let list = await rex(cli, ["api", "call", "session.list"])
        guard list.ok else { return nil }
        let sessions = RexAgents.sessions(list: list.data)
        let terminals = await withTaskGroup(of: [RexAgents.Terminal].self) { group in
            for s in sessions { group.addTask { RexAgents.terminals(view: await rex(cli, ["api", "call", "-s", s, "session.view"]).data) } }
            return await group.reduce(into: []) { $0 += $1 }
        }
        @Sendable func call(_ t: RexAgents.Terminal, _ method: String) async -> Data? {
            let args = #"{"block_id":"\#(t.blockID)","method":"\#(method)"}"#
            let r = await rex(cli, ["api", "call", "-s", t.sessionID, "block.method", args])
            return r.ok ? r.data : nil
        }
        let found = await withTaskGroup(of: RexAgents.Agent?.self) { group in
            for t in terminals {
                group.addTask {
                    async let status = call(t, "program_status")
                    async let process = call(t, "process")
                    async let title = call(t, "title")
                    return RexAgents.agent(in: t, status: await status, process: await process, known: known, title: await title)
                }
            }
            return await group.reduce(into: [RexAgents.Agent]()) { if let a = $1 { $0.append(a) } }
        }
        return found.sorted {
            (RexAgents.rank($0.state), $0.terminal.sessionLabel, $0.terminal.blockID)
                < (RexAgents.rank($1.state), $1.terminal.sessionLabel, $1.terminal.blockID)
        }
    }

    private var loading = false

    private func load() {
        guard !loading else { return }
        guard let cli else { state = .failed("Rex's command-line tool wasn't found; set extensions.rex.cli"); return }
        loading = true
        let known = known
        Task { [weak self] in
            let found = await Self.agents(cli, known: known)
            guard let self else { return }
            loading = false
            state = found.map(State.loaded) ?? .failed("Rex isn't running")
            host.refresh(Self.modeName)
            if inRoot { host.refresh(AgentRows.rootMode) }
            // Keep the list current while it is open.
            guard polling else { return }
            try? await Task.sleep(for: .seconds(interval))
            if polling { load() }
        }
    }

    /// Brings Rex forward on the agent's session, tab and pane.
    private func show(_ t: RexAgents.Terminal) {
        polling = false
        guard let cli else { return }
        Task {
            // The Mac app's client, which shows sessions; -C needs it by ID.
            let clients = await Self.rex(cli, ["client", "ls", "--json"])
            let app = (try? JSONSerialization.jsonObject(with: clients.data) as? [String: Any])?["clients"]
                .flatMap { $0 as? [[String: Any]] }?
                .first { ($0["info"] as? [String: Any])?["kind"] as? String == "app" && ($0["info"] as? [String: Any])?["platform"] as? String == "macos" }?["client_id"] as? String
            if let app {
                _ = await Self.rex(cli, ["-C", app, "do", "session.select", "session_id=\(t.sessionID)", "window_id=\(t.windowID)"])
            }
            _ = await Self.rex(cli, ["focus", "-s", t.sessionID, t.blockID])
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.superlogical.rex") {
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        }
    }
}
