import Foundation

/// The title an agent gives its terminal, e.g. Claude Code's "✳ Fix the login bug", made fit for a row.
public enum AgentTitle {
    /// The title without the status marks and spinners agents put before it; nil when nothing is left
    /// or it only names the program.
    public static func clean(_ raw: String?, app: String) -> String? {
        guard let raw else { return nil }
        let text = String(raw.drop { !$0.isLetter && !$0.isNumber }).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        if lower == app.lowercased() || ["claude", "claude code", "claude-code", "codex", "zsh", "bash", "fish"].contains(lower) { return nil }
        return text
    }
}
