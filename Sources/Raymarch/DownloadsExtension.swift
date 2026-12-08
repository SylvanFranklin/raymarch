import AppKit
import RaymarchCore

/// downloads:show_last shows the file added last to the downloads folder, selected in Finder.
@MainActor
final class DownloadsExtension: LauncherExtension {
    static let id = "downloads"
    private let host: ExtensionHost
    private var folder = ""
    private var problem = ""

    init(host: ExtensionHost) { self.host = host }

    func apply(_ s: ExtensionSettings) throws { folder = try s.path("path") }

    var commands: [Command] {
        [Command(id: "show_last", title: "show_last") { [unowned self] in showLast() }]
    }

    private func showLast() {
        let folder = folder
        Task.detached(priority: .userInitiated) {
            let last = Downloads.last(Downloads.entries(in: folder))
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let last { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: last.path)]) }
                else { fail("No downloads in \(FileSearch.folder(of: folder + "/x", home: NSHomeDirectory()))") }
            }
        }
    }

    private func fail(_ message: String) {
        problem = message
        host.show(PanelMode(name: "downloads", placeholder: "downloads") { [unowned self] _ in
            PanelResults([PanelItem(title: problem, iconPath: nil, symbol: "tray", keepsOpen: true) {}])
        } onClose: { [unowned self] in
            host.root("")
        }, "")
    }
}
