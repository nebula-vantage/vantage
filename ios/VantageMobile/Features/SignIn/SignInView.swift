import SwiftUI
import VantageKit

/// An account exists and you're signed out: sign in with the account's email filled in.
struct SignInView: View {
    let accounts: AccountStore
    /// The games on this iPhone, which Forgot password can delete with the account.
    let store: RunStore
    let importer: RunImporter

    private enum Field: Hashable { case email, password }
    /// What to scroll into view after a failed attempt: the email field with its message, or the
    /// banner above the fields.
    private enum Anchor: Hashable { case banner, email }

    @State private var email: String
    @State private var password = ""
    @State private var emailError: String?
    @State private var formError: String?
    @State private var busy = false
    /// Counts finished attempts. `busy` alone can't say when one ends: while locked out it fails
    /// before the busy state is ever drawn, so it never visibly changes.
    @State private var attempts = 0
    @State private var confirmingReset = false
    /// The second confirmation, for deleting the games along with the account.
    @State private var confirmingDeleteGames = false
    /// The games are being deleted: nothing else on the screen until the account is reset.
    @State private var resetting = false
    /// How many games "Reset and delete games…" would delete, counted when Forgot password opens:
    /// every game folder on this iPhone, readable or not, and an import still under way.
    @State private var gamesToDelete = 0
    @FocusState private var focus: Field?
    /// Scrolled to the top, so its message stays above the keyboard, as on Create account.
    @State private var reveal: Anchor?

    init(accounts: AccountStore, store: RunStore, importer: RunImporter) {
        self.accounts = accounts
        self.store = store
        self.importer = importer
        var email = accounts.profile?.email ?? ""
        #if DEBUG
        // UI check hook: `-email <value>` starts with another email, so `-email alex@ -password
        // pickleball -submitForm` shows the email error.
        if let value = LaunchHooks.takeValue(after: "-email") { email = value }
        #endif
        _email = State(initialValue: email)
    }

    private var canSubmit: Bool {
        !busy && !email.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
    }

