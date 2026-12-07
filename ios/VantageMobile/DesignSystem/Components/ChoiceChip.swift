import SwiftUI

/// A filter or focus as a glass chip (iOS 26), the chosen one tinted ink, as the web's pressed
/// filter: Landing spots' All, Inside, Outside and Close calls, and Coaching's focus. `detail`
/// follows the title in mono (a count).
struct ChoiceChip: View {
    let title: String
    var detail: String?
    let chosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.xs) {
                Text(title).font(Theme.Fonts.fieldLabel)
                if let detail {
                    Text(detail).font(Theme.Fonts.label).monospacedDigit().opacity(0.75)
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minHeight: Theme.Size.chip)
            .foregroundStyle(chosen ? Theme.Colors.background : Theme.Colors.ink)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glass(in: .capsule, tint: chosen ? Theme.Colors.ink : nil, interactive: true,
               fallback: chosen ? Theme.Colors.ink : Theme.Colors.background,
               fallbackStroke: chosen ? nil : Theme.Colors.hairline)
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// Chips in a row, grouped so their glass blends, scrolling sideways when they don't fit.
struct ChipRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassGroup(spacing: Theme.Spacing.s) {
                HStack(spacing: Theme.Spacing.s) { content }
                    // Room for the glass's rim and shadow, which the scroll view would otherwise clip;
                    // the scroll view gives the sides back so the chips line up with the text around them.
                    .padding(.vertical, Theme.Spacing.xs)
                    .padding(.horizontal, Theme.Spacing.xs)
            }
        }
        .padding(.horizontal, -Theme.Spacing.xs)
    }
}

#Preview {
    @Previewable @State var chosen = "All"
    ChipRow {
        ForEach(["All", "Inside", "Outside", "Close calls"], id: \.self) { title in
            ChoiceChip(title: title, detail: "3", chosen: chosen == title) { chosen = title }
        }
    }
    .padding(Theme.Spacing.l)
    .background(Theme.Colors.surface)
}
