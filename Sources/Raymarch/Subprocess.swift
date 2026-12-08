import Foundation

/// Runs a command-line tool off the main thread and collects what it prints.
enum Subprocess {
    struct Reply: Sendable {
        /// It ran and exited with 0.
        let ok: Bool
        let data: Data
    }

    /// What the tool printed so far, and how far it is: its output ended, it exited.
    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        private var ended = false, exited = false, taken = false

        func append(_ chunk: Data) { lock.lock(); data.append(chunk); lock.unlock() }
        /// Records one of the two ends; true when both have happened.
        func outputEnded() -> Bool { lock.lock(); defer { lock.unlock() }; ended = true; return exited }
        func processExited() -> Bool { lock.lock(); defer { lock.unlock() }; exited = true; return ended }
        /// The output, for the first caller only.
        func take() -> Data? {
            lock.lock(); defer { lock.unlock() }
            if taken { return nil }
            taken = true
            return data
        }
    }

    /// `errors` adds what the tool writes to stderr to the reply; it is otherwise dropped.
    /// The output is read while the tool runs: a tool that prints more than a pipe holds (64 KB) stops
    /// until something reads it, so reading only after it exits would wait forever.
    static func run(_ exe: String, _ args: [String], errors: Bool = false) async -> Reply {
        await withCheckedContinuation { done in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            let out = Pipe()
            p.standardOutput = out
            p.standardError = errors ? out : FileHandle.nullDevice
            p.standardInput = FileHandle.nullDevice
            let reader = out.fileHandleForReading
            let collected = Collector()
            // Runs only after the tool exited.
            let finish: @Sendable () -> Void = {
                guard let data = collected.take() else { return }
                reader.readabilityHandler = nil
                done.resume(returning: Reply(ok: p.terminationStatus == 0, data: data))
            }
            reader.readabilityHandler = { handle in
                let chunk = handle.availableData
                if !chunk.isEmpty { collected.append(chunk); return }
                handle.readabilityHandler = nil
                if collected.outputEnded() { finish() }
            }
            p.terminationHandler = { _ in
                if collected.processExited() { finish(); return }
                // Something the tool started still holds the pipe open: do not wait for it.
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1, execute: finish)
            }
            do { try p.run() } catch {
                reader.readabilityHandler = nil
                if collected.take() != nil { done.resume(returning: Reply(ok: false, data: Data())) }
            }
        }
    }
}
