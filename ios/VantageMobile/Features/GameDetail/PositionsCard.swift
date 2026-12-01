import SwiftUI
import VantageKit

/// Where players stood, both sides: a heat map of feet on the court beside each side's share of
/// time at the kitchen line, how the rest splits between the transition zone and the baseline and,
/// with two on a side, how often both were up at the line. Measured as the web's replay ("Across
/// this game") and the coach's positioning evidence are, from everyone standing on the court;
/// nobody is identified.
struct PositionsCard: View {
    let positions: CourtPositions
    private let heat: CourtHeat?

    @Environment(\.dynamicTypeSize) private var typeSize

    /// Room behind the baselines: people returning serve or rallying deep stand a metre or two back.
    private static let endMarginM = 2.5

    init(positions: CourtPositions) {
        self.positions = positions
        heat = CourtHeat(grid: positions.grid)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Where players stood")
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("Both sides").monoLabel()
            }
            if positions.near.positions + positions.far.positions == 0 {
                Text("Nobody was seen standing on the court.")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
            } else {
                layout
                legend
                Text("Feet of everyone on the court, ten times a second. Estimates: nobody is identified, "
                     + "and anyone standing on the court counts.")
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// The court beside the two sides' numbers, far side level with the far half; stacked at
    /// accessibility text sizes.
    @ViewBuilder
    private var layout: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                court.frame(maxWidth: Theme.Size.positionsCourtWidth * 1.6).frame(maxWidth: .infinity)
                SideSummary(title: "Far side", side: positions.far)
                SideSummary(title: "Near side · camera", side: positions.near)
            }
        } else {
            HStack(alignment: .top, spacing: Theme.Spacing.l) {
                court.frame(width: Theme.Size.positionsCourtWidth)
                VStack(alignment: .leading, spacing: 0) {
                    SideSummary(title: "Far side", side: positions.far)
                    Spacer(minLength: Theme.Spacing.l)
                    SideSummary(title: "Near side · camera", side: positions.near)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var court: some View {
        VStack(spacing: Theme.Spacing.s) {
            CourtDiagram(court: .pickleball, heat: heat, endMarginM: Self.endMarginM)
                .accessibilityElement()
                .accessibilityLabel("Heat map of where players stood on the court")
                .accessibilityAddTraits(.isImage)
            HeatKey()
        }
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.l) { legendItems }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) { legendItems }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Zones, darkest to lightest: kitchen line, transition, baseline")
    }

    @ViewBuilder
    private var legendItems: some View {
        ForEach(CourtPositions.Zone.allCases, id: \.self) { zone in
            HStack(spacing: Theme.Spacing.xs) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(zone.color)
                    .frame(width: 12, height: 12)
                Text(zone.title).font(Theme.Fonts.callout).foregroundStyle(Theme.Colors.inkSecondary)
            }
        }
    }
}

/// One side of the net: its share of time at the kitchen line, big, the zone bar and the rest.
private struct SideSummary: View {
    let title: String
    let side: CourtPositions.Side

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title).monoLabel()
            if let share = side.zoneShare {
                Text(Format.percent(share.kitchen))
                    .font(Theme.Fonts.number)
                    .foregroundStyle(Theme.Colors.ink)
                    .monospacedDigit()
                Text("at the kitchen line")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                ZoneBar(share: share)
                    .frame(height: Theme.Size.zoneBar)
                    .padding(.vertical, Theme.Spacing.xs)
                    .accessibilityHidden(true)
                Text("Transition \(Format.percent(share.transition)) · Baseline \(Format.percent(share.baseline))")
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let both = side.bothAtKitchenShare {
                    Text("Both at the line \(Format.percent(both)) of the time")
                        .font(Theme.Fonts.footnote)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Nobody seen on this side.")
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A side's time split across the zones, kitchen line first: one bar, segments parted by a gap.
private struct ZoneBar: View {
    let share: CourtPositions.ZoneShare
    private static let gap: CGFloat = 2

    var body: some View {
        GeometryReader { proxy in
            let zones = CourtPositions.Zone.allCases.filter { share[$0] > 0 }
            let room = max(0, proxy.size.width - Self.gap * CGFloat(max(0, zones.count - 1)))
            HStack(spacing: Self.gap) {
                ForEach(zones, id: \.self) { zone in
                    Rectangle().fill(zone.color).frame(width: room * share[zone])
                }
            }
            .clipShape(.rect(cornerRadius: Theme.Size.zoneBar / 2, style: .continuous))
        }
    }
}

/// What the heat map's strength means: less time stood there, to more.
private struct HeatKey: View {
    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text("Less")
            LinearGradient(colors: [Theme.Colors.accent.opacity(0.12), Theme.Colors.accent.opacity(0.85)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 36, height: 8)
                .clipShape(.capsule)
            Text("More")
        }
        .font(Theme.Fonts.footnote)
        .foregroundStyle(Theme.Colors.inkSecondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heat map key: the stronger the colour, the more time players stood there")
    }
}

extension CourtPositions.Zone {
    var title: String {
        switch self {
        case .kitchen: "Kitchen line"
        case .transition: "Transition"
        case .baseline: "Baseline"
        }
    }

    var color: Color {
        switch self {
        case .kitchen: Theme.Colors.zoneKitchen
        case .transition: Theme.Colors.zoneTransition
        case .baseline: Theme.Colors.zoneBaseline
        }
    }
}
