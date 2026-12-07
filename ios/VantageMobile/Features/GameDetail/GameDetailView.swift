import SwiftUI
import VantageKit

/// One analyzed game: the video with overlays, the 3D replay's card once the court is marked, then
/// Overview or Coaching, as the web's tabs.
/// Overview shows what it measured, summary first (`stats.json`), where the ball landed, where
/// players stood, its rallies, and, folded away, the clip's own numbers and what the estimates
/// can't say. Until the court is marked, Overview starts with the next step (Mark the court),
/// then the clip stats an iPhone analysis always has. Marking the court adds event counts,
/// projected speed and player positions measured on this iPhone from the saved detections.
/// Coaching (`CoachingView`) reviews those measurements, on this iPhone, as the web's local coach.
/// Without a run it shows the sample game (`SampleGame`): its stats, and no video, then Games'
/// capture card, so someone who has looked around can go on to their own game.
struct GameDetailView: View {
    let run: AnalysisRun?
    let store: RunStore
    /// Opens the import from Photos or Files, as Games' capture card does: the sample game ends
    /// with that card.
    var analyzeVideo: (() -> Void)?
    /// Opens the camera, as the capture card's Record a match does on Games.
    var recordMatch: (() -> Void)?
    /// An import is already running; the card waits for it, as on Games.
    var importing = false
    /// Opens the 3D replay at a moment: how the sample game, which has no video, plays a rally, a
    /// landing spot or a coaching moment.
    var openReplay: ((Double) -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var markingCourt = false
    @State private var seek: VideoSeek?
    /// Once the title above the video has scrolled under the toolbar, the toolbar shows it, so
    /// the stats further down still say which game they're for.
    @State private var headerHeight: CGFloat = 0
    @State private var titleInToolbar = false
    @State private var section = GameSection.overview
    /// Where the Overview · Coaching switch ends, in the scrolled content, and whether it has
    /// scrolled away under the toolbar: then a compact copy floats at the bottom, so switching
    /// doesn't mean scrolling back up past the video.
    @State private var sectionSwitchBottom: CGFloat = 0
    @State private var sectionSwitchAway = false
    /// As Safari's toolbar: the floating switch steps aside while you scroll down to read (so it
    /// doesn't cover what you're reading, such as a landing spot's details) and comes back when you
    /// scroll up, which is when you'd switch, or reach the end.
    @State private var readingDown = false
    @State private var scrollDirection = ScrollDirection(offset: 0, down: false)
    /// The coaching focus and conversation, kept while switching between Overview and Coaching.
    @State private var conversation = CoachConversation()

    var body: some View {
        let stats = if let run { store.stats(for: run) } else { SampleGame.stats }
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    header
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                    if let run {
                        GameVideoCard(run: run, videoURL: store.videoURL(for: run),
                                      detectionsURL: store.detectionsURL(for: run),
                                      playbackURL: store.playbackURL(for: run),
                                      trackedFraction: run.ballTrackedFraction(with: stats),
                                      court: store.court(for: run), seek: seek)
                            .id(Self.videoID)
                    } else {
                        SampleVideoCard(stats: stats)
                    }
                    // The 3D replay needs the court the stats were measured on.
                    if stats != nil, run.map({ store.court(for: $0) != nil && !store.measuring.contains($0.id) }) ?? true {
                        ReplayCard(run: run)
                    }
                    if run != nil || stats != nil {
                        SegmentedControl(title: "Game", options: GameSection.allCases, selection: $section) { $0.title }
                            .id(Self.sectionID)
                            .onGeometryChange(for: CGFloat.self) {
                                $0.frame(in: .named(Self.contentSpace)).maxY
                            } action: { sectionSwitchBottom = $0 }
                    }
                    let watch: ((Double) -> Void)? = run == nil ? openReplay : { time in
                        seek = VideoSeek(time: time)
                        withAnimation { scroller.scrollTo(Self.videoID, anchor: .top) }
                    }
                    switch section {
                    case .overview:
                        overview(stats, watch: watch)
                    case .coaching:
                        coaching(stats, watch: watch) { anchor in
                            withAnimation { scroller.scrollTo(anchor, anchor: anchor == CoachingAnchor.chatEnd ? .bottom : .top) }
                        }
                    }
                    if run == nil, let analyzeVideo, let recordMatch {
                        CaptureCard(record: recordMatch, importVideo: analyzeVideo, busy: importing)
                    }
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.bottom, Theme.Spacing.xl)
                .coordinateSpace(.named(Self.contentSpace))
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                headerHeight > 0 && geometry.contentOffset.y + geometry.contentInsets.top > headerHeight
            } action: { _, hidden in
                withAnimation(.easeOut(duration: 0.2)) { titleInToolbar = hidden }
            }
            .onScrollGeometryChange(for: ScrollPosition.self) { geometry in
                ScrollPosition(offset: geometry.contentOffset.y,
                               atEnd: geometry.contentOffset.y + geometry.containerSize.height
                                   >= geometry.contentSize.height + geometry.contentInsets.bottom - 8)
            } action: { old, new in
                let reading = scrollDirection.update(from: old.offset, to: new.offset) && !new.atEnd
                if reading != readingDown { withAnimation(.snappy(duration: 0.25)) { readingDown = reading } }
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                sectionSwitchBottom > 0 && geometry.contentOffset.y + geometry.contentInsets.top > sectionSwitchBottom
            } action: { _, away in
                withAnimation(.snappy(duration: 0.25)) { sectionSwitchAway = away }
            }
            .safeAreaInset(edge: .bottom) {
                if sectionSwitchAway, run != nil || stats != nil {
                    // Stepping aside fades it rather than removing it, so the scroll's bottom inset
                    // doesn't change under the reader (which would move the end of the page).
                    FloatingSectionSwitch(selection: section) { picked in
                        section = picked
                        // Back to the top of the section just chosen, its own switch in view.
                        withAnimation { scroller.scrollTo(Self.sectionID, anchor: .top) }
                    }
                    .opacity(readingDown ? 0 : 1)
                    .offset(y: readingDown ? Theme.Spacing.xl : 0)
                    .allowsHitTesting(!readingDown)
                    .accessibilityHidden(readingDown)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .background(Theme.Colors.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { UsageReporter.shared.track(run == nil ? "sample_game_opened" : "game_opened") }
        .onChange(of: section) { _, section in
            if section == .coaching { UsageReporter.shared.track("coaching_opened") }
        }
        // The big title above the video stands in for the bar's own until it scrolls away.
        .toolbar(removing: titleInToolbar ? nil : .title)
        .modifier(GameMenu(run: run, store: store, markCourt: run == nil ? nil : { markingCourt = true }))
        .fullScreenCover(isPresented: $markingCourt) {
            if let run {
                CourtMarkingView(video: store.videoURL(for: run), initial: store.court(for: run)) { court in
                    Task { await store.saveCourt(court, for: run.id) }
                }
            }
        }
        #if DEBUG
        // UI check hook: `-openCoaching` opens the first game screen shown on Coaching.
        .task { if LaunchHooks.take("-openCoaching") { section = .coaching } }
        .toolbar {
            // Developer tool: debug builds only, for games with a video.
            if let run {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: GameRoute.debugPlayback(run)) {
                        Label("Debug playback", systemImage: "ladybug")
                    }
                }
            }
        }
        #endif
    }

