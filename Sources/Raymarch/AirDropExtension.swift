import AppKit
import RaymarchCore

/// AirDrop through the system share sheet. airdrop:clipboard sends what is on the clipboard: copied files
/// as they are, a link as a link (it opens in Safari on the other device), text or an image as a new file.
/// airdrop:send sends the files selected in Finder, or copied files, or ones picked in an open panel.
@MainActor
final class AirDropExtension: NSObject, LauncherExtension, NSSharingServiceDelegate {
    static let id = "airdrop"
    private let host: ExtensionHost
    /// The share in progress, kept alive until AirDrop reports how it went.
    private var service: NSSharingService?
    private var problem = ""

    init(host: ExtensionHost) { self.host = host }

    var commands: [Command] {
        [Command(id: "clipboard", title: "clipboard") { [unowned self] in sendClipboard() },
         Command(id: "send", title: "send") { [unowned self] in sendFiles() }]
    }

    private func sendClipboard() {
        if let files = Outgoing.clipboardFiles() { share(files); return }
        if let link = Outgoing.clipboardLink() { share([link]); return }
        if let file = Outgoing.clipboardContentFile(folder: "raymarch-airdrop") { share(file); return }
        fail("The clipboard has nothing to send")
    }

    private func sendFiles() {
        if let files = Outgoing.finderSelection() ?? Outgoing.clipboardFiles() { share(files); return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "AirDrop"
        panel.message = "Choose files to send with AirDrop"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        share(panel.urls)
    }

    private func share(_ items: [Any]) {
        guard let airdrop = NSSharingService(named: .sendViaAirDrop) else { fail("AirDrop is not available on this Mac"); return }
        guard airdrop.canPerform(withItems: items) else { fail("AirDrop can't send this"); return }
        airdrop.delegate = self
        service = airdrop
        // The AirDrop window belongs to the frontmost app, so come forward or it opens behind.
        NSApp.activate(ignoringOtherApps: true)
        airdrop.perform(withItems: items)
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        Task { @MainActor in service = nil }
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in
            service = nil
            // Closing the AirDrop window is reported as a cancellation; that isn't worth a message.
            if (error as NSError).code != NSUserCancelledError { fail(message) }
        }
    }

    private func fail(_ message: String) {
        problem = message
        host.present(PanelMode(name: "airdrop", placeholder: "airdrop") { [unowned self] _ in
            PanelResults([PanelItem(title: problem, iconPath: nil, symbol: "xmark.octagon", keepsOpen: true) {}])
        } onClose: { [unowned self] in
            host.root("")
        }, "")
    }
}
