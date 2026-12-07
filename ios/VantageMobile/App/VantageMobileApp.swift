import SwiftUI
import UIKit

@main
struct VantageMobileApp: App {
    @State private var accounts: AccountStore
    @State private var store: RunStore
    @State private var importer: RunImporter
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Theme.Fonts.register()
        // Rename game asks in an alert with the current name filled in: the clear button lets people
        // replace it in one tap rather than deleting it a letter at a time (an empty field would
        // mean the automatic name, so it can't start empty).
        UITextField.appearance(whenContainedInInstancesOf: [UIAlertController.self]).clearButtonMode = .whileEditing
        UsageReporter.shared.start()
        let accounts = AccountStore()
        #if DEBUG
        accounts.applyLaunchArguments()
        if LaunchHooks.take("-resetOnboarding") {
            UserDefaults.standard.set(false, forKey: OnboardingPreference.completedKey)
        }
        #endif
        _accounts = State(initialValue: accounts)
        // Earlier releases created the library on first launch, even for guests with no games.
        // Check before RunStore creates it so upgrades keep opening directly to Games.
        OnboardingPreference.initialize(existingInstall: accounts.status != .noAccount ||
            FileManager.default.fileExists(atPath: RunStore.libraryDirectory.path))
        let store = RunStore()
        _store = State(initialValue: store)
        _importer = State(initialValue: RunImporter(store: store))
    }

    var body: some Scene {
        WindowGroup {
            // A local profile is optional. Existing accounts can still sign out.
            Group {
                switch accounts.status {
                case .unavailable:
                    OpeningView()
                case .signedOut:
                    SignInView(accounts: accounts, store: store, importer: importer)
                case .noAccount, .signedIn:
                    GamesListView(store: store, importer: importer, accounts: accounts)
                }
            }
            .animation(.default, value: accounts.status)
            // Each session says whether it opened signed in (UsageReporter).
            .onChange(of: accounts.status, initial: true) { _, status in
                UsageReporter.shared.signedIn = status == .signedIn
            }
            .tint(Theme.Colors.ink)
            // A launch before the first unlock after a restart can't read the account or the games yet.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                reloadUnreadable()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { reloadUnreadable() }
            }
        }
    }

    /// Reads the account and the games again if they couldn't be read before.
    private func reloadUnreadable() {
        accounts.reloadIfUnavailable()
        // Not during an import: reloading removes run folders without `run.json`, as the import's is.
        if store.hadUnreadableRuns, !importer.isRunning { store.reload() }
    }
}

enum OnboardingPreference {
    static let completedKey = "onboarding.completed"

    static func initialize(existingInstall: Bool, defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: completedKey) == nil else { return }
        defaults.set(existingInstall, forKey: completedKey)
    }
}

/// While the account can't be read yet (`AccountStore.Status.unavailable`): the wordmark and a
/// spinner on the page background, rather than Create account.
private struct OpeningView: View {
    var body: some View {
        VStack(spacing: Theme.Spacing.xl) {
            Wordmark(large: true)
            ProgressView()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.background)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Opening Vantage")
    }
}

#if DEBUG
/// The UI check hooks' launch arguments (ios/README.md). Each fires at most once per process, so
/// signing out and back in during a check doesn't run it again.
@MainActor
enum LaunchHooks {
    private static var used: Set<String> = []

    /// Whether `argument` was passed and hasn't fired yet. Firing uses it up.
    static func take(_ argument: String) -> Bool {
        ProcessInfo.processInfo.arguments.contains(argument) && used.insert(argument).inserted
    }

    /// The value after `argument` (`-password pickleball`), the first time it's asked for.
    static func takeValue(after argument: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: argument), arguments.indices.contains(index + 1),
              used.insert(argument).inserted else { return nil }
        return arguments[index + 1]
    }

    /// For hooks that hold for a whole screen (`-scrollToBottom`): whether `argument` was passed and
    /// `screen` hasn't been shown with it before. `finish(_:on:)` ends it when the screen goes.
    static func holds(_ argument: String, on screen: String) -> Bool {
        ProcessInfo.processInfo.arguments.contains(argument) && !used.contains("\(argument) \(screen)")
    }

    static func finish(_ argument: String, on screen: String) {
        used.insert("\(argument) \(screen)")
    }
}
#endif
