import Foundation
import StoreKit
import UIKit

/// Anonymous usage events for the team's rollout dashboard: when the app opens and closes, and a
/// few things people do in it (create an account, add a game, finish an analysis). Each install is
/// a random ID made on its first launch. Nothing about the person or their games is sent: no name,
/// email, password, video, game name or stats.
///
/// Off unless the build sets `VANTAGE_USAGE_HOST` and `VANTAGE_USAGE_KEY` (ios/README.md), and
/// off while Share anonymous usage is turned off in Account. Events wait in a small file and go in
/// batches, so a phone that's offline sends them once it's back.
@MainActor
final class UsageReporter {
    static let shared = UsageReporter()

    /// Account's Share anonymous usage switch; on unless turned off.
    static let enabledKey = "usage.enabled"

    private struct Event: Codable {
        let id: String
        let name: String
        let ts: String
        let installID: String
        let sessionID: String
        let appVersion: String
        let build: String
        let osVersion: String
        let device: String
        var durationSeconds: Double?
        var props: [String: String]?
        var env: String?

        enum CodingKeys: String, CodingKey {
            case id, name, ts, build, device, props, env
            case installID = "install_id"
            case sessionID = "session_id"
            case appVersion = "app_version"
            case osVersion = "os_version"
            case durationSeconds = "duration_s"
        }
    }

    /// A session ends once the app has been away this long; coming back sooner continues it.
    private static let sessionGap: TimeInterval = 30 * 60
    /// The most events kept while they can't be sent; the oldest go first past it.
    private static let queueLimit = 500
    private static let batchSize = 50

    private let defaults = UserDefaults.standard
    private let endpoint: URL?
    private let key: String
    private let queueFile = URL.applicationSupportDirectory.appending(path: "usage-queue.json")
    private var queue: [Event] = []
    private var environment = UsageReporter.buildEnvironment
    private var sessionID = UUID().uuidString
    private var sessionStartedAt: Date?
    /// When the app last came to the front, for how long each visit lasted.
    private var activeSince: Date?
    private var backgroundedAt: Date?
    private var sending = false
    /// After the server refuses a batch outright (a wrong key or address), wait before trying again.
    private var pausedUntil: Date?
    private var timer: Timer?
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    private var started = false

    private init() {
        let info = Bundle.main.infoDictionary ?? [:]
        #if DEBUG
        // Debug builds keep the team's own testing out of the dashboard: they report only when
        // pointed somewhere for local testing (ios/README.md, Usage reporting).
        let overrides = ProcessInfo.processInfo.environment
        let address = overrides["VANTAGE_USAGE_URL"] ?? ""
        let key = overrides["VANTAGE_USAGE_KEY"] ?? (info["VantageUsageKey"] as? String) ?? ""
        #else
        let address = (info["VantageUsageURL"] as? String) ?? ""
        let key = (info["VantageUsageKey"] as? String) ?? ""
        #endif
        let url = URL(string: address)
        endpoint = (url?.host ?? "").isEmpty ? nil : url
        self.key = key
    }

