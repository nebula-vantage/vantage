import SwiftUI
import VantageKit

/// The coach's practice plan, as the web's: each drill with why it helps, how to practice it and
/// what to aim for, checked off as you go. The checklist is saved on this iPhone for each game and
/// focus (`PracticePlanProgress`), as the web saves it in the browser.
struct PracticePlanCard: View {
    let report: CoachingReport
    /// The game's key in `PracticePlanProgress`.
    let game: String

    @State private var completed: Set<String> = []

    var body: some View {
        let done = report.drills.filter { completed.contains($0.id) }.count
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            SpreadRow(alignment: .firstTextBaseline) {
                Text("Practice plan")
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
            } trailing: {
                Text("\(report.planMinutes) min plan").monoLabel()
            }
            Text("A focused plan for your next session. Check off each drill as you go.")
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.Colors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(Array(report.drills.enumerated()), id: \.element.id) { index, drill in
                    if index > 0 { Divider().overlay(Theme.Colors.hairline) }
                    DrillRow(drill: drill, done: completed.contains(drill.id), opensSteps: index == 0) {
                        toggle(drill)
                    }
                }
            }
            Divider().overlay(Theme.Colors.hairline)
            ViewThatFits(in: .horizontal) {
                HStack {
                    progress(done)
                    Spacer()
                    savedNote
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    progress(done)
                    savedNote
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        // Each focus has its own plan and checklist.
        .task(id: "\(game).\(report.focus.rawValue)") {
            completed = PracticePlanProgress.completed(game: game, focus: report.focus)
        }
        .sensoryFeedback(.success, trigger: done) { old, new in new > old && new == report.drills.count }
    }

    private func progress(_ done: Int) -> some View {
        Text("\(done) of \(report.drills.count) drills completed\(done == report.drills.count && done > 0 ? " · Nice work." : "")")
            .font(Theme.Fonts.footnote)
            .foregroundStyle(Theme.Colors.positive)
            .contentTransition(.numericText())
    }

    private var savedNote: some View {
        Text("Saved on this iPhone")
            .font(Theme.Fonts.footnote)
            .foregroundStyle(Theme.Colors.inkSecondary)
    }

    private func toggle(_ drill: CoachingReport.Drill) {
        let done = !completed.contains(drill.id)
        withAnimation(.snappy) {
            if done { completed.insert(drill.id) } else { completed.remove(drill.id) }
        }
        PracticePlanProgress.setCompleted(done, drill: drill.id, game: game, focus: report.focus)
        if done { UsageReporter.shared.track("drill_completed", props: ["drill": drill.id]) }
    }
}

/// One drill: a checkbox with its title and length, why it helps, then how to practice it and what
/// to aim for, folded except on the plan's first drill.
private struct DrillRow: View {
    let drill: CoachingReport.Drill
    let done: Bool
    let toggle: () -> Void

    @State private var showingSteps: Bool

    init(drill: CoachingReport.Drill, done: Bool, opensSteps: Bool, toggle: @escaping () -> Void) {
        self.drill = drill
        self.done = done
        self.toggle = toggle
        _showingSteps = State(initialValue: opensSteps)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Button(action: toggle) {
                HStack(spacing: Theme.Spacing.m) {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(Theme.Fonts.title)
                        .foregroundStyle(done ? Theme.Colors.positive : Theme.Colors.inkTertiary)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                    // The length beside the title, or under it at accessibility sizes.
                    SpreadRow {
                        Text(drill.title)
                            .font(Theme.Fonts.headline)
                            .foregroundStyle(done ? Theme.Colors.positive : Theme.Colors.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    } trailing: {
                        Text("\(drill.minutes) min").monoLabel()
                    }
                }
                .frame(minHeight: Theme.Size.minTouch)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(drill.title), \(drill.minutes) minutes")
            .accessibilityValue(done ? "Completed" : "Not completed")
            .accessibilityAddTraits(.isToggle)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(drill.why)
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                DisclosureGroup(isExpanded: $showingSteps) {
                    steps
                } label: {
                    Text("How to practice")
                        .font(Theme.Fonts.fieldLabel)
                        .foregroundStyle(Theme.Colors.ink)
                        .frame(minHeight: Theme.Size.minTouch)
                }
                .tint(Theme.Colors.inkSecondary)
            }
            // Under the title, past the checkbox, as the web's drill body.
            .padding(.leading, Theme.Size.minTouch - Theme.Spacing.s)
        }
        .padding(.vertical, Theme.Spacing.s)
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ForEach(Array(drill.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text("\(index + 1).")
                        .font(Theme.Fonts.footnote)
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.inkSecondary)
                    Text(step)
                        .font(Theme.Fonts.footnote)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text("Aim for: \(drill.target)")
                .font(Theme.Fonts.footnote)
                .foregroundStyle(Theme.Colors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, Theme.Spacing.m)
                .overlay(alignment: .leading) {
                    Rectangle().fill(Theme.Colors.positive).frame(width: 2)
                }
                .padding(.top, Theme.Spacing.xs)
        }
        .padding(.bottom, Theme.Spacing.s)
    }
}

/// Which drills of a game's practice plan are done, for each focus, saved in the app's defaults
/// under `coaching.plan.<game>.<focus>` (the web's `vantage.coaching.plan.v2.<game>.<focus>` in
/// the browser). A deleted game's checklists go with it.
enum PracticePlanProgress {
    static func key(game: String, focus: CoachingFocus) -> String { "coaching.plan.\(game).\(focus.rawValue)" }

    static func completed(game: String, focus: CoachingFocus, defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: key(game: game, focus: focus)) ?? [])
    }

    static func setCompleted(_ done: Bool, drill: String, game: String, focus: CoachingFocus,
                             defaults: UserDefaults = .standard) {
        var drills = completed(game: game, focus: focus, defaults: defaults)
        if done { drills.insert(drill) } else { drills.remove(drill) }
        if drills.isEmpty {
            defaults.removeObject(forKey: key(game: game, focus: focus))
        } else {
            defaults.set(drills.sorted(), forKey: key(game: game, focus: focus))
        }
    }

    static func forget(game: String, defaults: UserDefaults = .standard) {
        for focus in CoachingFocus.allCases { defaults.removeObject(forKey: key(game: game, focus: focus)) }
    }
}

#Preview {
    ScrollView {
        PracticePlanCard(report: Coach.report(for: .sample), game: "preview")
            .padding(Theme.Spacing.l)
    }
    .background(Theme.Colors.background)
}