    private static let videoID = "video"
    private static let sectionID = "section"
    private static let contentSpace = "game-content"

    /// Overview: the game's measurements, summary first, once the court is marked; until then, the
    /// next step and the clip stats.
    @ViewBuilder
    private func overview(_ stats: GameStats?, watch: ((Double) -> Void)?) -> some View {
        if let run, store.measuring.contains(run.id) {
            measuring
            clipStatsCard(stats)
        } else if let stats {
            GameSummaryCard(stats: stats)
            LandingSpotsCard(bounces: stats.inOutCalls, watch: watch)
            if let positions = run.map({ store.positions(for: $0) }) ?? CourtPositions.sample {
                PositionsCard(positions: positions)
            }
            RalliesCard(rallies: stats.rallies, watch: watch)
            estimates(stats, coverage: run?.ballTrackedFraction(with: stats) ?? stats.quality.ballDetectionCoverage)
        } else if run != nil {
            // What marking gets you, the coach and the 3D replay included: both wait for it.
            markCourtCard(title: "Mark the court to measure this game",
                          detail: "Touch its four outer corners on a frame of the video. This iPhone then measures rallies, "
                              + "ball speed and where the ball landed, builds the game's 3D replay and coaching, and "
                              + "stops boxing spectators.")
            clipStatsCard(nil)
        }
    }

