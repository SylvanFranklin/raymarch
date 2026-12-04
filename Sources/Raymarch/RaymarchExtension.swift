import AppKit

/// Raymarch's own commands: raymarch:reload re-reads the config even if the file looks unchanged.
@MainActor
final class RaymarchExtension: LauncherExtension {
    static let id = "raymarch"
    private let reload: () -> Void

    init(reload: @escaping () -> Void) { self.reload = reload }

    var commands: [Command] {
        [Command(id: "reload", title: "reload", keepsOpen: true) { [unowned self] in reload() }]
    }
}
