import AVFoundation
import Foundation
import Testing
@testable import RaymarchSpeech

@Suite struct TranscriberTests {
    /// The model folders [extensions.dictation] can load, those of them that are on this Mac.
    private static let models = ["parakeet-tdt-0.6b-v2-coreml", "parakeet-tdt-0.6b-v3-coreml", "cohere-transcribe-2.0-nano-coreml/q8"]
        .map { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FluidAudio/Models/" + $0) }
        .filter { FileManager.default.fileExists(atPath: $0.path) }

    /// The clip is LibriSpeech test-clean 1320-122612-0006 (CC BY 4.0): 4.8 s, 16 kHz, one channel.
    @Test(arguments: models)
    func transcribesAReferenceClip(model: URL) async throws {
        let url = try #require(Bundle.module.url(forResource: "retrace", withExtension: "wav", subdirectory: "Fixtures"))
        let file = try AVAudioFile(forReading: url)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = Array(UnsafeBufferPointer(start: try #require(buffer.floatChannelData)[0], count: Int(buffer.frameLength)))

        let transcriber = Transcriber()
        try await transcriber.load(from: model)
        let text = try await transcriber.transcribe(samples, sampleRate: file.processingFormat.sampleRate)
        let words = text.lowercased().filter { $0.isLetter || $0 == " " }.split(separator: " ").joined(separator: " ")
        #expect(words == "let us retrace our steps and examine as we go with keener eyes")

        // A tap of the key: under 0.3 s is refused, not transcribed into something made up.
        await #expect(throws: (any Error).self) {
            try await transcriber.transcribe([Float](repeating: 0, count: 1600), sampleRate: 16_000)
        }
    }

    @Test func findsModelFoldersByTheirFiles() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        for path in ["v2/JointDecision.mlmodelc", "v3/JointDecision.mlmodelc", "v3/JointDecisionv3.mlmodelc",
                     "cohere/q8/cohere_encoder.mlmodelc", "vad/silero.mlmodelc"] {
            try files.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        #expect(Transcriber.models(in: root) == ["cohere/q8", "v2", "v3"])
        #expect(Transcriber.Model(in: root.appendingPathComponent("v3")) == .parakeetV3)
        #expect(Transcriber.Model(in: root.appendingPathComponent("v2")) == .parakeetV2)
        #expect(Transcriber.Model(in: root.appendingPathComponent("vad")) == nil)
    }

    @Test func refusesBeforeTheModelIsLoaded() async {
        await #expect(throws: Transcriber.NotLoaded.self) {
            try await Transcriber().transcribe([Float](repeating: 0, count: 16_000), sampleRate: 16_000)
        }
    }
}
