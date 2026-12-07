import PhotosUI
import SwiftUI
import VantageKit

/// Screens pushed from the games list.
enum GameRoute: Hashable {
    case detail(AnalysisRun)
    case debugPlayback(AnalysisRun)
    /// The synthetic sample game (`SampleGame`), offered once: in the empty library, else beside
    /// the game count, as on the web.
    case sample
    /// A game's 3D replay; nil for the sample game's.
    case replay(AnalysisRun?)
}

/// Home screen: upload a video to analyze, follow its progress, and open analyzed games. Your
/// initials in the header open Account.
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
    @State private var renaming: AnalysisRun?
    @State private var newName = ""
    @State private var showingAccount = false
    @State private var showingCamera = false
    @State private var cameraTake: CameraTake?
    /// Court marking for the video being imported, offered as soon as it's in its folder.
    @State private var courtRequest: CourtRequest?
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
                    // It ends on the upload tile, the next step after looking around.
                    GameDetailView(run: nil, store: store, analyzeVideo: { choosingSource = true },
                                   importing: importer.isRunning)
                case .debugPlayback(let run):
                    PlayerView(run: run, videoURL: store.videoURL(for: run),
                               detectionsURL: store.detectionsURL(for: run), stats: store.stats(for: run))
                case .replay(let run):
                    ReplayView(run: run, store: store)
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
            .confirmationDialog("Delete this game?", isPresented: isDeleting, titleVisibility: .visible,
                                presenting: deleting) { run in
                Button("Delete", role: .destructive) { Task { await store.delete(run) } }
            } message: { _ in
                Text("The video and its analysis are removed from this iPhone.")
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
                }
            }, content: {
                CameraView { take in
                    cameraTake = take
                    showingCamera = false
                }
            })
            .fullScreenCover(item: $courtRequest) { request in
                CourtMarkingView(video: request.video, onSkip: {}, onSave: { court in
                    Task { await store.saveCourt(court, for: request.id) }
                })
                .interactiveDismissDisabled()
            }
            .onChange(of: importer.pending?.video) { _, video in
                guard let video, let id = importer.pending?.id,
                      RunStore.loadCourt(in: store.folder(for: id)) == nil else { return }
                courtRequest = CourtRequest(id: id, video: video)
            }
            .onChange(of: importer.pending?.id) { _, id in
                // The import stopped (cancelled or failed) before the corners were saved.
                if id == nil, let request = courtRequest, !store.runs.contains(where: { $0.id == request.id }) {
                    courtRequest = nil
                }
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
        // `-openLatestRun` (debug playback), `-openSampleGame`, `-openSampleReplay` or
        // `-openLatestReplay` (3D replay) or `-openAccount` (Account sheet). On the stack, not
        // the list, so they don't run again every time the user comes back to the list, and once
        // per launch, so signing out and back in doesn't either.
        .task {
            if LaunchHooks.take("-openAccount") { showingAccount = true }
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
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                header
                captureActions
                Button("Help & privacy", systemImage: "info.circle") { showingHelp = true }
                    .font(Theme.Fonts.footnote)
                games
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.l)
        }
        #if DEBUG
        .debugScrollAnchor("games")
        #endif
    }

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

    private var isDeleting: Binding<Bool> {
        Binding { deleting != nil } set: { if !$0 { deleting = nil } }
    }

    private var isDiscarding: Binding<Bool> {
        Binding { discarding != nil } set: { if !$0 { discarding = nil } }
    }

    private var isRenaming: Binding<Bool> {
        Binding { renaming != nil } set: { if !$0 { renaming = nil } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            HStack(spacing: Theme.Spacing.m) {
                Wordmark()
                Spacer()
                Button { showingAccount = true } label: {
                    // Trailing in its touch area, so it lines up with the cards below.
                    InitialsAvatar(initials: accounts.profile?.initials ?? "?")
                        .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch, alignment: .trailing)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Account")
                .accessibilityValue(accounts.profile?.name ?? "")
            }
            // Past this size the wordmark and the avatar no longer fit side by side.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Your library").monoLabel()
                Text("Games")
                    .font(Theme.Fonts.pageTitle)
                    .tracking(Theme.Fonts.pageTitleTracking)
                    .foregroundStyle(Theme.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Your game. A clearer picture. A next step.")
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
        }
    }

    private var captureActions: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Button {
                showingCamera = true
            } label: {
                Label("Record a match", systemImage: "video")
                    .font(Theme.Fonts.headline)
                    .frame(maxWidth: .infinity, minHeight: Theme.Size.primaryButton, alignment: .leading)
            }
            .buttonStyle(.card)
            UploadTile { choosingSource = true }
        }
        .disabled(importer.isRunning)
    }

    /// Lazy, so a game card (and its cover) is only built as it scrolls into view.
    @ViewBuilder private var gamesHeadingTools: some View {
        if !store.runs.isEmpty {
            NavigationLink(value: GameRoute.sample) {
                Text(SampleGame.title)
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .frame(minHeight: Theme.Size.minTouch)
            }
        }
        Text(Format.count(store.runs.count, "game", "games")).monoLabel()
    }

    private var games: some View {
        LazyVStack(alignment: .leading, spacing: Theme.Spacing.m) {
            SpreadRow(alignment: .firstTextBaseline) {
                Text("Your games")
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
            } trailing: {
                // Side by side when they fit; stacked at the largest text sizes, where "Sample game"
                // would otherwise wrap around the count ("Sample 6 GAMES game").
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) { gamesHeadingTools }
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) { gamesHeadingTools }
                }
            }
            if let notice = importer.notice {
                NoticeCard(message: notice) { importer.notice = nil }
            }
            if let notice = store.notice {
                NoticeCard(message: notice) { store.notice = nil }
            }
            if let pending = importer.pending {
                PendingGameRow(pending: pending, pause: importer.pause, cancel: importer.cancel)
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
                            video: store.videoURL(for: run))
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
        }
    }
}

