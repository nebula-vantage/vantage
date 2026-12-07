import SwiftUI

/// One measurement as a row: its label on the left, the value (and unit) on the right, and an
/// optional note under the label ("3,564 of 5,400 frames"). Rows sit in a card one under another,
/// separated by hairlines, so a list of numbers reads like a list instead of a wall of tiles.
/// Takes formatted strings; a `Format.missing` value is read to VoiceOver as "Not measured". The
/// label and value stack at accessibility text sizes.
struct StatRow: View {
    let label: String
    let value: String
    var unit: String?
    var caption: String?

    private var spokenValue: String {
        value == Format.missing ? "Not measured" : [value, unit].compactMap { $0 }.joined(separator: " ")
    }

    var body: some View {
        SpreadRow(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(label)
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.ink)
                if let caption {
                    Text(caption)
                        .font(Theme.Fonts.footnote)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } trailing: {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                Text(value)
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.ink)
                if let unit {
                    Text(unit)
                        .font(Theme.Fonts.footnote)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                }
            }
            .monospacedDigit()
        }
        .padding(.vertical, Theme.Spacing.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(spokenValue)
        .accessibilityHint(caption ?? "")
    }
}

/// Rows of `StatRow` with hairlines between them.
struct StatRows: View {
    let rows: [StatRow]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                if index > 0 {
                    Rectangle().fill(Theme.Colors.hairline).frame(height: Theme.Size.hairline)
                }
                rows[index]
            }
        }
    }
}

#Preview {
    ScrollView {
        VStack(spacing: Theme.Spacing.l) {
            StatRows(rows: [
                StatRow(label: "Net crossings detected", value: "59"),
                StatRow(label: "Average rally", value: "7.4", unit: "shots"),
                StatRow(label: "Ball tracked", value: "66%", caption: "3,564 of 5,400 frames"),
                StatRow(label: "Projected speed", value: Format.missing, caption: "Needs consecutive ball observations"),
            ])
            .card()
            StatRow(label: "Ball tracked", value: "66%", caption: "3,564 of 5,400 frames")
                .card()
                .dynamicTypeSize(.accessibility3)
        }
        .padding(Theme.Spacing.l)
    }
    .background(Theme.Colors.background)
}
