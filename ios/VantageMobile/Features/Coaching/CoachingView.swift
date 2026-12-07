import SwiftUI
import VantageKit

/// A game's Coaching, as the web's Coaching tab: a focus, the coaching note, what the session
/// shows, the moments to watch again, a practice plan to check off, and questions for the coach.
/// It all comes from the game's statistics through VantageKit's `Coach`, the web's local coach
/// ported to Swift, on this iPhone: no model, no network, nothing uploaded.
struct CoachingView: View {
    let stats: GameStats
    /// The sample game: its summary says it isn't a real match.
    var synthetic = false
    /// The key the practice plan's checklist is saved under: the game's ID, or "sample".
    let game: String
    let conversation: CoachConversation
    /// Plays the video from a time; nil without a video (the sample game).
    var watch: ((Double) -> Void)?
    /// Scrolls the screen to one of the cards (`CoachingAnchor`).
    let reveal: (String) -> Void

    /// The insight or moment an answer's link just showed, outlined for a moment as on the web.
    @State private var highlighted: String?

    var body: some View {
        let report = Coach.report(for: stats, focus: conversation.focus, synthetic: synthetic)
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            focusPicker
            takeaway(report)
            insights(report)
            moments(report)
            PracticePlanCard(report: report, game: game)
                .id(CoachingAnchor.practice)
            CoachChatCard(report: report, conversation: conversation, stats: stats, synthetic: synthetic) { anchor in
                anchor == CoachingAnchor.chatEnd ? reveal(anchor) : show(anchor)
            }
        }
    }

    /// Scrolls to an insight or a moment and outlines it briefly, so it's clear what a link opened.
    private func show(_ anchor: String) {
        reveal(anchor)
        withAnimation(.easeOut(duration: 0.2)) { highlighted = anchor }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            if highlighted == anchor { withAnimation(.easeInOut(duration: 0.5)) { highlighted = nil } }
        }
    }

    /// The web's Coaching focus: Consistency, Placement, Video review.
    private var focusPicker: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Coaching focus").monoLabel()
            ChipRow {
                ForEach(CoachingFocus.allCases, id: \.self) { focus in
                    ChoiceChip(title: focus.title, chosen: conversation.focus == focus) {
                        guard conversation.focus != focus else { return }
                        UsageReporter.shared.track("coaching_focus_changed", props: ["focus": focus.rawValue])
                        withAnimation(.snappy) { conversation.focus = focus }
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: conversation.focus)
        }
    }

    private func takeaway(_ report: CoachingReport) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                Circle().fill(Theme.Colors.accent).frame(width: Theme.Size.dot, height: Theme.Size.dot)
                    .accessibilityHidden(true)
                Text("Coaching note").monoLabel()
            }
            Text(report.headline)
                .font(Theme.Fonts.tileTitle)
                .tracking(Theme.Fonts.tileTitleTracking)
                .foregroundStyle(Theme.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(report.summary)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.Colors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                reveal(CoachingAnchor.practice)
            } label: {
                HStack(spacing: Theme.Spacing.s) {
                    Text("View practice plan")
                    Image(systemName: "arrow.down").accessibilityHidden(true)
                }
                .font(Theme.Fonts.button)
                .foregroundStyle(Theme.Colors.ink)
                .frame(minHeight: Theme.Size.minTouch)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .card()
        .transition(.opacity)
        .id("takeaway-\(report.focus.rawValue)")
    }

    private func insights(_ report: CoachingReport) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            SpreadRow(alignment: .firstTextBaseline) {
                Text("Session insights")
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
            } trailing: {
                Text("Estimated").monoLabel()
            }
            ForEach(Array(report.insights.enumerated()), id: \.element.id) { index, insight in
                InsightCard(number: index + 1, insight: insight, moment: report.moment(insight.momentId), watch: watch,
                            highlighted: highlighted == CoachingAnchor.insight(insight.id))
                    .id(CoachingAnchor.insight(insight.id))
            }
        }
    }

    private func moments(_ report: CoachingReport) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            SpreadRow(alignment: .firstTextBaseline) {
                Text("Review moments")
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
            } trailing: {
                Text("Video evidence").monoLabel()
            }
            if report.moments.isEmpty {
                Text("No reliable moments to highlight from this analysis.")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Revisit an exchange or check a candidate landing.")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    ForEach(Array(report.moments.enumerated()), id: \.element.id) { index, moment in
                        if index > 0 { Divider().overlay(Theme.Colors.hairline) }
                        MomentRow(moment: moment, watch: watch, highlighted: highlighted == CoachingAnchor.moment(moment.id))
                            .id(CoachingAnchor.moment(moment.id))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// Where Coaching's cards are, for scrolling to them: the practice plan from the coaching note,
/// and an insight or a moment from the coach's answers.
enum CoachingAnchor {
    static let practice = "coaching-practice"
    static let chatEnd = "coaching-chat-end"
    static func insight(_ id: String) -> String { "coaching-insight-\(id)" }
    static func moment(_ id: String) -> String { "coaching-moment-\(id)" }
}

extension CoachingFocus {
    /// The web's focus names.
    var title: String {
        switch self {
        case .consistency: "Consistency"
        case .placement: "Placement"
        case .review: "Video review"
        }
    }
}

/// One numbered insight: what the evidence shows, the measurements it rests on, and its moment.
private struct InsightCard: View {
    let number: Int
    let insight: CoachingReport.Insight
    let moment: CoachingReport.Moment?
    var watch: ((Double) -> Void)?
    var highlighted = false

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            Text(String(format: "%02d", number))
                .font(Theme.Fonts.label)
                .foregroundStyle(Theme.Colors.accentInk)
                .frame(width: 28, height: 28)
                .background(Theme.Colors.accentSurface, in: .rect(cornerRadius: Theme.Radius.badge, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text(insight.title)
                    .font(Theme.Fonts.headline)
                    .foregroundStyle(Theme.Colors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(insight.body)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: Theme.Spacing.xs) {
                    ForEach(insight.evidence, id: \.label) { item in
                        Text("\(item.label): \(item.value)")
                            .font(Theme.Fonts.footnote)
                            .foregroundStyle(Theme.Colors.inkSecondary)
                            .padding(.horizontal, Theme.Spacing.s)
                            .padding(.vertical, Theme.Spacing.xs)
                            .background(Theme.Colors.background, in: .rect(cornerRadius: 6, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Theme.Colors.track, lineWidth: Theme.Size.hairline)
                            }
                    }
                }
                .padding(.top, Theme.Spacing.xxs)
                if let moment, let watch {
                    Button("Review at \(Coach.clock(moment.startS))", systemImage: "play.fill") {
                        UsageReporter.shared.track("coach_moment_watched", props: ["kind": moment.kind.rawValue])
                        watch(moment.startS)
                    }
                    .font(Theme.Fonts.button)
                    .glassButton()
                    // Its own width, wrapping rather than overflowing the card at accessibility sizes.
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Theme.Spacing.xs)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.accent, lineWidth: 2)
                .opacity(highlighted ? 1 : 0)
        }
        .accessibilityElement(children: .contain)
    }
}

