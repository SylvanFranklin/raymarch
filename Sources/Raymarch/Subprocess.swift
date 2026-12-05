import Foundation

/// Runs a command-line tool off the main thread and collects what it prints.
enum Subprocess {
    struct Reply: Sendable {
        /// It ran and exited with 0.
        let ok: Bool
        let data: Data
    }

    /// `errors` adds what the tool writes to stderr to the reply; it is otherwise dropped.
    static func run(_ exe: String, _ args: [String], errors: Bool = false) async -> Reply {
        await withCheckedContinuation { done in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            let out = Pipe()
            p.standardOutput = out
            p.standardError = errors ? out : FileHandle.nullDevice
            p.standardInput = FileHandle.nullDevice
            p.terminationHandler = { p in
                let data = out.fileHandleForReading.readDataToEndOfFile()
                done.resume(returning: Reply(ok: p.terminationStatus == 0, data: data))
            }
            do { try p.run() } catch { done.resume(returning: Reply(ok: false, data: Data())) }
        }
    }
}
