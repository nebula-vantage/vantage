import SwiftUI
import VantageKit

/// Where the ball landed, as the web's Landing spots card: filters that split the marks into
/// Inside, Outside and Close calls (each mark in one of them, so the counts add up), the court
/// with the marks, and the selected mark's time, call and place, with Watch to see it in the
/// video. Close calls are the marks within the line tolerance either way. As on the web, only
/// marks on or near the court are drawn (0.8 m around the lines), so a wild projection can't
/// land off the diagram.
struct LandingSpotsCard: View {
    /// The marks the diagram can show, in time order.
    let bounces: [Bounce]
    /// Plays the video from a moment; nil without a video (the sample game).
    var watch: ((Double) -> Void)?

    init(bounces: [Bounce], watch: ((Double) -> Void)? = nil) {
        let court = CourtDimensions.pickleball
        let margin = 0.8
        self.bounces = bounces.filter { bounce in
            let x = bounce.court.x, y = bounce.court.y
            return x.isFinite && y.isFinite && x >= -margin && x <= court.widthM + margin
                && y >= -margin && y <= court.lengthM + margin
        }
        self.watch = watch
    }

    enum Filter: CaseIterable {
        case all, inside, outside, close
        var title: String {
            switch self {
            case .all: "All"
            case .inside: "Inside"
            case .outside: "Outside"
            case .close: "Close calls"
            }
        }
        func includes(_ bounce: Bounce) -> Bool {
            switch self {
            case .all: true
            case .inside: bounce.call == .inBounds && !bounce.nearBoundary
            case .outside: bounce.call == .out && !bounce.nearBoundary
            case .close: bounce.nearBoundary
            }
        }
    }

    @State private var filter: Filter = .all
    @State private var selected: Int?

