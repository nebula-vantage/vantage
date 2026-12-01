import SwiftUI

/// A numbered mark on a corner: a white ring around the number, larger while it's being moved.
struct CornerMark: View {
    let number: Int
    let active: Bool

    var body: some View {
        Text("\(number)")
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.Colors.videoBackground)
            .frame(width: 22, height: 22)
            .background(Theme.Colors.positiveOnDark, in: .circle)
            .overlay { Circle().strokeBorder(Theme.Colors.headingOnDark, lineWidth: 2) }
            .scaleEffect(active ? 1.25 : 1)
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
    }
}

/// The frame at 3x around the finger, with a crosshair on the exact point, so a corner can be
/// placed on the line rather than near it; in the border around the frame, the border and the
/// frame's dashed edge. Drawn above the finger, else below it, else beside it on the roomier side:
/// always inside the marking area, which clips what's outside it.
struct Loupe: View {
    let image: CGImage
    let point: CGPoint
    /// Where the frame starts in the marking area (the border's width), in points.
    let origin: CGPoint
    let scale: CGFloat
    let bounds: CGSize

    private let zoom: CGFloat = 3
    private let size: CGFloat = 96

    var body: some View {
        let width = CGFloat(image.width) * scale * zoom
        let height = CGFloat(image.height) * scale * zoom
        let center = Self.center(for: point, size: size, in: bounds)
        ZStack {
            Theme.Colors.videoBackground
            Image(decorative: image, scale: 1)
                .resizable()
                .frame(width: width, height: height)
                .overlay { FrameEdge() }
                .offset(x: width / 2 - (point.x - origin.x) * zoom, y: height / 2 - (point.y - origin.y) * zoom)
                .frame(width: size, height: size)
            Rectangle().fill(Theme.Colors.positiveOnDark).frame(width: 1.5, height: 22)
            Rectangle().fill(Theme.Colors.positiveOnDark).frame(width: 22, height: 1.5)
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        // A rim of glass around the lens (iOS 26), as the system's own magnifier; a white ring before.
        .padding(Theme.Spacing.xs + Theme.Spacing.xxs)
        .glass(in: .circle, fallback: Theme.Colors.headingOnDark)
        .environment(\.colorScheme, .dark)
        .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
        .position(center)
        .allowsHitTesting(false)
    }

    /// Where the lens goes for a finger at `point`: clear of the finger (its centre at least
    /// 0.85 lens away), inside `bounds`.
    static func center(for point: CGPoint, size: CGFloat, in bounds: CGSize) -> CGPoint {
        let reach = size * 0.85, half = size / 2
        func clampX(_ x: CGFloat) -> CGFloat { min(max(x, half), max(half, bounds.width - half)) }
        func clampY(_ y: CGFloat) -> CGFloat { min(max(y, half), max(half, bounds.height - half)) }
        if point.y - reach - half >= 0 { return CGPoint(x: clampX(point.x), y: point.y - reach) }
        if point.y + reach + half <= bounds.height { return CGPoint(x: clampX(point.x), y: point.y + reach) }
        let toLeft = point.x > bounds.width / 2
        return CGPoint(x: clampX(toLeft ? point.x - reach - half / 2 : point.x + reach + half / 2), y: clampY(point.y))
    }
}

/// The edge of the video inside the marking area's border, dashed as on the web, so a corner
/// marked past it is plainly outside the picture.
struct FrameEdge: View {
    var body: some View {
        Rectangle()
            .strokeBorder(Theme.Colors.headingOnDark.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            .allowsHitTesting(false)
    }
}

/// A small perspective court, near end at the bottom, with the four corners numbered in marking
/// order and coloured by state, as the web's mini court.
struct MiniCourt: View {
    enum State { case pending, active, done, problem }
    let states: [State]

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let inset: CGFloat = 9
            let nearLeft = CGPoint(x: inset, y: h - inset)
            let nearRight = CGPoint(x: w - inset, y: h - inset)
            let farRight = CGPoint(x: w * 0.72, y: inset)
            let farLeft = CGPoint(x: w * 0.28, y: inset)
            var court = Path()
            court.addLines([nearLeft, nearRight, farRight, farLeft])
            court.closeSubpath()
            context.fill(court, with: .color(Theme.Colors.courtMotifFill))
            context.stroke(court, with: .color(Theme.Colors.courtMotifLine), lineWidth: 1.2)
            var net = Path()
            net.move(to: CGPoint(x: (nearLeft.x + farLeft.x) / 2, y: h / 2))
            net.addLine(to: CGPoint(x: (nearRight.x + farRight.x) / 2, y: h / 2))
            context.stroke(net, with: .color(Theme.Colors.courtMotifNet), lineWidth: 1.6)
            for (index, point) in [nearLeft, nearRight, farRight, farLeft].enumerated() {
                let state = index < states.count ? states[index] : .pending
                let fill: Color = switch state {
                case .done: Theme.Colors.positiveOnDark
                case .active: Theme.Colors.accent
                case .problem: Theme.Colors.error
                case .pending: Theme.Colors.courtMotifLine
                }
                let dot = Path(ellipseIn: CGRect(x: point.x - 7, y: point.y - 7, width: 14, height: 14))
                context.fill(dot, with: .color(fill))
                context.draw(Text("\(index + 1)").font(.system(size: 8, weight: .bold, design: .rounded))
                    .foregroundStyle(state == .pending ? Theme.Colors.headingOnDark : Theme.Colors.videoBackground),
                             at: point)
            }
        }
    }
}
