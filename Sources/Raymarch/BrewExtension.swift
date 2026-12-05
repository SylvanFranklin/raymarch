import AppKit
import RaymarchCore

/// brew:install and brew:uninstall open the launcher on "brew install " / "brew uninstall "; typing a
/// name shows an entry that runs it in place and shows its progress. Started jobs stay listed at the
/// top of the empty search until the launcher closes. brew:upgrade upgrades every outdated formula
/// and cask at once and shows its progress the same way. Enter on a started job shows everything brew
/// printed for it, newest line first, and follows along while it runs.
@MainActor
final class BrewExtension: LauncherExtension {
    static let id = "brew"
    private let host: ExtensionHost
    private let brew = BrewInstaller()

    init(host: ExtensionHost) {
        self.host = host
        brew.onChange = {
            host.refresh("apps")
            host.refresh(Self.logModeName)
        }
    }

    var commands: [Command] {
        [Command(id: "install", title: "install", keepsOpen: true) { [unowned self] in host.root("brew install ") },
         Command(id: "uninstall", title: "uninstall", keepsOpen: true) { [unowned self] in host.root("brew uninstall ") },
         Command(id: "upgrade", title: "upgrade all", keepsOpen: true) { [unowned self] in
             brew.run(.upgrade, [])
             host.root("")
         }]
    }

    func lead(for query: String) -> [PanelItem] {
        if let (action, args) = Brew.command(fromQuery: query) { return [item(action, args)] }
        guard query.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        return brew.recent.map { item($0.action, $0.args) }
    }

    func panelDidClose() { brew.clearFinished() }

    private static let logModeName = "brew-log"

    private func item(_ action: Brew.Action, _ args: [String]) -> PanelItem {
        let name = args.isEmpty ? "everything" : args.joined(separator: " ")
        let run = { [unowned self] in
            brew.run(action, args)
            host.setQuery("")
        }
        let showLog = { [unowned self] in host.present(logMode(action, args), "") }
        switch brew.state(for: action, args) {
        case nil:
            return PanelItem(title: "\(action.verb) \(name)", iconPath: nil,
                             symbol: host.symbol(Self.qualified(action.rawValue), "shippingbox"),
                             kind: ItemKind(label: "Homebrew"), keepsOpen: true, action: run)
        case .running(let status):
            return PanelItem(title: "\(action.ongoing) \(name)", iconPath: nil, kind: ItemKind(label: status, standalone: true),
                             keepsOpen: true, busy: true, action: showLog)
        case .done(let status):
            return PanelItem(title: "\(action.past) \(name)", iconPath: nil, symbol: "checkmark.circle",
                             kind: ItemKind(label: status, standalone: true), keepsOpen: true, action: showLog)
        case .failed(let status):
            return PanelItem(title: "Couldn't \(action.rawValue) \(name)", iconPath: nil, symbol: "xmark.octagon",
                             kind: ItemKind(label: status, standalone: true), keepsOpen: true, action: showLog)
        }
    }

    /// Everything brew printed for one job, newest first under a row for the job itself (Enter on it runs
    /// a finished job again); typing filters the lines and Enter on a line copies it.
    private func logMode(_ action: Brew.Action, _ args: [String]) -> PanelMode {
        PanelMode(name: Self.logModeName, placeholder: "log of brew \(BrewInstaller.key(action, args))", search: { [unowned self] q in
            let needle = q.trimmingCharacters(in: .whitespaces)
            let lines = brew.log(for: action, args).reversed().filter { needle.isEmpty || $0.localizedCaseInsensitiveContains(needle) }
            var job = item(action, args)
            if case .running = brew.state(for: action, args) {} else {
                job = PanelItem(title: job.title, iconPath: nil, symbol: job.symbol, kind: ItemKind(label: "Run again"),
                                keepsOpen: true) { [unowned self] in brew.run(action, args) }
            }
            return PanelResults([job] + lines.map { line in
                PanelItem(title: line, iconPath: nil, symbol: Self.symbol(forLine: line), keepsOpen: true) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(line, forType: .string)
                }
            })
        }, onClose: { [unowned self] in host.root("") })
    }

    private static func symbol(forLine line: String) -> String {
        if Brew.isError(line) || line.hasPrefix("[exited with") { return "xmark.octagon" }
        if line.hasPrefix("Warning: ") { return "exclamationmark.triangle" }
        if line.hasPrefix("==> ") || line.hasPrefix("🍺") { return "arrow.right.circle" }
        return "text.alignleft"
    }
}