/// No games yet: a small court, shooting tips and a quiet link to the sample game.
private struct EmptyGames: View {
    private static let tips = [
        (step: "01", title: "Steady behind the baseline", detail: "Fence mount or tripod at chest height or higher."),
        (step: "02", title: "All four outer corners in view", detail: "Use 0.5× or 1× wide so the full court stays visible."),
        (step: "03", title: "Matches, drills, or club replays", detail: "1080p at 60 fps — or any saved court-camera clip."),
    ]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        VStack(spacing: Theme.Spacing.l) {
            VStack(spacing: Theme.Spacing.l) {
                CourtDiagram(court: .pickleball)
                    .frame(width: Theme.Size.emptyCourt)
                    .accessibilityHidden(true)
                VStack(spacing: Theme.Spacing.s) {
                    Text("Your next game starts here.")
                        .font(Theme.Fonts.heading)
                        .tracking(Theme.Fonts.headingTracking)
                        .foregroundStyle(Theme.Colors.ink)
                    Text("Your videos and their analysis stay together in this library.")
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                }
                .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
            // Above the tips: below them it was off the first screen, so someone with no clip at
            // hand never saw there's a sample game.
            NavigationLink(value: GameRoute.sample) {
                Text("Just looking around? \(Text("Explore the sample game").underline()).")
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(minHeight: Theme.Size.minTouch)
            }
            .accessibilityLabel("Explore the sample game")
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    ForEach(Self.tips, id: \.step) { tip in
                        HStack(alignment: .top, spacing: Theme.Spacing.m) {
                            Text(tip.step)
                                .monoLabel()
                                .frame(width: 24, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tip.title)
                                    .font(Theme.Fonts.headline)
                                    .foregroundStyle(Theme.Colors.ink)
                                Text(tip.detail)
                                    .font(Theme.Fonts.footnote)
                                    .foregroundStyle(Theme.Colors.inkSecondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.xl)
        .frame(maxWidth: .infinity)
        .background(Theme.Colors.surfaceFaint, in: shape)
        .overlay {
            shape.strokeBorder(Theme.Colors.hairline,
                               style: StrokeStyle(lineWidth: Theme.Size.hairline, dash: [Theme.Size.dash]))
        }
    }
}

/// The video currently being analyzed. Not tappable: there's nothing to open until it finishes.
private struct PendingGameRow: View {
    let pending: RunImporter.Pending
    let pause: () -> Void
    let cancel: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Pickleball · Analyzing").monoLabel()
                Text(pending.sourceName.map { GameName.make(fileName: $0, analyzedAt: .now, recordedAt: pending.recordedAt) }
                     ?? "Video from Photos")
                    .font(Theme.Fonts.title)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            }
            AnalysisProgressView(fraction: pending.progress, startedAt: pending.analysisStartedAt,
                                 startProgress: pending.progressAtStart)
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                Text("Keep Vantage open; analysis pauses in the background.")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                Spacer()
                Button("Cancel", action: cancel)
                    .font(Theme.Fonts.headline)
                    .foregroundStyle(Theme.Colors.accent)
                    .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
            }
            if pending.video != nil { Button("Pause and keep video", action: pause) }
        }
        .foregroundStyle(Theme.Colors.ink)
        .card()
    }
}

/// Why the last import failed or was cancelled.
private struct NoticeCard: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.m) {
            Text(message)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.ink)
            Spacer()
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .font(Theme.Fonts.headline)
                .foregroundStyle(Theme.Colors.inkSecondary)
                .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
                .contentShape(.rect)
                .buttonStyle(.plain)
        }
        .card()
    }
}

/// The video to mark the court on while it's analyzed.
private struct CourtRequest: Identifiable {
    let id: UUID
    let video: URL
}
