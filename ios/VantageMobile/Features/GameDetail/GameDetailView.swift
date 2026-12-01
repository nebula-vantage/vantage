import SwiftUI
import VantageKit

/// One analyzed game, as the web's Overview: the video with overlays, then the game's stats
/// (`stats.json`), where the ball landed, its rallies and what the estimates can't say. An
/// iPhone analysis gets its stats once the court's corners are marked (`CourtMarkingView`, when
/// the video is imported or later from here): they're measured on this iPhone from the saved
/// detections. Until then the screen says what marking the court adds, rather than tiles of "—".
/// Without a run it shows the sample game (`SampleGame`): its stats, and no video, then the upload
/// tile, so someone who has looked around can go on to their own game.
struct GameDetailView: View {
    let run: AnalysisRun?
    let store: RunStore
    /// Opens the import from Photos, as the upload tile on Games does: the sample game ends with it.
    var analyzeVideo: (() -> Void)? = nil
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
        let stats = run.map { store.stats(for: $0) } ?? SampleGame.stats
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
                    if let run, store.measuring.contains(run.id) {
                        measuring
                    } else if let stats {
                        let watch: ((Double) -> Void)? = run == nil ? nil : { time in
                            seek = VideoSeek(time: time)
                            withAnimation { scroller.scrollTo(Self.videoID, anchor: .top) }
                        }
                        gameSection(stats)
                        LandingSpotsCard(bounces: stats.measured?.inOutCalls ?? [], watch: watch)
                        if let positions = run.map({ store.positions(for: $0) }) ?? CourtPositions.sample {
                            PositionsCard(positions: positions)
                        }
                        RalliesCard(rallies: stats.measured?.rallies ?? [], measured: stats.measured != nil,
                                    watch: watch)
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
        .sheet(isPresented: $markingCourt) {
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

    /// The web's four game tiles, with its captions, then the rally lengths.
    private func gameSection(_ stats: GameStats) -> some View {
        let measured = stats.measured
        let limited = stats.quality.status == .limitedEvidence
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Game · both sides").monoLabel()
            grid([
                countTile("Estimated rallies", measured?.rallyCount, caption: "Grouped by ball loss or inactivity",
                          limited: limited),
                countTile("Net crossings", measured?.shotCount, caption: "Supported projected crossings",
                          limited: limited),
                StatTile(label: "Ball observed",
                         value: Format.percent(run?.ballTrackedFraction(with: stats) ?? stats.quality.ballDetectionCoverage),
                         caption: "Share of frames with ball evidence"),
                StatTile(label: "Projected speed", value: Format.speed(measured?.avgBallSpeedKmh), unit: Format.kmh,
                         caption: "Court-plane estimate"),
            ], columns: 2)
            grid([
                StatTile(label: "Avg rally", value: Format.decimal(measured?.averageShotsPerRally), unit: "shots"),
                countTile("Longest rally", measured?.longestRally, unit: "shots", limited: limited),
            ], columns: 2)
            if measured == nil {
                // Every tile reads "—": say why where it's seen, not only under About these estimates.
                Text(stats.quality.status.note)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// A count's tile. With limited evidence (the ball seen in under 30% of frames) a count of zero
    /// would only mean the ball was missed, so it reads "—" with why in place of its caption, as on
    /// the web, and so does a count there's no evidence for at all (nil); a count above zero shows.
    private func countTile(_ label: String, _ count: Int?, caption: String? = nil, unit: String? = nil,
                           limited: Bool) -> StatTile {
        guard let count, !(limited && count == 0) else {
            return StatTile(label: label, value: Format.missing, unit: unit, caption: "Too little ball tracking to count")
        }
        return StatTile(label: label, value: Format.count(count), unit: unit, caption: caption)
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
