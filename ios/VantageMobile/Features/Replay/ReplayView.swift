import SwiftUI
import VantageKit

/// A game's estimated 3D replay, as the web's: the court from any angle with the players where
/// they stood and the ball's flight between them, played, paused, scrubbed and slowed down, rally
/// by rally and shot by shot. The sample game's is generated play that follows its rallies; a
/// game of your own is rebuilt on this iPhone from its saved analysis and the court you marked.
/// Nothing leaves the phone.
struct ReplayView: View {
    /// Nil for the sample game.
    let run: AnalysisRun?
    let store: RunStore
    /// Where to open, in seconds of the game, such as a rally picked on the game screen; nil for
    /// the first action.
    var startAt: Double?

    @State private var state: LoadState = .loading

    enum LoadState {
        case loading
        case ready(ReplaySession)
        case unavailable(String)
    }

    var body: some View {
        Group {
            switch state {
            case .loading:
                VStack(spacing: Theme.Spacing.m) {
                    ProgressView()
                    Text("Building the replay on this iPhone…")
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .combine)
            case .ready(let session):
                ReplayScreen(session: session)
            case .unavailable(let message):
                unavailable(message)
            }
        }
        .background(Theme.Colors.background)
        .navigationTitle("3D replay")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onAppear { UsageReporter.shared.track("replay_opened", props: ["game": run == nil ? "sample" : "own"]) }
    }

    private func unavailable(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            MiniCourt(states: [.active, .pending, .pending, .pending])
                .frame(width: 72, height: 44)
                .accessibilityHidden(true)
            Text("This game can't be replayed in 3D")
                .font(Theme.Fonts.headline)
                .foregroundStyle(Theme.Colors.ink)
            Text(message)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.Colors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .padding(Theme.Spacing.l)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func load() async {
        guard case .loading = state else { return }
        let built: Result<MatchReplay, ReplayUnavailable>
        if let run {
            built = await Self.build(run: run, store: store)
        } else if let stats = SampleGame.stats {
            built = .success(await Self.offMain { SampleReplay.make(stats: stats) })
        } else {
            built = .failure(ReplayUnavailable("The sample game couldn't be read."))
        }
        // Left before it was ready: the screen is gone, so is the replay.
        guard !Task.isCancelled else { return }
        switch built {
        case .success(let replay):
            let timeline = await Self.offMain { ReplayTimeline(replay) }
            guard !Task.isCancelled else { return }
            state = .ready(ReplaySession(timeline: timeline, startAt: startAt))
        case .failure(let reason):
            state = .unavailable(reason.message)
        }
    }

    /// A game of your own, rebuilt from its saved analysis (`ReplayBuilder`), off the main thread.
    private static func build(run: AnalysisRun, store: RunStore) async -> Result<MatchReplay, ReplayUnavailable> {
        guard let court = store.court(for: run) else {
            return .failure(ReplayUnavailable("Mark the court's four corners on the game screen first: the replay "
                                              + "places the camera, players and ball from them."))
        }
        guard let stats = store.stats(for: run) else {
            return .failure(ReplayUnavailable("Vantage is still measuring this game. Try again in a moment."))
        }
        let detections = store.detectionsURL(for: run), saved = store.playbackURL(for: run)
        return await offMain {
            do {
                // Neither the saved track nor the detections it's made from: nothing to rebuild.
                if !FileManager.default.fileExists(atPath: saved.path(percentEncoded: false)),
                   !FileManager.default.fileExists(atPath: detections.path(percentEncoded: false)) {
                    return .failure(.noTrackingData)
                }
                let timeline = try PlaybackTrack.timeline(detections: detections, saved: saved)
                try Task.checkCancellation()
                return .success(try ReplayBuilder.build(timeline: timeline, calibration: court, stats: stats))
            } catch let reason as ReplayUnavailable {
                return .failure(reason)
            } catch {
                return .failure(.unreadableFiles)
            }
        }
    }

    /// Runs `work` off the main thread, and cancels it when the screen's task is cancelled, as when
    /// someone leaves before a long game's replay is built: otherwise each visit starts another
    /// build that runs to the end for a screen that's gone.
    private static func offMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        let task = Task.detached(priority: .userInitiated, operation: work)
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }
}

/// One replay on screen: its timeline, clock and 3D stage, made once when it's built.
@MainActor
final class ReplaySession {
    let timeline: ReplayTimeline
    let player: ReplayPlayer
    let stage: ReplayStage

    init(timeline: ReplayTimeline, startAt: Double? = nil) {
        self.timeline = timeline
        player = ReplayPlayer(timeline: timeline, startAt: startAt)
        stage = ReplayStage(timeline: timeline)
        player.stage = stage
    }
}

/// The replay itself: the stage on top, then where the rally is, the scrubber, play and the views.
/// Held sideways, the controls move beside the stage.
private struct ReplayScreen: View {
    let session: ReplaySession