    var body: some View {
        AuthScreen {
            ScrollViewReader { proxy in
                form
                    .onChange(of: reveal) { _, anchor in
                        guard let anchor else { return }
                        reveal = nil
                        // On the next turn, once the keyboard has made room to scroll that far.
                        // A little down from the top, not under the status bar (this screen has no bar).
                        Task { withAnimation { proxy.scrollTo(anchor, anchor: UnitPoint(x: 0.5, y: 0.3)) } }
                    }
            }
        }
        .onChange(of: email) { formError = nil; emailError = nil }
        .onChange(of: password) { formError = nil }
        // As on the web, a failed sign-in puts the keyboard back in Password so you can try again:
        // once the fields are enabled again, as a disabled field can't take focus. The banner
        // saying why scrolls into view above it.
        .onChange(of: attempts) {
            guard formError != nil else { return }
            focus = .password
            reveal = .banner
        }
        #if DEBUG
        .task { submitForUICheck() }
        #endif
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            FormHeader(eyebrow: "Welcome back", title: "Sign in to Vantage",
                       message: accounts.profile.map { "Pick up where you left off, \($0.firstName)." }
                           ?? "Pick up where you left off.")
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                if let formError { FormErrorBanner(formError).id(Anchor.banner) }
                FormField("Email", error: emailError, focus: $focus, equals: .email) {
                    TextField("Email", text: $email, prompt: .prompt("you@example.com"))
                        .accessibilityLabel("Email")
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focus, equals: .email)
                        .onSubmit { focus = .password }
                }
                .id(Anchor.email)
                FormField("Password", error: nil, focus: $focus, equals: .password) {
                    PasswordField(label: "Password", text: $password, contentType: .password,
                                  focus: $focus, field: .password)
                        .submitLabel(.go)
                        .onSubmit(submit)
                } accessory: {
                    Button("Forgot password?", action: openReset)
                        .buttonStyle(.text)
                        // A local account can't be recovered, so this resets it and keeps the games,
                        // unless, on a shared iPhone, they're deleted too, after a second confirmation.
                        .confirmationDialog("Reset your account?", isPresented: $confirmingReset,
                                            titleVisibility: .visible) {
                            Button("Reset account", role: .destructive, action: resetAccount)
                            if gamesToDelete > 0 {
                                Button("Reset and delete games…", role: .destructive) { confirmingDeleteGames = true }
                            }
                        } message: {
                            Text(gamesToDelete == 0 ? Self.resetMessage : Self.resetMessage + " " + Self.sharedMessage)
                        }
                        .alert("Delete \(Format.count(gamesToDelete, "game", "games")) too?",
                               isPresented: $confirmingDeleteGames) {
                            Button("Delete games and reset", role: .destructive, action: resetAndDeleteGames)
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("Their videos and analyses are removed from this iPhone with the account. "
                                 + (importer.isRunning ? "The analysis still running stops. " : "")
                                 + "This can't be undone.")
                        }
                }
            }
            .disabled(busy || resetting)
            Button(busy ? "Signing in…" : "Sign in", action: submit)
                .buttonStyle(.primary)
                .disabled(!canSubmit || resetting)
        }
    }

    private func submit() {
        guard canSubmit else { return }
        formError = nil
        // As on the web, a malformed email is sent nowhere, so it can't count as a wrong attempt.
        if let message = FormFeedback.error({ try AccountValidation.email(email) }) {
            emailError = message
            focus = .email
            reveal = .email
            FormFeedback.announce(message)
            return
        }
        focus = nil
        busy = true
        Task {
            defer {
                busy = false
                attempts += 1
            }
            do {
                try await accounts.signIn(email: email, password: password)
            } catch {
                formError = error.localizedDescription
                FormFeedback.announce(formError)
            }
        }
    }

    /// Opens Reset your account?, counting first what deleting the games would remove.
    private func openReset() {
        UsageReporter.shared.track("forgot_password_opened")
        gamesToDelete = store.gameCount(includingImport: importer.pending?.id)
        confirmingReset = true
    }

    private static let resetMessage = "This removes the account from this iPhone so you can create a new one. "
        + "Your games stay on this iPhone."
    private static let sharedMessage = "On a shared iPhone, you can delete them too."

    private func resetAccount() {
        do {
            try accounts.resetAccount()
        } catch {
            showFormError(error.localizedDescription)
        }
    }

    /// For a shared iPhone: resets the account first, so a reset that fails deletes nothing and says
    /// so here. Then, with Create account showing, stops any import and deletes every game; one that
    /// can't be deleted is said on Create account and on Games, where a game still listed can be
    /// deleted by itself (one left half-deleted, without its run.json, goes at the next launch).
    private func resetAndDeleteGames() {
        resetting = true
        Task {
            defer { resetting = false }
            do {
                try accounts.resetAccount()
            } catch {
                showFormError(error.localizedDescription)
                return
            }
            await importer.stop()
            if await !store.deleteAll() {
                accounts.resetNotice = Self.gamesLeftMessage
                store.notice = Self.gamesLeftMessage
            }
        }
    }

    static let gamesLeftMessage = "Your games couldn't all be deleted. Delete any left on Games: touch and hold a game."

    private func showFormError(_ message: String) {
        formError = message
        reveal = .banner
        FormFeedback.announce(formError)
    }

    #if DEBUG
    /// UI check hooks: `-password <value>` fills in the password and `-submitForm` signs in on
    /// launch, so `-seedSignedOut -password wrong-password -submitForm` shows the error state.
    /// `-forgotPassword` opens the reset confirmation. Each fires once per launch.
    private func submitForUICheck() {
        if let value = LaunchHooks.takeValue(after: "-password") { password = value }
        if LaunchHooks.take("-submitForm") { submit() }
        if LaunchHooks.take("-forgotPassword") { openReset() }
    }
    #endif
}