    /// Coaching: the coach's review of the game's measurements, which need the court marked.
    @ViewBuilder
    private func coaching(_ stats: GameStats?, watch: ((Double) -> Void)?, reveal: @escaping (String) -> Void) -> some View {
        if let run, store.measuring.contains(run.id) {
            measuring
        } else if let stats {
            CoachingView(stats: stats, synthetic: run == nil, game: run?.id.uuidString ?? "sample",
                         conversation: conversation, watch: watch, reveal: reveal)
            estimates(stats, coverage: run?.ballTrackedFraction(with: stats) ?? stats.quality.ballDetectionCoverage)
        } else if run != nil {
            markCourtCard(title: "Mark the court for coaching",
                          detail: "The coach works from this game's rallies and landing spots. Touch the court's four "
                              + "outer corners on a frame of the video, and this iPhone measures them.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(run.map { "Pickleball · \(Format.analyzedDate($0.createdAt))" } ?? SampleGame.eyebrow).monoLabel()
            Text(title)
                .font(Theme.Fonts.display)
                .foregroundStyle(Theme.Colors.ink)
                // Three lines, except at accessibility sizes, where that cuts a long name off mid-word.
                .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// The name as the library has it now, so a rename from the More menu shows at once.
    private var title: String { run.map { store.latest($0).title } ?? SampleGame.title }

    /// The clip's own numbers, which every analyzed clip has, court or not: its length, the frames
    /// analyzed, how much of it the ball was tracked in and the frames with a possible ball.
    private func clipRows(_ stats: GameStats?) -> StatRows {
        let tracked = stats?.quality.observedFrames ?? run?.trackedBallFrames
        let scanned = stats?.video.frameCount ?? run?.frames
        let coverage = stats?.quality.ballDetectionCoverage ?? run?.trackedBallFraction
        let duration = run?.durationSeconds ?? stats?.video.durationS
        var rows = [
            StatRow(label: "Video length", value: duration.map(Format.clipDuration) ?? Format.missing),
            StatRow(label: "Frames analyzed", value: Format.count(run?.frames ?? scanned)),
            StatRow(label: "Ball tracked", value: Format.percent(coverage),
                    caption: tracked.map { "\(Format.count($0)) of \(Format.count(scanned)) frames" }
                        ?? "Not saved for this clip"),
        ]
        if let run {
            rows.append(StatRow(label: "Ball candidates", value: Format.count(run.ballFrames),
                                caption: "Frames with a possible ball"))
        }
        return StatRows(rows: rows)
    }

    /// Clip stats on their own, while there's nothing measured on the court yet.
    private func clipStatsCard(_ stats: GameStats?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Clip stats").monoLabel()
                .accessibilityAddTraits(.isHeader)
            clipRows(stats)
        }
        .card()
    }

    /// What marking the court adds, before it's marked.
    private func markCourtCard(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                MiniCourt(states: [.active, .pending, .pending, .pending])
                    .frame(width: 72, height: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Next step").monoLabel(Theme.Colors.positive)
                    Text(title)
                        .font(Theme.Fonts.headline)
                        .foregroundStyle(Theme.Colors.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(detail)
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button("Mark the court") { markingCourt = true }
                .buttonStyle(PrimaryButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var measuring: some View {
        HStack(spacing: Theme.Spacing.m) {
            ProgressView()
            Text("Measuring rallies, shots and landing spots on this iPhone…")
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.Colors.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }

    /// The analysis's caveats, folded away as the web's "About these estimates": how much evidence
    /// there was and what that means, what ball coverage says, the warnings, and what the analysis
    /// never claims.
    private func estimates(_ stats: GameStats, coverage: Double?) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Clip stats").monoLabel()
                    .padding(.top, Theme.Spacing.s)
                clipRows(stats)
                    .padding(.bottom, Theme.Spacing.s)
                Text(stats.quality.status.note)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(Format.percent(coverage)) of video frames have an observed ball. Coverage describes "
                     + "visibility, not the accuracy of a shot or bounce call.")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(stats.quality.warnings, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                        Circle().fill(Theme.Colors.inkSecondary).frame(width: 4, height: 4)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                        Text(line)
                            .font(Theme.Fonts.callout)
                            .foregroundStyle(Theme.Colors.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("Estimates across both sides. The analysis doesn't identify anyone, diagnose technique, "
                     + "or establish official points and errors.")
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Theme.Spacing.xs)
            }
            .padding(.top, Theme.Spacing.s)
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("About these estimates")
                    .font(Theme.Fonts.headline)
                    .foregroundStyle(Theme.Colors.ink)
                Text(stats.quality.status.label)
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
        }
        .tint(Theme.Colors.inkSecondary)
        .card()
    }
}

/// The game screen's two views, as the web's Overview and Coaching tabs (the web's 3D replay tab is
/// the replay card above them on iPhone).
/// Where a game's scroll is, for the floating switch: how far down, and whether it's at the end.
private struct ScrollPosition: Equatable {
    var offset: CGFloat
    var atEnd: Bool
}

/// Which way a scroll is going, decided once it has gone `threshold` points the same way, so a
/// jitter or a bounce doesn't flip it.
struct ScrollDirection {
    /// Where the current movement started.
    var anchor: CGFloat
    var down: Bool
    static let threshold: CGFloat = 24

    init(offset: CGFloat, down: Bool) {
        anchor = offset
        self.down = down
    }

    /// Moves from `old` to `new` and returns whether the scroll is heading down.
    mutating func update(from old: CGFloat, to new: CGFloat) -> Bool {
        // Turning around starts measuring again from where it turned.
        if old != anchor, (new > old) != (old > anchor) { anchor = old }
        if abs(new - anchor) >= Self.threshold {
            down = new > anchor
            anchor = new
        }
        return down
    }
}

/// The Overview · Coaching switch's compact copy, floating in glass at the bottom of a game once
/// the switch itself has scrolled away: the chosen section in ink, as the app's primary button.
/// Like a tab bar it stops growing at the largest standard text size, so it never breaks a word or
/// covers the screen, and at accessibility sizes a long press shows its labels enlarged (the Large
/// Content Viewer), as a tab bar's do.
private struct FloatingSectionSwitch: View {
    let selection: GameSection
    let pick: (GameSection) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.xxs) {
            ForEach(GameSection.allCases, id: \.self) { option in
                let selected = option == selection
                Button { pick(option) } label: {
                    Text(option.title)
                        .font(Theme.Fonts.button)
                        .lineLimit(1)
                        .foregroundStyle(selected ? Theme.Colors.surface : Theme.Colors.ink)
                        .padding(.horizontal, Theme.Spacing.l)
                        .frame(minHeight: Theme.Size.minTouch)
                        .background { if selected { Capsule().fill(Theme.Colors.ink) } }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityShowsLargeContentViewer {
                    Text(option.title)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(Theme.Spacing.xs)
        .glass(in: .capsule, interactive: true, fallback: Theme.Colors.surface, fallbackStroke: Theme.Colors.hairline)
        .padding(.bottom, Theme.Spacing.s)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityRepresentation {
            Picker("Game", selection: Binding(get: { selection }, set: pick)) {
                ForEach(GameSection.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}

enum GameSection: CaseIterable {
    case overview, coaching

    var title: String {
        switch self {
        case .overview: "Overview"
        case .coaching: "Coaching"
        }
    }
}
