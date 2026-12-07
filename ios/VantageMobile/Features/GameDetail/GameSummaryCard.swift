import SwiftUI
import VantageKit

/// The game's numbers at a glance, first after the video: the rallies, the longest rally and the
/// ball's projected speed large, then net crossings, bounces and the average rally as rows. Counts
/// report what Vantage found, even at zero; averages still need usable observations. A game with
/// little ball evidence says so above the numbers.
struct GameSummaryCard: View {
    let stats: GameStats

    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Highlight: Identifiable {
        let label: String
        let value: String
        var unit: String?
        var caption: String?
        var id: String { label }
    }

    var body: some View {
        let hasRallies = stats.rallyCount > 0
        // The trained model can find a rally by sound with no crossing of the net tracked in it:
        // its length in shots is unknown, not zero.
        let hasShots = hasRallies && stats.longestRally > 0
        let noShots = hasRallies ? "No shots tracked" : "No rallies detected"
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            SpreadRow(alignment: .firstTextBaseline) {
                Text("Game summary")
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
            } trailing: {
                Text("Both sides").monoLabel()
            }
            if let note = Self.note(for: stats) {
                StatusNote(note, warning: true)
            }
            highlights(hasShots: hasShots, noShots: noShots)
            StatRows(rows: [
                StatRow(label: "Net crossings detected", value: Format.count(stats.shotCount),
                        caption: "From the tracked ball path"),
                StatRow(label: "Bounces detected", value: Format.count(stats.bounceCandidateCount),
                        caption: "From the tracked ball path"),
                StatRow(label: "Average rally", value: Format.decimal(hasShots ? stats.averageShotsPerRally : nil),
                        unit: hasShots ? "shots" : nil, caption: hasShots ? nil : noShots),
            ])
            .padding(.top, Theme.Spacing.xs)
            .overlay(alignment: .top) {
                Rectangle().fill(Theme.Colors.hairline).frame(height: Theme.Size.hairline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    static let noRalliesNote = "No rallies found. Vantage finds them from the ball's path and the sound of paddle "
        + "hits, so a short clip, a video without sound or court corners off the lines can leave this at zero. To "
        + "check the corners, tap More (•••), then Adjust the court."

    /// The note above the numbers, if any: how far to trust them when the ball evidence is thin, or,
    /// when the ball was tracked well enough yet no rally counted, why that can happen and what to
    /// try, rather than leaving a first game at a bare zero.
    static func note(for stats: GameStats) -> String? {
        if stats.quality.status != .heuristic { return stats.quality.status.note }
        return stats.rallyCount == 0 ? noRalliesNote : nil
    }

    private func highlights(hasShots: Bool, noShots: String) -> some View {
        let hasSpeed = stats.avgBallSpeedKmh != nil
        let items = [
            Highlight(label: "Rallies detected", value: Format.count(stats.rallyCount)),
            Highlight(label: "Longest rally", value: Format.count(hasShots ? stats.longestRally : nil),
                      unit: hasShots ? "shots" : nil, caption: hasShots ? nil : noShots),
            Highlight(label: "Projected speed", value: Format.speed(stats.avgBallSpeedKmh),
                      unit: hasSpeed ? Format.kmh : nil,
                      caption: hasSpeed ? "Court-plane estimate" : "Needs consecutive ball observations"),
        ]
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.l))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.m))
        return layout {
            ForEach(items) { item in
                highlight(item).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func highlight(_ item: Highlight) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                Text(item.value)
                    .font(Theme.Fonts.display)
                    .tracking(Theme.Fonts.displayTracking)
                    .foregroundStyle(Theme.Colors.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let unit = item.unit {
                    Text(unit)
                        .font(Theme.Fonts.footnote)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .lineLimit(1)
                }
            }
            .monospacedDigit()
            Text(item.label)
                .font(Theme.Fonts.fieldLabel)
                .foregroundStyle(Theme.Colors.ink)
            if let caption = item.caption {
                Text(caption)
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.label)
        .accessibilityValue(item.value == Format.missing ? "Not measured"
                                : [item.value, item.unit].compactMap { $0 }.joined(separator: " "))
        .accessibilityHint(item.caption ?? "")
    }
}

#Preview("Light") {
    ScrollView {
        VStack(spacing: Theme.Spacing.l) {
            if let stats = SampleGame.stats { GameSummaryCard(stats: stats) }
            GameSummaryCard(stats: .sample).dynamicTypeSize(.accessibility2)
        }
        .padding(Theme.Spacing.l)
    }
    .background(Theme.Colors.background)
}

#Preview("Dark") {
    ScrollView {
        GameSummaryCard(stats: .sample).padding(Theme.Spacing.l)
    }
    .background(Theme.Colors.background)
    .preferredColorScheme(.dark)
}
