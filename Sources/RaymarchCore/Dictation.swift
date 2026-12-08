import Foundation

/// One dictation: what was said, where it was pasted and how long each step took.
public struct Dictation: Equatable, Sendable {
    public let date: Date
    public let text: String
    /// The app that was in front, where the text was pasted.
    public let app: String
    /// Length of the recording, then the time from releasing the key to having the text, and from
    /// there to the paste keystroke.
    public let audioSeconds: Double
    public let decodeMilliseconds: Double
    public let pasteMilliseconds: Double
    /// The text on a single line, for display and matching; made once, not on every search.
    public let preview: String
    let matchText: String

    public init(date: Date, text: String, app: String, audioSeconds: Double, decodeMilliseconds: Double, pasteMilliseconds: Double) {
        self.date = date
        self.text = text
        self.app = app
        self.audioSeconds = audioSeconds
        self.decodeMilliseconds = decodeMilliseconds
        self.pasteMilliseconds = pasteMilliseconds
        preview = String(text.prefix(1000).split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(300))
        matchText = preview.lowercased()
    }
}

extension Dictation: Codable {
    private enum Key: String, CodingKey {
        case ts, text, app, audio_s, decode_ms, paste_ms
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        self.init(date: try c.decode(Date.self, forKey: .ts), text: try c.decode(String.self, forKey: .text),
                  app: try c.decode(String.self, forKey: .app), audioSeconds: try c.decode(Double.self, forKey: .audio_s),
                  decodeMilliseconds: try c.decode(Double.self, forKey: .decode_ms),
                  pasteMilliseconds: try c.decode(Double.self, forKey: .paste_ms))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(date, forKey: .ts)
        try c.encode(text, forKey: .text)
        try c.encode(app, forKey: .app)
        try c.encode((audioSeconds * 100).rounded() / 100, forKey: .audio_s)
        try c.encode((decodeMilliseconds * 10).rounded() / 10, forKey: .decode_ms)
        try c.encode((pasteMilliseconds * 10).rounded() / 10, forKey: .paste_ms)
    }
}

/// The dictations made, one JSON object per line, oldest first:
/// {"ts": ISO 8601 in UTC, "text", "app", "audio_s", "decode_ms", "paste_ms"}.
public enum DictationLog {
    /// `$XDG_DATA_HOME/raymarch/dictation.jsonl`, next to the clipboard history.
    public static var storeURL: URL {
        ClipboardHistory.storeURL.deletingLastPathComponent().appendingPathComponent("dictation.jsonl")
    }

    public static func append(_ dictation: Dictation, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let line = try encoder.encode(dictation) + Data("\n".utf8)
        let files = FileManager.default
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !files.fileExists(atPath: url.path) {
            // What was said can be sensitive; keep the file private to the user.
            files.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        try file.seekToEnd()
        try file.write(contentsOf: line)
    }

    /// Newest first. A missing file is no dictations yet; a line that is not a dictation is left out.
    public static func load(from url: URL) -> [Dictation] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return text.split(separator: "\n").reversed().compactMap { try? decoder.decode(Dictation.self, from: Data($0.utf8)) }
    }

    /// The entries matching a query, best match first and then newest; all of them for an empty query.
    public static func search(_ entries: [Dictation], _ query: String) -> [Dictation] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return entries }
        return entries.enumerated()
            .compactMap { i, e in Fuzzy.score(lowercased: q, e.matchText).map { (e, $0, i) } }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }
            .map(\.0)
    }
}

/// A key held alone to dictate. Carbon hotkeys need a non-modifier key, so these are read from the
/// modifier-change events instead, by key code and the bit that says this one key is down.
public enum HoldKey: String, CaseIterable, Sendable {
    case rightOption = "right_option"
    case rightCommand = "right_command"
    case rightControl = "right_control"
    case rightShift = "right_shift"
    case fn

    public var keyCode: UInt16 {
        switch self {
        case .rightOption: 61
        case .rightCommand: 54
        case .rightControl: 62
        case .rightShift: 60
        case .fn: 63
        }
    }

    /// The bit of an event's modifier flags that is set while this key is down (the left and right
    /// keys of a pair have their own bits below the shared one).
    public var downMask: UInt {
        switch self {
        case .rightOption: 0x40
        case .rightCommand: 0x10
        case .rightControl: 0x2000
        case .rightShift: 0x04
        case .fn: 0x80_0000
        }
    }
}

/// Hold to dictate: what the key going down and up, another key, and a transcription ending each do.
public struct DictationHold: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case idle, recording
        /// Recording with the key let go, after a tap; the next press ends it.
        case latched
        case transcribing
    }
    public enum Event: Equatable, Sendable {
        case keyDown
        /// The key was let go, this many seconds after it went down.
        case keyUp(after: TimeInterval)
        /// Another key was pressed during the hold: the held key is being used as a modifier.
        case otherKey
        /// The transcription of the last recording is done with, pasted or not.
        case finished
    }
    public enum Effect: Equatable, Sendable { case startRecording, stopAndTranscribe, discardRecording }

    /// A key let go sooner than this was tapped, not held.
    public static let tap: TimeInterval = 0.3

    public private(set) var state = State.idle
    /// Whether a tap keeps recording until the next press, which leaves the hands free meanwhile.
    public var tapLatches = false

    public init() {}

    /// Moves to the next state and says what to do; nil for an event that changes nothing, such as the
    /// key repeating, or going down again while the last recording is still being transcribed.
    public mutating func handle(_ event: Event) -> Effect? {
        let next: (State, Effect?)
        switch (state, event) {
        case (.idle, .keyDown): next = (.recording, .startRecording)
        case (.recording, .keyUp(let held)) where tapLatches && held < Self.tap: next = (.latched, nil)
        case (.recording, .keyUp): next = (.transcribing, .stopAndTranscribe)
        case (.recording, .otherKey): next = (.idle, .discardRecording)
        case (.latched, .keyDown): next = (.transcribing, .stopAndTranscribe)
        case (.transcribing, .finished): next = (.idle, nil)
        case (.idle, .keyUp), (.idle, .otherKey), (.idle, .finished),
             (.recording, .keyDown), (.recording, .finished),
             (.latched, .keyUp), (.latched, .otherKey), (.latched, .finished),
             (.transcribing, .keyDown), (.transcribing, .keyUp), (.transcribing, .otherKey):
            next = (state, nil)
        }
        state = next.0
        return next.1
    }
}
