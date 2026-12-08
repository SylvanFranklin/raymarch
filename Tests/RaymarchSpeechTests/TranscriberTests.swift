import AVFoundation
import Foundation
import Testing
@testable import RaymarchSpeech

@Suite struct TranscriberTests {
    /// Where [extensions.dictation] looks for the model unless told otherwise.
    private static let model = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("FluidAudio/Models/parakeet-tdt-0.6b-v2-coreml")

    /// The clip is LibriSpeech test-clean 1320-122612-0006 (CC BY 4.0): 4.8 s, 16 kHz, one channel.
    /// Runs only where the model is.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: model.path), "the Parakeet model is not on this Mac"))
    func transcribesAReferenceClip() async throws {
        let url = try #require(Bundle.module.url(forResource: "retrace", withExtension: "wav", subdirectory: "Fixtures"))
        let file = try AVAudioFile(forReading: url)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = Array(UnsafeBufferPointer(start: try #require(buffer.floatChannelData)[0], count: Int(buffer.frameLength)))

        let transcriber = Transcriber()
        try await transcriber.load(from: Self.model)
        let text = try await transcriber.transcribe(samples, sampleRate: file.processingFormat.sampleRate)
        let words = text.lowercased().filter { $0.isLetter || $0 == " " }.split(separator: " ").joined(separator: " ")
        #expect(words == "let us retrace our steps and examine as we go with keener eyes")

        // A tap of the key: under 0.3 s is refused, not transcribed into something made up.
        await #expect(throws: (any Error).self) {
            try await transcriber.transcribe([Float](repeating: 0, count: 1600), sampleRate: 16_000)
        }
    }

    @Test func refusesBeforeTheModelIsLoaded() async {
        await #expect(throws: Transcriber.NotLoaded.self) {
            try await Transcriber().transcribe([Float](repeating: 0, count: 16_000), sampleRate: 16_000)
        }
    }
}
