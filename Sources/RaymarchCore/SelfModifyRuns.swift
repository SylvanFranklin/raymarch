import Foundation

/// The agents raymarch:self_modify started, by their Rex session: followed while they work, then kept
/// as finished until you open one. Codable, since the agent restarts Raymarch and the list must outlive it.
public struct SelfModifyRuns: Codable, Equatable, Sendable {
    public struct Run: Codable, Equatable, Sendable {
        public let session: String
        /// The change asked for.
        public let task: String
        /// It was seen at work; only after that does an idle agent count as finished.
        public var started = false
        public var finished = false
    }

    public private(set) var runs: [Run] = []
    /// Every session started and not closed with `closeAll`, kept after its run is opened or dropped.
    public private(set) var sessions: [String] = []

    public init() {}

    private enum CodingKeys: String, CodingKey { case runs, sessions }

    /// Lists saved before `sessions` existed take it from their runs.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runs = try c.decode([Run].self, forKey: .runs)
        sessions = try c.decodeIfPresent([String].self, forKey: .sessions) ?? runs.map(\.session)
    }

    public mutating func add(session: String, task: String) {
        runs.removeAll { $0.session == session }
        runs.append(Run(session: session, task: task))
        if !sessions.contains(session) { sessions.append(session) }
    }

    /// Forgets every run and session; returns the sessions, to be closed.
    public mutating func closeAll() -> [String] {
        defer { runs = []; sessions = [] }
        return sessions
    }

    public mutating func remove(_ session: String) { runs.removeAll { $0.session == session } }

    public func run(_ session: String) -> Run? { runs.first { $0.session == session } }

    /// The sessions of the runs not finished yet.
    public var watching: Set<String> { Set(runs.filter { !$0.finished }.map(\.session)) }

    /// Takes the state of the agent in each watched session, as `RexAgents.Agent.state`; a session
    /// missing from `states` has no agent any more. Returns the runs that finished with this update.
    /// A run whose agent is gone after it started is dropped: its session was closed.
    public mutating func update(_ states: [String: String]) -> [Run] {
        var done: [Run] = []
        runs = runs.compactMap { r in
            guard !r.finished else { return r }
            var r = r
            switch states[r.session] {
            case nil:
                return r.started ? nil : r
            case "working", "running", "blocked":
                r.started = true
            case _ where r.started:
                r.finished = true
                done.append(r)
            default:
                break
            }
            return r
        }
        return done
    }
}
