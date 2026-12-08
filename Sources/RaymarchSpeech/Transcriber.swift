import AVFoundation
@preconcurrency import CoreML
import FluidAudio

/// Speech to text on this Mac: Parakeet TDT v2 through FluidAudio. The model is loaded once and kept,
/// so a recording is transcribed in one pass when it ends.
public actor Transcriber {
    public struct NotLoaded: Error {}

    private var manager: AsrManager?
    private var waking: Task<Void, Never>?
    private let converter = AudioConverter(sampleRate: 16_000)

    public init() {}

    /// Loads the compiled models in a folder (FluidInference/parakeet-tdt-0.6b-v2-coreml); nothing is
    /// downloaded. Then runs it once, so the first real recording is not the slow one.
    public func load(from directory: URL) async throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        configuration.allowLowPrecisionAccumulationOnGPU = AsrModels.defaultConfiguration().allowLowPrecisionAccumulationOnGPU
        let loaded = AsrManager()
        try await loaded.loadModels(AsrModels.loadLocal(from: directory, version: .v2, configuration: configuration))
        manager = loaded
        wake()
        await waking?.value
    }

    /// Runs the model on 0.3 s of silence, the least it takes. Left idle for a while, the model can take
    /// most of a second to answer (600 to 950 ms measured, against 50 ms right after a run), so this is
    /// called when a recording starts and the wait is spent while the key is held.
    public func wake() {
        waking = Task { _ = try? await run([Float](repeating: 0, count: 4800), sampleRate: 16_000) }
    }

    /// The text spoken in one channel of samples. Throws for less than 0.3 s of audio.
    public func transcribe(_ samples: [Float], sampleRate: Double) async throws -> String {
        await waking?.value
        return try await run(samples, sampleRate: sampleRate)
    }

    private func run(_ samples: [Float], sampleRate: Double) async throws -> String {
        guard let manager else { throw NotLoaded() }
        let audio = sampleRate == 16_000 ? samples : try converter.resample(samples, from: sampleRate)
        var state = try TdtDecoderState(decoderLayers: AsrModelVersion.v2.decoderLayers)
        return try await manager.transcribe(audio, decoderState: &state).text
    }
}
