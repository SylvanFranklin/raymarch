import AVFoundation
@preconcurrency import CoreML
import FluidAudio

/// Speech to text on this Mac: Parakeet TDT v2 through FluidAudio. The model is loaded once and kept,
/// so a recording is transcribed in one pass when it ends.
public actor Transcriber {
    public struct NotLoaded: Error {}

    private var manager: AsrManager?
    private let converter = AudioConverter(sampleRate: 16_000)

    public init() {}

    /// Loads the compiled models in a folder (FluidInference/parakeet-tdt-0.6b-v2-coreml); nothing is
    /// downloaded. Then transcribes a second of silence, so the first real recording is not the slow one.
    public func load(from directory: URL) async throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        configuration.allowLowPrecisionAccumulationOnGPU = AsrModels.defaultConfiguration().allowLowPrecisionAccumulationOnGPU
        let loaded = AsrManager()
        try await loaded.loadModels(AsrModels.loadLocal(from: directory, version: .v2, configuration: configuration))
        manager = loaded
        _ = try? await transcribe([Float](repeating: 0, count: 16_000), sampleRate: 16_000)
    }

    /// The text spoken in one channel of samples. Throws for less than 0.3 s of audio.
    public func transcribe(_ samples: [Float], sampleRate: Double) async throws -> String {
        guard let manager else { throw NotLoaded() }
        let audio = sampleRate == 16_000 ? samples : try converter.resample(samples, from: sampleRate)
        var state = try TdtDecoderState(decoderLayers: AsrModelVersion.v2.decoderLayers)
        return try await manager.transcribe(audio, decoderState: &state).text
    }
}