/// A moment's time, what it is and why to watch it, with Play when there's a video.
private struct MomentRow: View {
    let moment: CoachingReport.Moment
    var watch: ((Double) -> Void)?
    var highlighted = false

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            Text(Coach.clock(moment.startS))
                .font(Theme.Fonts.label)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.ink)
                .padding(.horizontal, Theme.Spacing.s)
                .padding(.vertical, Theme.Spacing.xs)
                .background(Theme.Colors.track, in: .rect(cornerRadius: 7, style: .continuous))
                .padding(.top, Theme.Spacing.xxs)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(moment.title)
                    .font(Theme.Fonts.headline)
                    .foregroundStyle(Theme.Colors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(moment.reason)
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let watch {
                Button {
                    UsageReporter.shared.track("coach_moment_watched", props: ["kind": moment.kind.rawValue])
                    watch(moment.startS)
                } label: {
                    Image(systemName: "play.fill")
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.Colors.ink)
                        .frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
                        .overlay { Circle().strokeBorder(Theme.Colors.hairline, lineWidth: Theme.Size.hairline) }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                // Named by what it does, then the moment, as on the web.
                .accessibilityLabel("Play: \(moment.title), \(Coach.clock(moment.startS))")
            }
        }
        .padding(.vertical, Theme.Spacing.m)
        .background {
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .fill(Theme.Colors.accentSurface)
                .padding(.horizontal, -Theme.Spacing.s)
                .opacity(highlighted ? 1 : 0)
        }
    }
}

/// Lays out its children left to right, wrapping onto new lines, as the web's flex-wrap pills.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.init(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: .init(width: min(size.width, bounds.width), height: nil))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.init(width: width, height: nil))
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.indices.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? min(size.width, width) : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

#Preview {
    ScrollView {
        CoachingView(stats: .sample, game: "preview", conversation: CoachConversation(), watch: { _ in }, reveal: { _ in })
            .padding(Theme.Spacing.l)
    }
    .background(Theme.Colors.background)
}
