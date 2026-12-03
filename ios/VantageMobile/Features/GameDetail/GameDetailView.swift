import SwiftUI
import VantageKit

/// One analyzed game: the video with overlays, then its stats. Stats come from `stats.json`;
/// until the engine writes it they read "—", except the ball-tracked share the analyzer measures.
struct GameDetailView: View {
    let run: AnalysisRun
    let store: RunStore

    @State private var showingCalibration = false
    @State private var sharing: GameShareView.Tab?
    @State private var side = PlayerSide.you
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stats = store.stats(for: run)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                header
                trackingFeedback
                Button("Share game", systemImage: "square.and.arrow.up") { sharing = .video }
                    .buttonStyle(.borderedProminent)
                GameVideoCard(run: run, videoURL: store.videoURL(for: run), detectionsURL: store.detectionsURL(for: run),
                              trackedFraction: run.ballTrackedFraction(with: stats))
                calibrationSection(stats)
                playerSection
                matchSection(stats)
                bouncesSection(stats)
                notes(stats)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(Theme.Colors.background)
        .navigationTitle(run.sourceName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .sheet(isPresented: $showingCalibration) { CourtCalibrationView(run: run, store: store) }
        .sheet(isPresented: Binding(get: { sharing != nil }, set: { if !$0 { sharing = nil } })) {
            GameShareView(run: run, stats: store.stats(for: run), video: store.videoURL(for: run),
                          detections: store.detectionsURL(for: run), initialTab: sharing ?? .video)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: GameRoute.review(run)) {
                    Label("Review tracking", systemImage: "play.rectangle")
                }
            }
        }
        #if DEBUG
        .task {
            if LaunchHooks.take("-openShareStats") { sharing = .stats }
            if LaunchHooks.take("-openShareVideo") { sharing = .video }
        }
        .toolbar {
            // Developer tool: debug builds only.
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: GameRoute.debugPlayback(run)) {
                    Label("Debug playback", systemImage: "ladybug")
                }
            }
        }
        #endif
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Pickleball · \(Format.analyzedDate(run.createdAt))").monoLabel()
            Text(run.sourceName)
                .font(Theme.Fonts.display)
                .foregroundStyle(Theme.Colors.ink)
                .lineLimit(3)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var trackingFeedback: some View {
        let feedback = AnalysisFeedback(frames: run.frames, trackedFrames: run.trackedBallFrames ?? -1)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Clip feedback").monoLabel()
            Text(feedback.headline).font(Theme.Fonts.headline)
            Text(feedback.advice).font(Theme.Fonts.callout).foregroundStyle(Theme.Colors.inkSecondary)
            Text("Tracking coverage includes pauses between rallies. It is not detection accuracy or a measure of playing ability. Vantage does not count paddle contacts or provide per-player coaching.")
                .font(Theme.Fonts.footnote).foregroundStyle(Theme.Colors.inkTertiary)
            NavigationLink("Review video & overlays", value: GameRoute.review(run))
                .font(Theme.Fonts.callout)
        }.card()
    }

    private func calibrationSection(_ stats: GameStats?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(stats == nil ? "Add match stats" : "Estimated match stats").font(Theme.Fonts.callout)
            Text(stats == nil
                 ? "Mark the four court corners to calculate stats on this iPhone. Saved detections are reused; the video won't be reprocessed."
                 : "Recalculate from saved detections if you need to adjust the court corners.")
                .font(Theme.Fonts.callout).foregroundStyle(Theme.Colors.inkSecondary)
            Button(stats == nil ? "Mark court & calculate stats" : "Adjust court & recalculate") { showingCalibration = true }
                .buttonStyle(.bordered).tint(Theme.Colors.accent)
        }
    }

    /// Per-player stats need player identification, which the analyzer doesn't do yet, so both
    /// sides read "—" for now.
    private var playerSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            PlayerToggle(selection: $side)
            grid([
                StatTile(label: "Shots", value: Format.missing),
                StatTile(label: "Avg speed", value: Format.missing, unit: Format.kmh),
                StatTile(label: "Distance", value: Format.missing, unit: Format.metres),
            ], columns: 3)
            Text("Per-player stats need the app to tell players apart, which isn't available yet.")
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.Colors.inkTertiary)
        }
    }

    private func matchSection(_ stats: GameStats?) -> some View {
        let measured = stats?.measured
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack {
                Text("Match · estimated").monoLabel()
                Spacer()
                Button("Share stats", systemImage: "photo") { sharing = .stats }
                    .font(Theme.Fonts.callout)
            }
            grid([
                StatTile(label: "Rallies", value: Format.count(measured?.rallyCount)),
                StatTile(label: "Avg rally", value: Format.decimal(measured?.averageShotsPerRally), unit: "shots"),
                StatTile(label: "Longest", value: Format.count(measured?.longestRally), unit: "shots"),
                StatTile(label: "Shots", value: Format.count(measured?.shotCount)),
                StatTile(label: "Avg speed", value: Format.speed(stats?.avgBallSpeedKmh), unit: Format.kmh),
                StatTile(label: "Tracked", value: Format.percent(run.ballTrackedFraction(with: stats)),
                         unit: "of frames"),
            ], columns: 3)
        }
    }

    private func bouncesSection(_ stats: GameStats?) -> some View {
        let measured = stats?.measured
        let bounces: [Bounce] = stats?.inOutCalls ?? []
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Estimated bounce candidates").monoLabel()
            grid([
                StatTile(label: "In", value: Format.count(bounces.isEmpty ? nil : measured?.inCount)),
                StatTile(label: "Out", value: Format.count(bounces.isEmpty ? nil : measured?.outCount)),
            ], columns: 2)
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                CourtDiagram(court: .pickleball) { geometry in
                    ForEach(Array(bounces.enumerated()), id: \.offset) { _, bounce in
                        LandingDot(call: bounce.call, uncertain: bounce.nearBoundary)
                            .position(geometry.point(bounce.court))
                    }
                }
                .frame(maxWidth: Theme.Size.courtMaxWidth)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Landing spots")
                .accessibilityValue(measured.map { "\($0.inCount) in, \($0.outCount) out" } ?? "Not measured")
                HStack(spacing: Theme.Spacing.l) {
                    legendItem("In") { LandingDot(call: .inBounds, uncertain: false) }
                    legendItem("Out") { LandingDot(call: .out, uncertain: false) }
                    legendItem("Close call") { LandingDot(call: .inBounds, uncertain: true) }
                }
                .accessibilityHidden(true)
            }
            .card()
        }
    }

    @ViewBuilder
    private func notes(_ stats: GameStats?) -> some View {
        let lines: [String] = stats?.quality.warnings
            ?? ["Mark the court to calculate estimated rally, speed and bounce stats on this iPhone."]
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkTertiary)
            }
        }
    }

    private func legendItem(_ title: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            mark()
            Text(title).font(Theme.Fonts.callout).foregroundStyle(Theme.Colors.inkSecondary)
        }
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

/// A bounce on the court diagram: filled when in, a ring when out, half-filled when it's a close
/// call either way.
private struct LandingDot: View {
    let call: Bounce.Call
    let uncertain: Bool

    private var fill: Color {
        if uncertain { return Theme.Colors.accentMuted }
        return call == .inBounds ? Theme.Colors.accent : Theme.Colors.surface
    }

    var body: some View {
        Circle()
            .fill(fill)
            .stroke(Theme.Colors.accent, lineWidth: Theme.Size.markStroke)
            .frame(width: Theme.Size.landingDot, height: Theme.Size.landingDot)
    }
}

#Preview {
    HStack(spacing: Theme.Spacing.l) {
        LandingDot(call: .inBounds, uncertain: false)
        LandingDot(call: .out, uncertain: false)
        LandingDot(call: .inBounds, uncertain: true)
        LandingDot(call: .out, uncertain: true)
    }
    .padding(Theme.Spacing.l)
    .background(Theme.Colors.courtSurface)
}
