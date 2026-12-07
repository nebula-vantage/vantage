import PhotosUI
import SwiftUI
import VantageKit

/// Screens pushed from the games list.
enum GameRoute: Hashable {
    case detail(AnalysisRun)
    case debugPlayback(AnalysisRun)
    /// The synthetic sample game (`SampleGame`), offered once: a button in the empty library, else
    /// a link under your games.
    case sample
    /// A game's 3D replay (nil for the sample game's), from a moment when one was picked.
    case replay(AnalysisRun?, at: Double? = nil)
}

/// Home screen: record a match or import a video from the capture card at the top, follow its
/// analysis, and open analyzed games. Help & privacy and your initials (Account) sit in the header.
struct GamesListView: View {
    let store: RunStore
    let importer: RunImporter
    let accounts: AccountStore

    @State private var path: [GameRoute] = []
    @State private var picking = false
    @State private var choosingSource = false
    @State private var pickingFile = false
    @AppStorage(OnboardingPreference.completedKey) private var completedOnboarding = false
    @State private var replayingOnboarding = false
    @State private var showingHelp = false
    @State private var creatingAccount = false
    @State private var createAfterDismissal = false
    @State private var picked: PhotosPickerItem?
    @State private var deleting: AnalysisRun?
    @State private var discarding: AnalysisJob?
    /// A resumed analysis whose Cancel would delete the video Vantage kept for it: asks first, as
    /// the unfinished card's Discard does.
    @State private var cancellingResumed: AnalysisJob?
    @State private var renaming: AnalysisRun?
    @State private var newName = ""
    @State private var showingAccount = false
    @State private var showingCamera = false
    @State private var cameraTake: CameraTake?
    /// Court marking for the video being imported, offered as soon as it's in its folder.
    @State private var courtRequest: CourtRequest?
    /// Imports whose court marking was skipped since launch: resuming one doesn't ask again (its game
    /// screen offers Mark the court).
    @State private var skippedCourts: Set<UUID> = []
    /// Sign out ends the session on disk from the Account sheet, then waits for the sheet to close
    /// before the app returns to Sign in.
    @State private var signingOut = false

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                if replayingOnboarding || (!completedOnboarding && accounts.status == .noAccount) {
                    OnboardingView(importAvailable: !importer.isRunning, onFinish: finishOnboarding)
                } else {
                    library
                }
            }
            .background(Theme.Colors.background)
            .navigationTitle("Games")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: GameRoute.self) { route in
                switch route {
                case .detail(let run):
                    GameDetailView(run: run, store: store)
                case .sample:
                    // It ends on Games' capture card, the next step after looking around.
                    // With no video, its rallies and moments play in the 3D replay.
                    GameDetailView(run: nil, store: store, analyzeVideo: { choosingSource = true },
                                   recordMatch: { showingCamera = true }, importing: importer.isRunning,
                                   openReplay: { time in path.append(.replay(nil, at: time)) })
                case .debugPlayback(let run):
                    PlayerView(run: run, videoURL: store.videoURL(for: run),
                               detectionsURL: store.detectionsURL(for: run), stats: store.stats(for: run))
                case .replay(let run, let time):
                    ReplayView(run: run, store: store, startAt: time)
                }
            }
            // `.current` hands over the video as stored, skipping a slow transcode.
            .photosPicker(isPresented: $picking, selection: $picked, matching: .videos,
                          preferredItemEncoding: .current)
            .confirmationDialog("Choose a video", isPresented: $choosingSource, titleVisibility: .visible) {
                Button("Photo Library") { picking = true }
                Button("Files") { pickingFile = true }
            }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.movie, .video]) { result in
                switch result {
                case .success(let url):
                    importer.startFile(url)
                    path.removeAll()
                case .failure:
                    importer.notice = "This video couldn't be opened from Files."
                }
            }
            .sheet(isPresented: $showingHelp) {
                BetaGuideView {
                    replayingOnboarding = true
                    showingHelp = false
                }
            }
            .onChange(of: picking) { _, open in
                if open { UsageReporter.shared.track("import_opened") }
            }
            .onChange(of: picked) { _, item in
                guard let item else { return }
                importer.start(item)
                picked = nil
                // Picked from the sample game: back to Games, where the import shows its progress.
                path.removeAll()
            }
            .modifier(DeleteGameConfirmation(run: $deleting, store: store))
            .confirmationDialog("Discard unfinished analysis?", isPresented: isCancellingResumed,
                                presenting: cancellingResumed) { _ in
                Button("Discard saved video", role: .destructive) { importer.cancel() }
                Button("Keep analyzing", role: .cancel) {}
            } message: { _ in
                Text("This removes Vantage’s copy of the clip. Keep another copy if it is important.")
            }
            .confirmationDialog("Discard unfinished analysis?", isPresented: isDiscarding, presenting: discarding) { job in
                Button("Discard saved video", role: .destructive) { store.discard(job.id) }
            } message: { _ in
                Text("This removes Vantage’s copy of the clip. Keep another copy if it is important.")
            }
            .alert("Rename game", isPresented: isRenaming, presenting: renaming) { run in
                TextField("Game name", text: $newName)
                Button("Save") {
                    do { try store.rename(run, to: newName) } catch { store.notice = "The game couldn't be renamed. Try again." }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Leave it empty to go back to the automatic name.")
            }
            .fullScreenCover(isPresented: $showingCamera, onDismiss: {
                if let take = cameraTake {
                    importer.start(take)
                    cameraTake = nil
                    // Recorded from the sample game: back to Games, where the import shows its progress.
                    path.removeAll()
                }
            }, content: {
                CameraView { take in
                    cameraTake = take
                    showingCamera = false
                }
            })
            .fullScreenCover(item: $courtRequest) { request in
                CourtMarkingView(video: request.video, onSkip: { skippedCourts.insert(request.id) }, onSave: { court in
                    Task { await store.saveCourt(court, for: request.id) }
                })
                .interactiveDismissDisabled()
            }
            .onChange(of: importer.pending?.video) { _, video in
                guard let video, let id = importer.pending?.id, !skippedCourts.contains(id),
                      RunStore.loadCourt(in: store.folder(for: id)) == nil else { return }
                Task {
                    // A short clip is copied before the Photos or Files picker has finished closing,
                    // and a cover opened during that closing gets no safe area: Skip lands under the
                    // clock, where it can't be tapped. Wait for the picker to go first.
                    await PresentationState.waitUntilNothingIsPresented()
                    guard importer.pending?.id == id else { return }
                    courtRequest = CourtRequest(id: id, video: video)
                }
            }
            .onChange(of: importer.pending?.id) { _, id in
                // The import stopped (cancelled or failed) before the corners were saved.
                if id == nil, let request = courtRequest, !store.runs.contains(where: { $0.id == request.id }) {
                    courtRequest = nil
                }
                // It finished or stopped while Cancel's question was open: nothing is left to discard.
                if id != cancellingResumed?.id { cancellingResumed = nil }
            }
            .sheet(isPresented: $showingAccount, onDismiss: accountSheetDismissed) {
                if accounts.status == .signedIn {
                    AccountView(accounts: accounts) {
                        signingOut = true
                        showingAccount = false
                    }
                } else {
                    GuestAccountView {
                        createAfterDismissal = true
                        showingAccount = false
                    }
                }
            }
            .fullScreenCover(isPresented: $creatingAccount) {
                CreateAccountView(accounts: accounts, close: { creatingAccount = false })
            }
            .onChange(of: accounts.status) { _, status in
                if status == .signedIn { creatingAccount = false }
            }
        }
        #if DEBUG
        // UI check hooks: `simctl launch <device> <bundle> -openLatestGame` (game screen),
        // `-openLatestRun` (debug playback), `-openSample` or `-openSampleGame` (the sample game),
        // `-openSampleReplay` or `-openLatestReplay` (3D replay) or `-openAccount` (Account sheet).
        // On the stack, not the list, so they don't run again every time the user comes back to the
        // list, and once per launch, so signing out and back in doesn't either.
        .task {
            if LaunchHooks.take("-openAccount") { showingAccount = true }
            if LaunchHooks.take("-openSample") { path = [.sample] }
            if LaunchHooks.take("-openSampleGame") { path = [.sample] }
            if LaunchHooks.holds("-replayDemo", on: "games") {
                // The demo tour: the sample game, then its 3D replay a moment later.
                LaunchHooks.finish("-replayDemo", on: "games")
                path = [.sample]
                try? await Task.sleep(for: .seconds(2.5))
                path.append(.replay(nil))
            }
            if LaunchHooks.take("-openSampleReplay") { path = [.sample, .replay(nil)] }
            guard let run = store.runs.first else { return }
            if LaunchHooks.take("-openLatestGame") { path = [.detail(run)] }
            if LaunchHooks.take("-openLatestRun") { path = [.debugPlayback(run)] }
            if LaunchHooks.take("-openLatestReplay") { path = [.detail(run), .replay(run)] }
        }
        #endif
    }

    private func finishOnboarding(_ action: OnboardingAction) {
        completedOnboarding = true
        replayingOnboarding = false
        switch action {
        case .skip: break
        case .importVideo: choosingSource = !importer.isRunning
        case .sample: path.append(.sample)
        }
    }

    private var library: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    header
                    CaptureCard(record: { showingCamera = true }, importVideo: { choosingSource = true },
                                busy: importer.isRunning)
                    games
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.top, Theme.Spacing.s)
                .padding(.bottom, Theme.Spacing.xl)
            }
            #if DEBUG
            .debugScrollAnchor("games")
            #endif
            // A new or resumed analysis shows its progress. In landscape (where a match was just
            // recorded) the capture card fills the screen and the analyzing card started below the
            // fold; scrolling only as far as it takes leaves portrait, where it's in view, as it was.
            .onChange(of: importer.pending?.id) { _, id in
                guard id != nil else { return }
                withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(Self.analyzingCard) }
            }
        }
    }

    /// The analyzing card's scroll ID.
    private static let analyzingCard = "analyzing"

    private func accountSheetDismissed() {
        if createAfterDismissal {
            createAfterDismissal = false
            creatingAccount = accounts.status == .noAccount
        }
        // The session already ended on disk when Sign out was tapped.
        guard signingOut else { return }
        signingOut = false
        accounts.signOut()
    }

    private var isDiscarding: Binding<Bool> {
        Binding { discarding != nil } set: { if !$0 { discarding = nil } }
    }

    private var isCancellingResumed: Binding<Bool> {
        Binding { cancellingResumed != nil } set: { if !$0 { cancellingResumed = nil } }
    }

    private var isRenaming: Binding<Bool> {
        Binding { renaming != nil } set: { if !$0 { renaming = nil } }
    }

    /// The wordmark, then Help and your account as two round buttons. No page title or tagline:
    /// the capture card says what to do, and "Your games" names the list.
    private var header: some View {
        HStack(spacing: Theme.Spacing.s) {
            Wordmark()
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HeaderIconButton(title: "Help & privacy", systemImage: "questionmark") { showingHelp = true }
            Button { showingAccount = true } label: {
                InitialsAvatar(initials: accounts.profile?.initials)
                    .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Account")
            .accessibilityValue(accounts.profile?.name ?? "Guest")
        }
        // Past this size the wordmark and the two buttons no longer fit side by side.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    /// Lazy, so a game card (and its cover) is only built as it scrolls into view. The sample game
    /// is in the empty library, or under your own games once there are some.
    private var games: some View {
        LazyVStack(alignment: .leading, spacing: Theme.Spacing.m) {
            SpreadRow(alignment: .firstTextBaseline) {
                Text("Your games")
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
            } trailing: {
                if !store.runs.isEmpty {
                    Text(Format.count(store.runs.count, "game", "games")).monoLabel()
                }
            }
            if let notice = importer.notice {
                NoticeCard(message: notice) { importer.notice = nil }
            }
            if let notice = store.notice {
                NoticeCard(message: notice) { store.notice = nil }
            }
            if let pending = importer.pending {
                PendingGameRow(pending: pending, pause: importer.pause) {
                    // A new import's original is still in Photos, Files or Recordings. A resumed
                    // one's may not be ("Your video was kept."), so Cancel asks before deleting it.
                    if let job = store.unfinished.first(where: { $0.id == pending.id }) {
                        cancellingResumed = job
                    } else {
                        importer.cancel()
                    }
                }
                    .id(Self.analyzingCard)
            }
            ForEach(store.unfinished) { job in
                if importer.pending?.id != job.id {
                    UnfinishedGameRow(job: job, resume: { importer.resume(job) },
                                      restart: { importer.resume(job, restart: true) },
                                      discard: { discarding = job })
                        .disabled(importer.isRunning)
                }
            }
            if store.runs.isEmpty && importer.pending == nil && store.unfinished.isEmpty {
                EmptyGames()
            }
            ForEach(store.runs) { run in
                NavigationLink(value: GameRoute.detail(run)) {
                    GameRow(run: run, stats: store.stats(for: run), thumbnail: store.thumbnailURL(for: run),
                            video: store.videoURL(for: run), courtMarked: store.court(for: run) != nil,
                            measuring: store.measuring.contains(run.id))
                }
                .buttonStyle(.card(padded: false))
                .contextMenu {
                    #if DEBUG
                    Button("Debug playback", systemImage: "ladybug") { path.append(.debugPlayback(run)) }
                    #endif
                    Button("Rename", systemImage: "pencil") {
                        newName = run.title
                        renaming = run
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = run }
                }
            }
            if !store.runs.isEmpty {
                NavigationLink(value: GameRoute.sample) {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text("Explore the sample game")
                        Image(systemName: "arrow.right").accessibilityHidden(true)
                    }
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .frame(maxWidth: .infinity, minHeight: Theme.Size.minTouch)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The video to mark the court on while it's analyzed.
private struct CourtRequest: Identifiable {
    let id: UUID
    let video: URL
}

/// Whether the app's root screen still has something presented over it, such as a picker that's
/// closing.
@MainActor
enum PresentationState {
    /// Returns once nothing is presented over the root screen, or after two seconds.
    static func waitUntilNothingIsPresented() async {
        let deadline = ContinuousClock.now + .seconds(2)
        while isPresenting, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private static var isPresenting: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
            .contains { $0.presentedViewController != nil }
    }
}
