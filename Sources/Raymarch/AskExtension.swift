import AppKit
import RaymarchCore

/// Typing # turns the search into a question. Enter closes the launcher and runs the configured command
/// with the question as its last argument; what it prints is copied when it finishes. ## runs
/// deep_command. The answer, or why there is none, is the first row the next time the launcher opens.
@MainActor
final class AskExtension: LauncherExtension {
    static let id = "ask"
    private enum State {
        case asking(String)
        case answered(String)
        case failed(String)
    }
    private let host: ExtensionHost
    private var command: [String] = []
    private var deepCommand: [String] = []
    private var state: State?
    /// Counts the questions asked, so an answer that arrives after a newer question is dropped.
    private var asked = 0

    init(host: ExtensionHost) { self.host = host }

    func apply(_ settings: ExtensionSettings) throws {
        command = try settings.strings("command").map { ($0 as NSString).expandingTildeInPath }
        deepCommand = try settings.strings("deep_command").map { ($0 as NSString).expandingTildeInPath }
        guard !command.isEmpty else { throw ConfigError("set extensions.ask.command to the command that answers") }
    }

    func lead(for query: String) -> [PanelItem] {
        if let request = Ask.request(fromQuery: query) {
            let symbol = host.symbol(Self.qualified("question"), "number")
            let kind = ItemKind(label: request.deep ? "Ask, thinking longer" : "Ask")
            guard !request.question.isEmpty else {
                return [PanelItem(title: "Ask a question", iconPath: nil, symbol: symbol, kind: kind, keepsOpen: true) {}]
            }
            return [PanelItem(title: request.question, iconPath: nil, symbol: symbol, kind: kind) { [unowned self] in ask(request) }]
        }
        guard query.isEmpty, let state else { return [] }
        switch state {
        case .asking(let question):
            return [PanelItem(title: question, iconPath: nil, kind: ItemKind(label: "Asking", standalone: true),
                              keepsOpen: true, busy: true) {}]
        case .answered(let answer):
            return [PanelItem(title: answer, iconPath: nil, symbol: "text.quote", kind: .calculator) { Self.copy(answer) }]
        case .failed(let why):
            return [PanelItem(title: why, iconPath: nil, symbol: "xmark.octagon",
                              kind: ItemKind(label: "No answer", standalone: true), keepsOpen: true) {}]
        }
    }

    /// An answer stays until the launcher has been opened and closed once more.
    func panelDidClose() {
        if case .asking = state { return }
        state = nil
    }

    func disable() { state = nil }

    private func ask(_ request: Ask.Request) {
        let argv = (request.deep && !deepCommand.isEmpty ? deepCommand : command) + [request.question]
        asked += 1
        let mine = asked
        state = .asking(request.question)
        Task {
            let reply = await Subprocess.run(argv[0], Array(argv.dropFirst()))
            guard mine == asked else { return }
            let text = String(decoding: reply.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if reply.ok, !text.isEmpty {
                Self.copy(text)
                state = .answered(text)
            } else {
                state = .failed(text.isEmpty ? "\(argv[0]) printed nothing" : text)
            }
            host.refresh("apps")
        }
    }

    private static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
