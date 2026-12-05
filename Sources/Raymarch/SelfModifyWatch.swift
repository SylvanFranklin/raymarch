import AppKit
import RaymarchCore
import UserNotifications

/// Follows the agents raymarch:self_modify started, while Raymarch runs and across its restarts: every
/// few seconds it reads their state from Rex, and when one finishes, posts a notification
/// (self_modify_notify) whose click brings Rex forward on the agent's pane (self_modify_notify_opens_agent),
/// or else opens the launcher, where the finished agent leads the root search until you open it. Needs the rex extension, which gives it the way to read agents.
@MainActor
final class SelfModifyWatch: NSObject, UNUserNotificationCenterDelegate {
    static let shared = SelfModifyWatch()
    private static let key = "selfModifyRuns"

    private(set) var runs = UserDefaults.standard.data(forKey: SelfModifyWatch.key)
        .flatMap { try? JSONDecoder().decode(SelfModifyRuns.self, from: $0) } ?? SelfModifyRuns()
    var notify = true
    var opensAgent = true
    /// The work of reading the agents in some sessions; set by the rex extension while it is on.
    var fetch: ((Set<String>) -> (@Sendable () async -> [RexAgents.Agent]?)?)? { didSet { watch() } }
    /// Opens the launcher, for a click on the notification.
    var show: () -> Void = {}
    /// Brings Rex forward on an agent's pane; set by the rex extension.
    var showAgent: ((RexAgents.Agent) -> Void)?
    private var polling = false

    /// Notifications need a bundle; `swift run` has none.
    private let canNotify = Bundle.main.bundlePath.hasSuffix(".app") && Bundle.main.bundleIdentifier != nil

    override private init() {
        super.init()
        if canNotify { UNUserNotificationCenter.current().delegate = self }
    }

    func add(session: String, task: String) {
        runs.add(session: session, task: task)
        save()
        if notify && canNotify {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, error in
                if let error { NSLog("raymarch: notifications: \(error)") }
            }
        }
        watch()
    }

    /// You opened the agent: a finished one is done with.
    func opened(_ session: String) {
        guard runs.run(session)?.finished == true else { return }
        runs.remove(session)
        save()
    }

    /// Forgets every agent started; returns their sessions, to be closed.
    func closeAll() -> [String] {
        let sessions = runs.closeAll()
        save()
        if canNotify { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: sessions.map { "self-modify-" + $0 }) }
        return sessions
    }

    private func save() {
        if let data = try? JSONEncoder().encode(runs) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    private func watch() {
        guard !polling, !runs.watching.isEmpty, fetch != nil else { return }
        polling = true
        Task {
            while true {
                let sessions = runs.watching
                guard !sessions.isEmpty, let work = fetch?(sessions) else { polling = false; return }
                if let agents = await work() {
                    // Of several agents in a session, the one that needs you or works counts.
                    var found: [String: RexAgents.Agent] = [:]
                    for a in agents where sessions.contains(a.terminal.sessionID) {
                        if let s = found[a.terminal.sessionID], RexAgents.rank(s.state) <= RexAgents.rank(a.state) { continue }
                        found[a.terminal.sessionID] = a
                    }
                    let before = runs
                    let done = runs.update(found.mapValues(\.state))
                    if runs != before { save() }
                    for r in done { post(r, found[r.session]) }
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    /// Says how the agent ended and what it last reported, from what it told Rex.
    private func post(_ run: SelfModifyRuns.Run, _ agent: RexAgents.Agent?) {
        let n = SelfModifyRuns.notice(run, state: agent?.state ?? "done", message: agent?.message, doing: agent?.title,
                                       session: agent?.terminal.sessionLabel)
        NSLog("raymarch: self_modify: \(n.title): \(run.task): \(n.body)")
        guard notify, canNotify else { return }
        let content = UNMutableNotificationContent()
        content.title = n.title
        content.subtitle = n.subtitle
        content.body = n.body
        content.sound = .default
        content.threadIdentifier = "self-modify"
        content.userInfo = ["session": run.session]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "self-modify-" + run.session,
                                                                     content: content, trigger: nil)) { error in
            if let error { NSLog("raymarch: notification: \(error)") }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let session = response.notification.request.content.userInfo["session"] as? String
        Task { @MainActor in await SelfModifyWatch.shared.clicked(session) }
        done()
    }

    /// Shows the agent the notification was about, or the launcher when it can't be found.
    private func clicked(_ session: String?) async {
        if opensAgent, let session, let showAgent, let work = fetch?([session]),
           let agent = await work()?.first(where: { $0.terminal.sessionID == session }) {
            showAgent(agent)
            opened(session)
        } else {
            show()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound])
    }
}
