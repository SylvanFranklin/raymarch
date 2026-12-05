import Foundation

/// One transcription from raymarch-transcribe (github: raymarch-transcribe), which records the
/// microphone and transcribes it with NVIDIA Parakeet on device.
public struct Transcript: Codable, Equatable, Sendable {
    public let id: String
    public let date: Date
    /// Seconds of audio.
    public let duration: Double
    public let text: String
}

public enum Transcripts {
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// What `raymarch-transcribe history --json` prints: an array, newest first.
    public static func history(_ data: Data) -> [Transcript] {
        (try? decoder.decode([Transcript].self, from: data)) ?? []
    }

    /// What `raymarch-transcribe record` prints when stopped: one object on its last line.
    public static func recorded(_ data: Data) -> Transcript? {
        let lines = String(decoding: data, as: UTF8.self).split(separator: "\n")
        guard let last = lines.last else { return nil }
        return try? decoder.decode(Transcript.self, from: Data(last.utf8))
    }

    /// One line from `raymarch-transcribe serve`: ready, live (the microphone is on), done or error.
    public struct ServerEvent: Decodable, Sendable {
        public let event: String
        public var entry: Transcript?
        public var message: String?
        public var ms: Int?
    }

    public static func event(_ line: Data) -> ServerEvent? {
        try? decoder.decode(ServerEvent.self, from: line)
    }

    /// "4 s", "1 min 5 s".
    public static func duration(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return s < 60 ? "\(s) s" : "\(s / 60) min \(s % 60) s"
    }
}