    private var visible: [Int] { bounces.indices.filter { filter.includes(bounces[$0]) } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Landing spots")
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("Both sides").monoLabel()
            }
            if bounces.isEmpty {
                Text("No supported bounce locations in this game.")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
            } else {
                filters
                VStack(spacing: Theme.Spacing.s) {
                    court
                    Text("\(visible.count) of \(bounces.count) estimated landings shown")
                        .font(Theme.Fonts.footnote)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                }
                inspector
                legend
                Text("Estimated locations, not verified line calls.")
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .onChange(of: filter) { _, _ in
            // As on the web: a mark the filter hides gives way to the first one it shows.
            if let selected, !visible.contains(selected) { self.selected = visible.first }
        }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.s) {
                ForEach(Filter.allCases, id: \.self) { option in
                    let count = bounces.filter(option.includes).count
                    if option == .all || count > 0 {
                        Button {
                            filter = option
                        } label: {
                            HStack(spacing: Theme.Spacing.xs) {
                                Text(option.title).font(Theme.Fonts.fieldLabel)
                                Text("\(count)").font(Theme.Fonts.label).monospacedDigit().opacity(0.75)
                            }
                            .padding(.horizontal, Theme.Spacing.m)
                            .frame(minHeight: 36)
                            .foregroundStyle(filter == option ? Theme.Colors.background : Theme.Colors.inkSecondary)
                            .background(filter == option ? Theme.Colors.ink : Theme.Colors.background, in: .capsule)
                            .overlay { Capsule().strokeBorder(filter == option ? .clear : Theme.Colors.hairline) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(option.title), \(count)")
                        .accessibilityAddTraits(filter == option ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var court: some View {
        CourtDiagram(court: .pickleball) { geometry in
            ForEach(visible, id: \.self) { index in
                let bounce = bounces[index]
                Button {
                    selected = selected == index ? nil : index
                } label: {
                    LandingMark(call: bounce.call, uncertain: bounce.nearBoundary, selected: selected == index)
                        .frame(width: Theme.Size.minTouch * 0.75, height: Theme.Size.minTouch * 0.75)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .position(geometry.point(bounce.court))
                .accessibilityLabel("\(Format.duration(bounce.timeS)), \(callText(bounce))")
            }
        }
        .frame(maxWidth: Theme.Size.courtMaxWidth)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: selected)
    }

    @ViewBuilder
    private var inspector: some View {
        HStack(spacing: Theme.Spacing.m) {
            if let selected, bounces.indices.contains(selected) {
                let bounce = bounces[selected]
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("\(Format.duration(bounce.timeS)) · \(callText(bounce))")
                        .font(Theme.Fonts.headline)
                        .foregroundStyle(Theme.Colors.ink)
                    Text(Self.zone(of: bounce))
                        .font(Theme.Fonts.footnote)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                }
                Spacer(minLength: 0)
                if let watch {
                    let start = max(0, bounce.timeS - 1)
                    Button("Watch at \(Format.duration(start))") { watch(start) }
                        .buttonStyle(SecondaryButtonStyle())
                        .fixedSize()
                }
            } else {
                Text("Select a mark to see when it landed\(watch == nil ? "." : " and watch it.")")
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: Theme.Size.minTouch, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .background(Theme.Colors.background, in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
    }

    private var legend: some View {
        HStack(spacing: Theme.Spacing.l) {
            legendItem("Inside") { LandingMark(call: .inBounds, uncertain: false, selected: false) }
            legendItem("Outside") { LandingMark(call: .out, uncertain: false, selected: false) }
            legendItem("Close call") { LandingMark(call: .inBounds, uncertain: true, selected: false) }
        }
        .accessibilityHidden(true)
    }

    private func legendItem(_ title: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            mark().frame(width: Theme.Size.landingDot, height: Theme.Size.landingDot)
            Text(title).font(Theme.Fonts.callout).foregroundStyle(Theme.Colors.inkSecondary)
        }
    }

    private func callText(_ bounce: Bounce) -> String {
        let projected = bounce.call == .out ? "OUT" : "IN"
        return bounce.nearBoundary ? "Close call (projected \(projected))" : "Projected \(projected)"
    }

    /// Where a mark landed, as the web words it: "Near half · kitchen · 1.2 m from line".
    static func zone(of bounce: Bounce, court: CourtDimensions = .pickleball) -> String {
        let x = bounce.court.x, y = bounce.court.y
        let edge = min(abs(x), abs(court.widthM - x), abs(y), abs(court.lengthM - y))
        let half = y < court.netPositionM ? "Near half" : "Far half"
        let kitchen = y >= court.netPositionM - court.kitchenDepthM && y <= court.netPositionM + court.kitchenDepthM
            && x >= 0 && x <= court.widthM
        let zone = bounce.call == .out ? "Outside boundary" : kitchen ? "\(half) · kitchen" : "\(half) · court"
        return "\(zone) · \(String(format: "%.1f", edge)) m from line"
    }
}

/// A landing mark: filled when in, a ring when out, a pale solid dot for a close call either way
/// (as the web's legend); a ring around it when selected.
struct LandingMark: View {
    let call: Bounce.Call
    let uncertain: Bool
    let selected: Bool

    private var fill: Color {
        if uncertain { return Theme.Colors.accentMuted }
        return call == .inBounds ? Theme.Colors.accent : Theme.Colors.surface
    }

    var body: some View {
        ZStack {
            if selected {
                Circle()
                    .stroke(Theme.Colors.ink, lineWidth: 1.5)
                    .frame(width: Theme.Size.landingDot * 2, height: Theme.Size.landingDot * 2)
            }
            Circle()
                .fill(fill)
                .overlay {
                    if !uncertain { Circle().stroke(Theme.Colors.accent, lineWidth: Theme.Size.markStroke) }
                }
                .frame(width: Theme.Size.landingDot, height: Theme.Size.landingDot)
                .scaleEffect(selected ? 1.3 : 1)
        }
    }
}

#Preview {
    ScrollView {
        LandingSpotsCard(bounces: GameStats.sample.inOutCalls) { _ in }
            .padding(Theme.Spacing.l)
    }
    .background(Theme.Colors.background)
}
