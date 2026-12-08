import AVFoundation
import os

/// Records the default input device while a key is held.
///
/// The engine is kept prepared between recordings and read through a sink node. Measured on an M5 Pro
/// MacBook Pro: the first sample is captured about 55 ms after start() is called (90 ms for an engine
/// made at key down), and the end of a recording is at most 11 ms short (up to 80 ms with a tap, which
/// hands audio over in 100 ms pieces).
public final class Recorder: @unchecked Sendable {
    public struct Recording: Sendable {
        /// One channel at the device's sample rate.
        public let samples: [Float]
        public let sampleRate: Double
        public var seconds: Double { sampleRate > 0 ? Double(samples.count) / sampleRate : 0 }
    }

    /// Starting and stopping the engine, one at a time.
    private let queue = DispatchQueue(label: "raymarch.recorder", qos: .userInteractive)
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

    /// Returns once the engine runs, about 50 ms later.
    public func start() throws {
        try queue.sync {
            if stale.withLock({ let was = $0; $0 = false; return was }) || sampleRate == 0 { arm() }
            samples.withLock { $0.removeAll(keepingCapacity: true) }
            try engine.start()
        }
    }

    /// What was recorded, at once. Stopping the engine and preparing it for the next recording takes
    /// about 60 ms, so that is left to finish behind the caller.
    public func stop() -> Recording {
        let recording = Recording(samples: samples.withLock { $0 }, sampleRate: sampleRate)
        queue.async { [self] in
            engine.stop()
            engine.prepare()
        }
        return recording
    }
}