    @State private var selection: ReplayView3D? = .angled
    @State private var showsBallPath = true
    @State private var showsPlayers = true
    @State private var showingAbout = false
    #if DEBUG
    @State private var tour: Task<Void, Never>?
    #endif
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let sideways = verticalSizeClass == .compact
        let layout = sideways ? AnyLayout(HStackLayout(spacing: Theme.Spacing.l))
            : AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
        layout {
            stage
            VStack(spacing: Theme.Spacing.xs) {
                ShotStrip(player: session.player)
                ReplayScrubber(player: session.player)
                ReplayTransport(player: session.player)
                    .padding(.bottom, Theme.Spacing.xs)
                ReplayViewPicker(selection: selection, choose: choose)
            }
            .frame(maxWidth: sideways ? 340 : .infinity)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.xs)
        .padding(.bottom, Theme.Spacing.s)
        .toolbar { options }
        .sheet(isPresented: $showingAbout) { ReplayAboutSheet(replay: session.timeline.replay) }
        .onChange(of: showsBallPath) { _, shown in
            session.stage.showsBallPath = shown
            session.player.redraw()
        }
        .onChange(of: showsPlayers) { _, shown in
            session.stage.showsPlayers = shown
            session.player.redraw()
        }
        .onAppear {
            session.player.start()
            #if DEBUG
            applyLaunchHooks()
            #endif
        }
        .onDisappear {
            session.player.stop()
            #if DEBUG
            tour?.cancel()
            #endif
        }
    }

    private var stage: some View {
        ReplaySceneView(stage: session.stage, start: selection ?? .angled) {
            selection = nil
            session.stage.freeOrbit()
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            session.stage.resize(aspect: size.width / max(size.height, 1))
        }
        .clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.hairline, lineWidth: Theme.Size.hairline)
        }
        .overlay(alignment: .topLeading) { ReplayCaption(player: session.player).padding(Theme.Spacing.m) }
        .overlay(alignment: .topTrailing) {
            VideoBadge(text: session.timeline.replay.synthetic ? "Synthetic sample" : "Estimated 3D")
                .padding(Theme.Spacing.m)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .frame(minHeight: 260, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("3D replay of the court")
        .accessibilityHint("Drag to turn the court, pinch to zoom")
    }

    private var options: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Toggle(isOn: $showsBallPath) { Label("Ball path", systemImage: "scribble") }
                Toggle(isOn: $showsPlayers) { Label("Players", systemImage: "figure.pickleball") }
                Divider()
                Button("About this replay", systemImage: "info.circle") { showingAbout = true }
            } label: {
                Label("Replay options", systemImage: "ellipsis")
            }
        }
    }

    private func choose(_ view: ReplayView3D) {
        if view != selection { UsageReporter.shared.track("replay_view_changed", props: ["view": view.rawValue]) }
        selection = view
        session.stage.go(to: view, animated: !reduceMotion)
    }

    #if DEBUG
    /// Screenshot and recording hooks (ios/README.md): `-replayView overhead`, `-replaySeek 44.5`,
    /// `-replaySpeed 0.5`, `-replayPlay`, and `-replayDemo` for the scripted tour.
    private func applyLaunchHooks() {
        if let name = LaunchHooks.takeValue(after: "-replayView"), let view = ReplayView3D(rawValue: name) {
            selection = view
            session.stage.go(to: view, animated: false)
        }
        if let value = LaunchHooks.takeValue(after: "-replaySeek"), let time = Double(value) {
            session.player.seek(to: time)
        }
        if let value = LaunchHooks.takeValue(after: "-replaySpeed"), let speed = Double(value) {
            session.player.setSpeed(speed)
        }
        if LaunchHooks.take("-replayPlay") { session.player.togglePlay() }
        if LaunchHooks.holds("-replayDemo", on: "replay") {
            LaunchHooks.finish("-replayDemo", on: "replay")
            tour = Task {
                await ReplayDemoTour.run(session: session, choose: choose) { degrees in
                    selection = nil
                    session.stage.turn(by: degrees, duration: 4.5)
                }
            }
        }
    }
    #endif
}

/// What just happened, over the stage ("Bounce · In", "Over the net"), as the web's caption.
private struct ReplayCaption: View {
    let player: ReplayPlayer

    var body: some View {
        let timeline = player.timeline
        let caption = timeline.caption(at: player.time, ballShown: timeline.ball(at: player.time) != nil,
                                       playing: player.playing)
        ZStack(alignment: .topLeading) {
            if let caption {
                VideoBadge(text: caption)
                    .transition(.opacity)
                    .id(caption)
            }
        }
        .animation(.easeOut(duration: 0.2), value: caption)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityHidden(true)
    }
}
