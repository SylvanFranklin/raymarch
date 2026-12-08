import AVFoundation
@preconcurrency import CoreML
import FluidAudio

/// Speech to text on this Mac through FluidAudio. The model is loaded once and kept, so a recording is
/// transcribed in one pass when it ends.
public actor Transcriber {
    public struct NotLoaded: Error {}
    public struct TooShort: Error {}
    public struct NoModel: Error {}

    /// The models a folder can hold, each told apart by one file in it. A Parakeet v3 folder has the
    /// v2 joint model as well, so the order of the cases is the order they are looked for in.
    public enum Model: CaseIterable, Sendable {
        /// FluidInference/cohere-transcribe-2.0-nano-coreml, its q8 or f16 folder
        case cohereNano
        /// FluidInference/parakeet-tdt-0.6b-v3-coreml
        case parakeetV3
        /// FluidInference/parakeet-tdt-0.6b-v2-coreml
        case parakeetV2

        var marker: String {
            switch self {
            case .cohereNano: ModelNames.CohereTranscribe.encoderCompiledFile
            case .parakeetV3: ModelNames.ASR.jointV3File
            case .parakeetV2: ModelNames.ASR.jointFile
            }
        }

        public init?(in directory: URL) {
            guard let found = Self.allCases.first(where: { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0.marker).path) }) else { return nil }
            self = found
        }
    }

    /// The folders in a directory, and one level below it, that hold a model, as paths from the
    /// directory: the Parakeet repos are such folders themselves, and the Cohere repo keeps one for
    /// each precision.
    public static func models(in directory: URL) -> [String] {
        func folders(_ path: String) -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent(path).path)) ?? [])
                .filter { !$0.hasPrefix(".") && !$0.hasSuffix(".mlmodelc") }
                .map { path.isEmpty ? $0 : path + "/" + $0 }
        }
        let top = folders("")
        return (top + top.flatMap(folders)).filter { Model(in: directory.appendingPathComponent($0)) != nil }.sorted()
    }

    private enum Engine {
        case parakeet(AsrManager, AsrModelVersion)
        case cohere(CoherePipeline, CoherePipeline.LoadedModels)
    }

    private var engine: Engine?
    private var waking: Task<Void, Never>?
    private let converter = AudioConverter(sampleRate: 16_000)

    public init() {}

    /// Loads the compiled models in a folder; nothing is downloaded. Then runs them once, so the first
    /// real recording is not the slow one.
    public func load(from directory: URL) async throws {
        guard let model = Model(in: directory) else { throw NoModel() }
        switch model {
        case .cohereNano:
            engine = .cohere(CoherePipeline(), try await CoherePipeline.loadModels(
                encoderDir: directory, decoderDir: directory, vocabDir: directory, model: .transcribe2Nano))
        case .parakeetV3, .parakeetV2:
            let configuration = MLModelConfiguration()
            configuration.computeUnits = .all
            configuration.allowLowPrecisionAccumulationOnGPU = AsrModels.defaultConfiguration().allowLowPrecisionAccumulationOnGPU
            let version: AsrModelVersion = model == .parakeetV3 ? .v3 : .v2
            let loaded = AsrManager()
            try await loaded.loadModels(AsrModels.loadLocal(from: directory, version: version, configuration: configuration))
            engine = .parakeet(loaded, version)
        }
        wake()
        await waking?.value
    }

    /// Runs the model on 0.3 s of silence, the least it takes. Left idle for a while, the model can take
    /// most of a second to answer (600 to 950 ms measured with Parakeet, against 50 ms right after a
    /// run), so this is called when a recording starts and the wait is spent while the key is held.
    public func wake() {
        waking = Task { _ = try? await run([Float](repeating: 0, count: 4800), sampleRate: 16_000) }
    }

    /// The text spoken in one channel of samples. Throws for less than 0.3 s of audio.
    public func transcribe(_ samples: [Float], sampleRate: Double) async throws -> String {
        await waking?.value
        return try await run(samples, sampleRate: sampleRate)
    }

    private func run(_ samples: [Float], sampleRate: Double) async throws -> String {
        let audio = sampleRate == 16_000 ? samples : try converter.resample(samples, from: sampleRate)
        switch engine {
        case nil:
            throw NotLoaded()
        case .parakeet(let manager, let version):
            var state = try TdtDecoderState(decoderLayers: version.decoderLayers)
            return try await manager.transcribe(audio, decoderState: &state).text
        case .cohere(let pipeline, let models):
            // Parakeet refuses so short a clip itself; this model would write something made up.
            guard audio.count >= 4800 else { throw TooShort() }
            return try await pipeline.transcribeLong(audio: audio, models: models, transcriptMode: .clean).text
        }
    }
}