    var isEnabled: Bool {
        get { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: Self.enabledKey)
            if !newValue {
                queue.removeAll()
                save()
            }
        }
    }

    /// Whether someone is signed in, which each session_start says.
    var signedIn = false

    /// Whether this build reports at all, so Account only offers the switch where it does something.
    var isConfigured: Bool { endpoint != nil && !key.isEmpty }

    /// Starts the session clock and listens for the app coming and going. Call once, at launch.
    func start() {
        guard !started, isConfigured else { return }
        started = true
        load()
        Task { await resolveEnvironment() }
        let center = NotificationCenter.default
        // swiftlint:disable:next discarded_notification_center_observer - never removed: the reporter lives as long as the app
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { UsageReporter.shared.becameActive() }
        }
        // swiftlint:disable:next discarded_notification_center_observer - never removed: the reporter lives as long as the app
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { UsageReporter.shared.wentAway() }
        }
    }

    /// Records that something happened: a short snake_case name, and a few plain words about it.
    func track(_ name: String, duration: TimeInterval? = nil, props: [String: String]? = nil) {
        guard started, isEnabled else { return }
        let install = installID // On the first event, records first_open before it.
        queue.append(Event(
            id: UUID().uuidString, name: name, ts: Date.now.formatted(.iso8601),
            installID: install, sessionID: sessionID, appVersion: Self.appVersion, build: Self.buildNumber,
            osVersion: "iOS \(UIDevice.current.systemVersion)", device: Self.deviceModel,
            durationSeconds: duration.map { ($0 * 10).rounded() / 10 }, props: props))
        if queue.count > Self.queueLimit { queue.removeFirst(queue.count - Self.queueLimit) }
        save()
        if queue.count >= Self.batchSize { flush() }
    }

    private func becameActive() {
        // Back from an alert or Control Center, the app never left: the session goes on.
        let away = backgroundedAt.map { Date.now.timeIntervalSince($0) } ?? 0
        if sessionStartedAt == nil || away > Self.sessionGap {
            sessionID = UUID().uuidString
            sessionStartedAt = .now
            track("session_start", props: ["signed_in": signedIn ? "yes" : "no"])
        }
        backgroundedAt = nil
        if activeSince == nil { activeSince = .now }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { UsageReporter.shared.flush() }
        }
        flush()
    }

    private func wentAway() {
        backgroundedAt = .now
        // How long this visit lasted; a session's visits add up to its length.
        if let activeSince { track("app_backgrounded", duration: Date.now.timeIntervalSince(activeSince)) }
        activeSince = nil
        timer?.invalidate()
        timer = nil
        // Ask for a little time in the background so this session's events go out now.
        endBackgroundTask()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Send usage") {
            MainActor.assumeIsolated { UsageReporter.shared.endBackgroundTask() }
        }
        flush { UsageReporter.shared.endBackgroundTask() }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// Sends what's waiting, a batch at a time, then calls `done`.
    func flush(done: (() -> Void)? = nil) {
        guard isEnabled, !sending, !queue.isEmpty, let endpoint,
              pausedUntil.map({ $0 < .now }) ?? true else { done?(); return }
        sending = true
        let batch = Array(queue.prefix(Self.batchSize)).map { event -> Event in
            var event = event
            event.env = environment
            return event
        }
        let request = {
            var request = URLRequest(url: endpoint, timeoutInterval: 20)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "content-type")
            request.setValue(key, forHTTPHeaderField: "x-vantage-key")
            request.httpBody = try? JSONEncoder().encode(["events": batch])
            return request
        }()
        Task {
            let status = (try? await URLSession.shared.data(for: request)).flatMap { ($0.1 as? HTTPURLResponse)?.statusCode }
            sending = false
            switch status {
            case .some(200..<300):
                let sent = Set(batch.map(\.id))
                queue.removeAll { sent.contains($0.id) }
                save()
                if !queue.isEmpty { flush(done: done) } else { done?() }
            case .some(400..<500) where status != 429:
                // Refused as sent (a wrong key, an address that isn't open): try again in six hours.
                pausedUntil = .now.addingTimeInterval(6 * 3600)
                done?()
            default:
                done?() // Offline or a server hiccup: the next flush tries again.
            }
        }
    }

    // MARK: - Install, build and device

    private var installID: String {
        if let id = defaults.string(forKey: "usage.installID") { return id }
        let id = UUID().uuidString.lowercased()
        defaults.set(id, forKey: "usage.installID")
        track("first_open")
        return id
    }

    private static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    private static var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    }

    /// The model identifier ("iPhone17,1"), which the dashboard names.
    private static let deviceModel: String = {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { bytes in
            String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }()

    /// Debug and Simulator builds are the team's own; a release build is TestFlight until the App
    /// Store transaction says it was installed from the store.
    nonisolated private static var buildEnvironment: String {
        #if targetEnvironment(simulator)
        return "simulator"
        #elseif DEBUG
        return "debug"
        #else
        return "testflight"
        #endif
    }

    private func resolveEnvironment() async {
        #if !DEBUG && !targetEnvironment(simulator)
        if case .verified(let transaction) = try? await AppTransaction.shared,
           transaction.environment == .production {
            environment = "appstore"
        }
        #endif
    }

    // MARK: - The waiting events, on disk

    private func load() {
        guard let data = try? Data(contentsOf: queueFile),
              let saved = try? JSONDecoder().decode([Event].self, from: data) else { return }
        queue = saved
    }

    private func save() {
        try? FileManager.default.createDirectory(
            at: queueFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(queue).write(to: queueFile, options: .atomic)
    }
}
