#if RAYMARCH_BLOOD
import RayBlood

/// One synchronous call per prepared ASCII query. Swift owns every buffer.
enum BloodSearch {
    /// On failure deliver no hits, so the caller can safely repeat the search in Swift.
    static func matches(_ query: [UInt8], in names: [UInt8], starts: [UInt64], masks: [UInt64],
                        required: UInt64, anyWordOrder: Bool, _ hit: (Int, Int) -> Void) -> Bool {
        withUnsafeTemporaryAllocation(of: RayMatch.self, capacity: masks.count) { output in
            // Registration, the call and trap inspection must stay on the same native thread.
            guard raymarch_thread_enter() == 0 else { return false }
            let n = raymarch_matches(query, query.count, names, names.count, starts, starts.count,
                                     masks, masks.count, required, anyWordOrder && query.contains(32),
                                     output.baseAddress, output.count)
            let trapped = raymarch_last_trap_code() != 0
            raymarch_thread_leave()
            guard !trapped, n >= 0, n <= output.count else { return false }
            let matches = output.prefix(Int(n))
            guard matches.allSatisfy({ $0.index < masks.count && $0.score > 0 }) else { return false }
            for match in matches { hit(Int(match.index), Int(match.score)) }
            return true
        }
    }
}
#endif
