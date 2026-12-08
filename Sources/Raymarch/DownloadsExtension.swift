import AppKit
import RaymarchCore

/// downloads:show_last shows the file added last to the downloads folder, selected in Finder.
/// downloads:show_last_media does the same for the movie or picture added last under the media folders.
@MainActor
final class DownloadsExtension: LauncherExtension {
    static let id = "downloads"
    private let host: ExtensionHost
    private var folder = ""
    private var mediaFolders: [String] = []
    private var problem = ""

    init(host: ExtensionHost) { self.host = host }

    func apply(_ s: ExtensionSettings) throws {
        folder = try s.path("path")
        mediaFolders = try s.strings("media_paths").map { ($0 as NSString).expandingTildeInPath }
    }

    var commands: [Command] {
        [Command(id: "show_last", title: "show_last") { [unowned self] in showLast() },
         Command(id: "show_last_media", title: "show_last_media") { [unowned self] in showLastMedia() }]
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

    private func showLastMedia() {
        let folders = mediaFolders
        Task.detached(priority: .userInitiated) {
            let last = Downloads.last(Downloads.media(in: folders))
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let last { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: last.path)]) }
                else {
                    let home = NSHomeDirectory()
                    fail("No movies or pictures in \(folders.map { FileSearch.folder(of: $0 + "/x", home: home) }.joined(separator: ", "))")
                }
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
