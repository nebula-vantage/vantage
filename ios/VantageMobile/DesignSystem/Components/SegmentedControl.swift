import SwiftUI

/// A choice between a few views of the same thing, such as a game's Overview and Coaching: the
/// options on the track, the chosen one raised, as the web's `.segmented` control and the You /
/// Opponent switch. Side by side, or stacked at accessibility text sizes so no label breaks
/// mid-word. VoiceOver sees a standard segmented picker.
struct SegmentedControl<Option: Hashable>: View {
    let title: String
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.Spacing.xs))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.xs))
        layout {
            ForEach(options, id: \.self) { option in
                Button { selection = option } label: { segment(option) }
                    .buttonStyle(.plain)
            }
        }
        .padding(Theme.Spacing.xs)
        .background(Theme.Colors.track, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .animation(.snappy(duration: 0.2), value: selection)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.self) { option in Text(label(option)).tag(option) }
            }
            .pickerStyle(.segmented)
        }
    }

    private func segment(_ option: Option) -> some View {
        let selected = selection == option
        return Text(label(option))
            .font(Theme.Fonts.headline)
            .foregroundStyle(selected ? Theme.Colors.ink : Theme.Colors.inkSecondary)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.minTouch)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: Theme.Radius.segment, style: .continuous)
                        .fill(Theme.Colors.segmentSelected)
                }
            }
            .contentShape(.rect)
    }
}

#Preview {
    @Previewable @State var tab = "Overview"
    VStack(spacing: Theme.Spacing.l) {
        SegmentedControl(title: "Game", options: ["Overview", "Coaching"], selection: $tab) { $0 }
        SegmentedControl(title: "Game", options: ["Overview", "Coaching"], selection: $tab) { $0 }
            .dynamicTypeSize(.accessibility2)
    }
    .padding(Theme.Spacing.l)
    .frame(maxHeight: .infinity)
    .background(Theme.Colors.background)
}
