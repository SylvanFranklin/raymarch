import AppKit
import RaymarchCore

/// How a coding agent from Rex or Herdr is shown as a row: what it is doing as the title, its harness's
/// logo as the icon, and Herdr's working look while it works.
@MainActor
enum AgentRows {
    static let herdrID = "dev.herdr.app"
    /// The mode name of the root search, refreshed when agents change while it shows them.
    static let rootMode = "apps"
    /// Agents are left out of the root search, by the toggle_agents keybind; remembered across launches.
    static var hidden = UserDefaults.standard.bool(forKey: "agentsHidden") {
        didSet { UserDefaults.standard.set(hidden, forKey: "agentsHidden") }
    }

    static func item(title: String, harness: String, status: String, action: @escaping () -> Void) -> PanelItem {
        var item = PanelItem(title: title, iconPath: nil, symbol: symbol(status), image: HarnessLogo.image(for: harness),
                             kind: ItemKind(label: status), keepsOpen: true, action: action)
        item.working = isWorking(status)
        return item
    }

    static func isWorking(_ status: String) -> Bool { status == "working" || status == "running" }

    private static func symbol(_ status: String) -> String {
        switch status {
        case "blocked": "exclamationmark.bubble"
        case "working", "running": "ellipsis.circle"
        case "done": "checkmark.circle"
        default: "pause.circle"
        }
    }
}

/// How one agent reads in the launcher, whichever app runs it.
struct AgentLabel {
    /// What it is doing and where: its row's title, and what a search matches.
    let title: String
    /// Its harness, e.g. "claude-code": named in the rows about it, and its logo is the row's icon.
    let app: String
    /// "working", "blocked", "idle", …
    let status: String
    /// Where it runs, for the message prompt: "message claude in <place>".
    let place: String
}

/// The agents running in one app (Rex, Herdr) as the launcher shows them: rows of the root search or a
/// list behind "<id>:agents", the ones that need you first, kept current while the launcher is open.
/// Enter on an agent opens a prompt: type a message and Enter sends it to the agent, or with nothing
/// typed, shows the agent in its app. An extension supplies only what differs, as a `Source`.
@MainActor
final class AgentList<Agent: Sendable> {
    struct Source {
        /// The app the agents run in, as rows name it: "Rex".
        let name: String
        /// The extension's id, which starts its mode names: "<id>-agents" and "<id>-message".
        let id: String
        /// Shown when the app's command-line tool can't be found, and when the app isn't running.
        let missing: String, stopped: String
        let label: (Agent) -> AgentLabel
        /// The work of fetching the agents, run off the main thread and giving nil when the app isn't
        /// running; nil itself when the command-line tool can't be found.
        let fetch: () -> (@Sendable () async -> [Agent]?)?
        let send: (_ text: String, Agent) -> Void
        /// Brings the app forward on the agent.
        let show: (Agent) -> Void
    }

    /// Seconds between fetches while the launcher shows the agents.
    var interval = 2.0
    /// Agents are rows of the root search instead of a list behind "<id>:agents".
    var inRoot = true

    private let host: ExtensionHost
    private let source: Source

    /// The agents as of the last fetch, with their labels and a search index made once for it.
    private struct Loaded {
        let agents: [Agent]
        let labels: [AgentLabel]
        let index: SearchIndex

        init(_ agents: [Agent], label: (Agent) -> AgentLabel) {
            self.agents = agents
            labels = agents.map(label)
            index = SearchIndex(names: labels.map(\.title))
        }
    }
    private enum State {
        case loading
        case loaded(Loaded)
        case failed(String)
    }
    private var state = State.loading
    private var polling = false
    private var loading = false
    private var modeName: String { source.id + "-agents" }

    init(host: ExtensionHost, source: Source) {
        self.host = host
        self.source = source
    }

    /// Stops fetching: the launcher closed, or the extension was turned off.
    func stop() { polling = false }

