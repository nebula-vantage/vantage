import SwiftUI
import VantageKit

/// One analyzed game, as the web's Overview: the video with overlays, then the game's stats
/// (`stats.json`), where the ball landed, its rallies and what the estimates can't say. An
/// iPhone analysis always shows clip stats. Marking the court adds event counts, projected
/// speed and player positions measured on this iPhone from the saved detections.
/// Without a run it shows the sample game (`SampleGame`): its stats, and no video, then the upload
/// tile, so someone who has looked around can go on to their own game.
struct GameDetailView: View {
    let run: AnalysisRun?
    let store: RunStore
    /// Opens the import from Photos, as the upload tile on Games does: the sample game ends with it.
    var analyzeVideo: (() -> Void)?
    /// An import is already running; the tile waits for it, as on Games.
    var importing = false

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var markingCourt = false
    @State private var seek: VideoSeek?
    /// Once the title above the video has scrolled under the toolbar, the toolbar shows it, so
    /// the stats further down still say which game they're for.
    @State private var headerHeight: CGFloat = 0
    @State private var titleInToolbar = false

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
                        clipSection(stats)
                    }
                    if let run, store.measuring.contains(run.id) {
                        measuring
                    } else if let stats {
                        let watch: ((Double) -> Void)? = run == nil ? nil : { time in
                            seek = VideoSeek(time: time)
                            withAnimation { scroller.scrollTo(Self.videoID, anchor: .top) }
                        }
                        gameSection(stats)
                        LandingSpotsCard(bounces: stats.inOutCalls, watch: watch)
                        if let positions = run.map({ store.positions(for: $0) }) ?? CourtPositions.sample {
                            PositionsCard(positions: positions)
                        }
                        RalliesCard(rallies: stats.rallies, watch: watch)
                        estimates(stats, coverage: run?.ballTrackedFraction(with: stats) ?? stats.quality.ballDetectionCoverage)
                    } else {
                        markCourtCard
                    }
                    if run == nil, let analyzeVideo {
                        UploadTile(action: analyzeVideo)
                            .disabled(importing)
                    }
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                headerHeight > 0 && geometry.contentOffset.y + geometry.contentInsets.top > headerHeight
            } action: { _, hidden in
                withAnimation(.easeOut(duration: 0.2)) { titleInToolbar = hidden }
            }
        }
        .background(Theme.Colors.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { UsageReporter.shared.track(run == nil ? "sample_game_opened" : "game_opened") }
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

    /// Available for every analyzed clip, including saved games without marked corners.
    private func clipSection(_ stats: GameStats?) -> some View {
        let tracked = stats?.quality.observedFrames ?? run?.trackedBallFrames
        let scanned = stats?.video.frameCount ?? run?.frames
        let coverage = stats?.quality.ballDetectionCoverage ?? run?.trackedBallFraction
        let duration = run?.durationSeconds ?? stats?.video.durationS
        var tiles = [
            StatTile(label: "Video length", value: duration.map(Format.clipDuration) ?? Format.missing),
            StatTile(label: "Frames analyzed", value: Format.count(run?.frames ?? scanned)),
            StatTile(label: "Ball tracked", value: Format.percent(coverage),
                     caption: tracked.map { "\(Format.count($0)) of \(Format.count(scanned)) frames" }
                         ?? "Not saved for this clip"),
        ]
        if let run {
            tiles.append(StatTile(label: "Ball candidates", value: Format.count(run.ballFrames),
                                  caption: "Frames with a possible ball"))
        }
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Clip stats").monoLabel()
            grid(tiles, columns: 2)
        }
    }

    /// Counts report what Vantage found, even at zero. Averages still require usable observations.
    private func gameSection(_ stats: GameStats) -> some View {
        let hasRallies = stats.rallyCount > 0
        let hasSpeed = stats.avgBallSpeedKmh != nil
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Court stats · both sides").monoLabel()
            if stats.quality.status != .heuristic {
                StatusNote(stats.quality.status.note, warning: true)
            }
            grid([
                StatTile(label: "Rallies detected", value: Format.count(stats.rallyCount),
                         caption: "Based on tracked net crossings"),
                StatTile(label: "Net crossings detected", value: Format.count(stats.shotCount),
                         caption: "From the tracked ball path"),
                StatTile(label: "Bounces detected", value: Format.count(stats.bounceCandidateCount),
                         caption: "From the tracked ball path"),
                StatTile(label: "Projected speed", value: Format.speed(stats.avgBallSpeedKmh),
                         unit: hasSpeed ? Format.kmh : nil,
                         caption: hasSpeed ? "Court-plane estimate" : "Needs consecutive ball observations"),
                StatTile(label: "Avg rally", value: Format.decimal(stats.averageShotsPerRally),
                         unit: hasRallies ? "shots" : nil, caption: hasRallies ? nil : "No rallies detected"),
                StatTile(label: "Longest rally", value: Format.count(hasRallies ? stats.longestRally : nil),
                         unit: hasRallies ? "shots" : nil, caption: hasRallies ? nil : "No rallies detected"),
            ], columns: 2)
        }
    }

    /// What marking the court adds, before it's marked.
    private var markCourtCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                MiniCourt(states: [.active, .pending, .pending, .pending])
                    .frame(width: 72, height: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Mark the court to measure this game")
                        .font(Theme.Fonts.headline)
                        .foregroundStyle(Theme.Colors.ink)
                    Text("Touch its four outer corners on a frame of the video. This iPhone then measures rallies, "
                         + "net crossings, ball speed and where the ball landed, and stops boxing spectators.")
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

    /// Tiles in rows of `columns` sharing a height; one per row at accessibility text sizes.
    private func grid(_ tiles: [StatTile], columns: Int) -> some View {
        let perRow = typeSize.isAccessibilitySize ? 1 : columns
        let rows: [[StatTile]] = stride(from: 0, to: tiles.count, by: perRow).map { start in
            Array(tiles[start..<min(start + perRow, tiles.count)])
        }
        return Grid(horizontalSpacing: Theme.Spacing.m, verticalSpacing: Theme.Spacing.m) {
            ForEach(rows.indices, id: \.self) { row in
                GridRow {
                    ForEach(rows[row].indices, id: \.self) { column in rows[row][column] }
                }
            }
        }
    }
}
