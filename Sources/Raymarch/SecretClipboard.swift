import AppKit

/// Secrets on the clipboard: marked concealed and transient, so clipboard managers (and Raymarch's
/// clipboard history) skip them, and cleared after a time if still there.
@MainActor
enum SecretClipboard {
    static func copy(_ secret: String, clearAfter: Double) {
        let pb = NSPasteboard.general
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
        pb.clearContents()
        pb.declareTypes([.string, concealed, transient], owner: nil)
        pb.setString(secret, forType: .string)
        pb.setString("", forType: concealed)
        pb.setString("", forType: transient)
        guard clearAfter > 0 else { return }
        let change = pb.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + clearAfter) {
            if pb.changeCount == change { pb.clearContents() }
        }
    }
}
