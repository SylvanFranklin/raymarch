import Foundation

/// Reading the output of the tailscale CLI's `file` commands.
public enum Taildrop {
    /// A device files can be sent to, from `tailscale file cp --targets`.
    public struct Target: Equatable, Sendable {
        public let name: String
        public let address: String
        /// Why it may not receive right now, e.g. "offline; last seen 28m0s ago"; empty when online.
        public let note: String
        public var online: Bool { !note.hasPrefix("offline") }
    }

    /// Lines of "address<TAB>name[<TAB>note]"; anything else (such as a version warning) is skipped.
    /// Online devices come first, each group in the CLI's order.
    public static func targets(fromListing text: String) -> [Target] {
        let all = text.split(whereSeparator: \.isNewline).compactMap { line -> Target? in
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty, !parts[0].contains(" ") else { return nil }
            return Target(name: parts[1], address: parts[0], note: parts.count > 2 ? parts[2] : "")
        }
        return all.filter(\.online) + all.filter { !$0.online }
    }
}
