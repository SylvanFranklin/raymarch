import Foundation

/// Reads the log of raymarch:self_update. Its script marks each step with a line
/// "raymarch-update: <text>"; the last one is "raymarch-update: done: <text>" or "raymarch-update: failed: <text>".
public enum SelfUpdateLog {
    public enum State: Equatable, Sendable {
        case running(String)
        case done(String)
        case failed(String)
    }

    public static let marker = "raymarch-update: "

    /// The state the newest marked line gives; nil when there is none yet.
    public static func state(_ log: String) -> State? {
        guard let line = log.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix(marker) }) else { return nil }
        let text = line.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("done: ") { return .done(String(text.dropFirst(6))) }
        if text.hasPrefix("failed: ") { return .failed(String(text.dropFirst(8))) }
        return .running(text)
    }
}
