import AppKit
import RaymarchCore

/// herdr:agents lists the coding agents running in Herdr's terminals (herdr-core, `hc`), the ones that
/// need you first, and keeps the list current while it is open. Enter on an agent opens a prompt: type a
/// message and Enter sends it to the agent, or with nothing typed, shows the agent in the Herdr window.
@MainActor
final class HerdrExtension: LauncherExtension {
    static let id = "herdr"
    private static let modeName = "herdr-agents"
    private let host: ExtensionHost
    private var cliSetting = "", appCLISetting = ""
    private var interval = 2.0
    /// Agents are rows of the root search instead of a list behind herdr:agents.
    private var inRoot = true

    private enum State {
        case loading
        case loaded([HerdrAgents.Agent])
        case failed(String)
    }
    private var state = State.loading
    private var polling = false
    private var loading = false
    private let home = NSHomeDirectory()

    init(host: ExtensionHost) { self.host = host }

    func apply(_ s: ExtensionSettings) throws {
        cliSetting = try s.path("cli")
        appCLISetting = try s.path("app_cli")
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

    private func find(_ setting: String, _ names: [String]) -> String? {
        if !setting.isEmpty { return FileManager.default.isExecutableFile(atPath: setting) ? setting : nil }
        let dirs = [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        return dirs.flatMap { d in names.map { d + "/" + $0 } }.first(where: FileManager.default.isExecutableFile(atPath:))
    }
    /// herdr-core, which runs the terminals.
    private var cli: String? { find(cliSetting, ["hc", "herdr-core"]) }
    /// herdr-app, which drives the window.
    private var appCLI: String? { find(appCLISetting, ["herdr-app"]) }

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
                    return PanelResults([PanelItem(title: "No agents running in Herdr", iconPath: nil, symbol: "moon.zzz", keepsOpen: true) {}])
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
    private func title(_ a: HerdrAgents.Agent) -> String {
        let space = a.place.components(separatedBy: " / ").first ?? ""
        let place = space.isEmpty ? a.cwd.map { ($0 as NSString).lastPathComponent } ?? a.address : space
        return [a.title ?? a.app, place, a.machine].compactMap { $0 }.joined(separator: " · ")
    }

    private func item(_ a: HerdrAgents.Agent) -> PanelItem {
        AgentRows.item(title: title(a), harness: a.app, status: a.status, host: AgentRows.herdrID) { [unowned self] in
            polling = false
            host.present(messageMode(a), "")
        }
    }

    /// Type a message for one agent: the first row sends it, the other shows the agent in Herdr.
    private func messageMode(_ a: HerdrAgents.Agent) -> PanelMode {
        PanelMode(name: "herdr-message", placeholder: "message \(a.app) in \(a.place)", search: { [unowned self] q in
            let text = q.trimmingCharacters(in: .whitespacesAndNewlines)
            let showRow = PanelItem(title: "Show \(a.app) in Herdr", iconPath: nil, symbol: "macwindow",
                                    kind: ItemKind(label: a.status), restoresFocus: false) { [unowned self] in show(a) }
            guard !text.isEmpty else { return PanelResults([showRow]) }
            let sendRow = PanelItem(title: "Send to \(a.app): \(text)", iconPath: nil, symbol: "paperplane", keepsOpen: true) { [unowned self] in
                send(text, to: a)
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

    private func load() {
        guard !loading else { return }
        guard let cli else { state = .failed("herdr-core (hc) wasn't found; set extensions.herdr.cli"); return }
        loading = true
        Task { [weak self] in
            let found = await Self.agents(cli)
            guard let self else { return }
            loading = false
            state = found.map(State.loaded) ?? .failed("herdr-core isn't running")
            host.refresh(Self.modeName)
            if inRoot { host.refresh(AgentRows.rootMode) }
            // Keep the list current while it is open.
            guard polling else { return }
            try? await Task.sleep(for: .seconds(interval))
            if polling { load() }
        }
    }

    /// Pastes the message into the agent's terminal and presses Enter; hc holds it while you have a draft there.
    private func send(_ text: String, to a: HerdrAgents.Agent) {
        guard let cli else { return }
        Task {
            let out = await Self.run(cli, ["send", a.address, text])
            if !out.ok { NSLog("raymarch: hc send to \(a.address) failed: \(String(decoding: out.data, as: UTF8.self))") }
        }
    }

    /// Brings the Herdr window forward on the agent's space, tab and pane.
    private func show(_ a: HerdrAgents.Agent) {
        polling = false
        let appCLI = appCLI
        Task {
            if let appCLI { _ = await Self.run(appCLI, ["do", "agent.focus", "--terminal", a.address]) }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: AgentRows.herdrID) {
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        }
    }

    /// The live agents, each with the title it gave its terminal, which `hc ls` leaves out.
    nonisolated private static func agents(_ cli: String) async -> [HerdrAgents.Agent]? {
        let list = await run(cli, ["ls", "--json"])
        guard list.ok else { return nil }
        let agents = HerdrAgents.agents(listing: list.data)
        let titles = await withTaskGroup(of: (Int, String?).self) { group in
            for (i, a) in agents.enumerated() {
                group.addTask {
                    let got = await run(cli, ["get", a.address, "--json"])
                    return (i, got.ok ? HerdrAgents.title(get: got.data, app: a.app) : nil)
                }
            }
            return await group.reduce(into: [Int: String]()) { $0[$1.0] = $1.1 }
        }
        return agents.enumerated().map { i, a in var a = a; a.title = titles[i]; return a }
    }

    private struct Reply: Sendable {
        let ok: Bool
        let data: Data
    }

    /// Runs a Herdr command off the main thread.
    nonisolated private static func run(_ exe: String, _ args: [String]) async -> Reply {
        await withCheckedContinuation { done in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            let out = Pipe()
            p.standardOutput = out
            p.standardError = out
            p.standardInput = FileHandle.nullDevice
            p.terminationHandler = { p in
                let data = out.fileHandleForReading.readDataToEndOfFile()
                done.resume(returning: Reply(ok: p.terminationStatus == 0, data: data))
            }
            do { try p.run() } catch { done.resume(returning: Reply(ok: false, data: Data())) }
        }
    }
}
