import AVFoundation
import os

/// Records the default input device while a key is held.
///
/// The engine is kept prepared between recordings and read through a sink node. Measured on an M5 Pro
/// MacBook Pro: the first sample is captured about 57 ms after start() (91 ms for an engine made at key
/// down), and stopping loses the last 2 to 10 ms (7 to 80 ms with a tap, which hands audio over in
/// 100 ms pieces).
public final class Recorder: @unchecked Sendable {
    public struct Recording: Sendable {
        /// One channel at the device's sample rate.
        public let samples: [Float]
        public let sampleRate: Double
        public var seconds: Double { sampleRate > 0 ? Double(samples.count) / sampleRate : 0 }
    }

    private var engine = AVAudioEngine()
    private var sampleRate = 0.0
    private let samples = OSAllocatedUnfairLock(initialState: [Float]())
    /// The input device or its format changed, so the engine is made again before the next recording.
    private let stale = OSAllocatedUnfairLock(initialState: false)
    private var observer: NSObjectProtocol?

    public init() {
        arm()
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { [stale] _ in
            stale.withLock { $0 = true }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private func arm() {
        engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        sampleRate = format.sampleRate
        guard sampleRate > 0 else { return } // no input device
        let sink = AVAudioSinkNode { [samples] _, frames, buffers in
            guard let data = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffers)).first?.mData else { return noErr }
            let channel = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: Int(frames))
            samples.withLock { $0.append(contentsOf: channel) }
            return noErr
        }
        engine.attach(sink)
        engine.connect(input, to: sink, format: format)
        engine.prepare()
    }

    public func start() throws {
        if stale.withLock({ let was = $0; $0 = false; return was }) || sampleRate == 0 { arm() }
        samples.withLock { $0.removeAll(keepingCapacity: true) }
        try engine.start()
    }

    public func stop() -> Recording {
        engine.stop()
        let recorded = samples.withLock { $0 }
        engine.prepare()
        return Recording(samples: recorded, sampleRate: sampleRate)
    }
}
