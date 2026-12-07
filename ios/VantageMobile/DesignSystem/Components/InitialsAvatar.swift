import SwiftUI

/// Your initials in mono in an ink circle ("AR"), as the web's `.avatar`: the Account button in the
/// Games header and the Account screen's header. Without an account (a guest), a person instead of
/// a question mark, which read as Help. Grows with Dynamic Type so the letters never overflow.
struct InitialsAvatar: View {
    let initials: String?
    var large = false

    @ScaledMetric(relativeTo: .headline) private var scale: CGFloat = 1

    var body: some View {
        let side = (large ? Theme.Size.avatarLarge : Theme.Size.avatar) * scale
        Group {
            if let initials {
                Text(initials)
                    .font(large ? Theme.Fonts.initialsLarge : Theme.Fonts.initials)
                    .tracking(Theme.Fonts.initialsTracking)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            } else {
                Image(systemName: "person.fill")
                    .font(large ? Theme.Fonts.title : Theme.Fonts.headline)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Theme.Colors.surface)
        .padding(Theme.Spacing.xs)
        .frame(width: side, height: side)
        .background(Theme.Colors.ink, in: .circle)
    }
}

/// A round button in the Games header beside the avatar (Help & privacy): the same size, on the
/// surface with a hairline, so it doesn't compete with your initials.
struct HeaderIconButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    @ScaledMetric(relativeTo: .headline) private var scale: CGFloat = 1

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(Theme.Fonts.headline)
                .foregroundStyle(Theme.Colors.ink)
                .frame(width: Theme.Size.avatar * scale, height: Theme.Size.avatar * scale)
                .background(Theme.Colors.surface, in: .circle)
                .overlay { Circle().strokeBorder(Theme.Colors.hairline, lineWidth: Theme.Size.hairline) }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

#Preview {
    HStack(spacing: Theme.Spacing.l) {
        InitialsAvatar(initials: "AR")
        InitialsAvatar(initials: "W")
        InitialsAvatar(initials: nil)
        HeaderIconButton(title: "Help & privacy", systemImage: "questionmark") {}
        InitialsAvatar(initials: "AR", large: true)
        InitialsAvatar(initials: "AR").dynamicTypeSize(.accessibility3)
    }
    .padding(Theme.Spacing.l)
    .background(Theme.Colors.background)
}
