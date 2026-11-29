import SwiftUI
import VantageKit

/// One analyzed game: the video with overlays, then its stats. Stats come from `stats.json`;
/// until the engine writes it, the screen shows what this iPhone measured (the ball-tracked
/// share) and says where rallies, speeds and bounces come from, rather than tiles of "—".
/// Without a run it shows the sample game (`SampleGame`): its stats, and no video.
struct GameDetailView: View {
    let run: AnalysisRun?
    let store: RunStore

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stats = run.map { store.stats(for: $0) } ?? SampleGame.stats
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                header
                if let run {
                    GameVideoCard(run: run, videoURL: store.videoURL(for: run),
                                  detectionsURL: store.detectionsURL(for: run),
                                  trackedFraction: run.ballTrackedFraction(with: stats))
                } else {
                    SampleVideoCard(stats: stats)
                }
                if let stats {
                    matchSection(stats)
                    bouncesSection(stats)
                    notes(stats.quality.warnings)
                } else {
                    measuredOnPhone
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(Theme.Colors.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .modifier(GameMenu(run: run, store: store))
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

    /// An analysis made on this iPhone finds the players and the ball (the video card shows its
    /// length and the share of frames with the ball tracked), not rallies, speeds or bounces:
    /// those need the court mapped, which the desktop app's analysis does. Per-player stats, and
    /// the You/Opponent switch in `PlayerToggle`, wait on telling players apart.
    private var measuredOnPhone: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Match stats").monoLabel()
            Text("Rallies, shots, ball speed and in/out calls aren't measured on iPhone yet. The desktop "
                 + "app measures them from the same video.")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }

    private func matchSection(_ stats: GameStats?) -> some View {
        let measured = stats?.measured
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Match · both players").monoLabel()
            grid([
                StatTile(label: "Rallies", value: Format.count(measured?.rallyCount)),
                StatTile(label: "Avg rally", value: Format.decimal(measured?.averageShotsPerRally), unit: "shots"),
                StatTile(label: "Longest", value: Format.count(measured?.longestRally), unit: "shots"),
                StatTile(label: "Shots", value: Format.count(measured?.shotCount)),
                StatTile(label: "Avg speed", value: Format.speed(stats?.avgBallSpeedKmh), unit: Format.kmh),
                StatTile(label: "Tracked",
                         value: Format.percent(run?.ballTrackedFraction(with: stats) ?? stats?.quality.ballDetectionCoverage),
                         unit: "of frames"),
            ], columns: 3)
        }
    }

    private func bouncesSection(_ stats: GameStats?) -> some View {
        let measured = stats?.measured
        let bounces: [Bounce] = stats?.inOutCalls ?? []
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Bounces").monoLabel()
            grid([
                StatTile(label: "In", value: Format.count(measured?.inCount)),
                StatTile(label: "Out", value: Format.count(measured?.outCount)),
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
    private func notes(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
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