    var commands: [Command] {
        inRoot ? [] : [Command(id: "agents", title: "agents", keepsOpen: true) { [unowned self] in
            if case .failed = state { state = .loading }
            openList()
        }]
    }

    /// Agents in the root search, kept current while the launcher is open: the ones matching what is
    /// typed, and before anything is typed, only the working ones.
    func lead(for query: String) -> [PanelItem] {
        guard inRoot, !AgentRows.hidden else { return [] }
        if !polling { polling = true; load() }
        guard case .loaded(let found) = state else { return [] }
        let shown = query.trimmingCharacters(in: .whitespaces).isEmpty
            ? found.labels.indices.filter { AgentRows.isWorking(found.labels[$0].status) }
            : found.index.rank(query)
        return shown.map { item(found, $0) }
    }

    private var mode: PanelMode {
        PanelMode(name: modeName, placeholder: "search agents", search: { [unowned self] q in
            switch state {
            case .loading:
                return PanelResults([PanelItem(title: "Looking for agents…", iconPath: nil, keepsOpen: true, busy: true) {}])
            case .failed(let message):
                return PanelResults([PanelItem(title: message, iconPath: nil, symbol: "xmark.octagon", keepsOpen: true) {}])
            case .loaded(let found):
                guard !found.agents.isEmpty else {
                    return PanelResults([PanelItem(title: "No agents running in \(source.name)", iconPath: nil, symbol: "moon.zzz", keepsOpen: true) {}])
                }
                let shown = q.trimmingCharacters(in: .whitespaces).isEmpty ? Array(found.agents.indices) : found.index.rank(q)
                return PanelResults(count: shown.count) { [unowned self] i in item(found, shown[i]) }
            }
        }, onClose: { [unowned self] in
            polling = false
            host.root("")
        })
    }

    private func item(_ found: Loaded, _ i: Int) -> PanelItem {
        let agent = found.agents[i], label = found.labels[i]
        return AgentRows.item(title: label.title, harness: label.app, status: label.status) { [unowned self] in
            polling = false
            host.present(messageMode(agent, label), "")
        }
    }

    /// Type a message for one agent: the first row sends it, the other shows the agent in its app.
    private func messageMode(_ agent: Agent, _ label: AgentLabel) -> PanelMode {
        PanelMode(name: source.id + "-message", placeholder: "message \(label.app) in \(label.place)", search: { [unowned self] q in
            let text = q.trimmingCharacters(in: .whitespacesAndNewlines)
            let showRow = PanelItem(title: "Show \(label.app) in \(source.name)", iconPath: nil, symbol: "macwindow",
                                    kind: ItemKind(label: label.status), restoresFocus: false) { [unowned self] in
                polling = false
                source.show(agent)
            }
            guard !text.isEmpty else { return PanelResults([showRow]) }
            let sendRow = PanelItem(title: "Send to \(label.app): \(text)", iconPath: nil, symbol: "paperplane", keepsOpen: true) { [unowned self] in
                source.send(text, agent)
                back()
            }
            return PanelResults([sendRow, showRow])
        }, onClose: { [unowned self] in back() })
    }

    /// Back to where the agent was chosen: the root search, or the list.
    private func back() {
        if inRoot { host.root("") } else { openList() }
    }

    private func openList() {
        polling = true
        load()
        host.present(mode, "")
    }

    private func load() {
        guard !loading else { return }
        guard let fetch = source.fetch() else { state = .failed(source.missing); return }
        loading = true
        Task { [weak self] in
            let agents = await fetch()
            guard let self else { return }
            loading = false
            let label = source.label
            state = agents.map { .loaded(Loaded($0, label: label)) } ?? .failed(source.stopped)
            host.refresh(modeName)
            if inRoot { host.refresh(AgentRows.rootMode) }
            // Keep the list current while it is open.
            guard polling else { return }
            try? await Task.sleep(for: .seconds(interval))
            if polling { load() }
        }
    }
}
