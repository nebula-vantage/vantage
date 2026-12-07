import SwiftUI

/// The orange marks have a different meaning in each diagram. Keep the legend next to the
/// marks and the full explanation in the page's accessible text.
struct OnboardingDiagram: View {
    let step: OnboardingStep

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Group {
                switch step {
                case .review:
                    CourtMotif()
                        .overlay { RallyTrace() }
                        .aspectRatio(2, contentMode: .fit)
                case .filming:
                    CameraPlacement()
                        .aspectRatio(2, contentMode: .fit)
                case .privacy:
                    LocalVideo()
                        .aspectRatio(2, contentMode: .fit)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: Theme.Spacing.s) {
                switch step {
                case .review:
                    Capsule().fill(Theme.Colors.accent).frame(width: 18, height: 3)
                    Text("Ball path")
                case .filming:
                    Circle().fill(Theme.Colors.accent).frame(width: 8, height: 8)
                    Text("Four court corners")
                case .privacy:
                    Image(systemName: "lock.fill")
                        .accessibilityHidden(true)
                        .foregroundStyle(Theme.Colors.accent)
                    Text("On-device analysis")
                }
            }
            .monoLabel(Theme.Colors.inkOnDark)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .padding(Theme.Spacing.l)
        .background(Theme.Colors.videoBackground, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .strokeBorder(Theme.Colors.courtMotifLine.opacity(0.5), lineWidth: Theme.Size.hairline)
        }
        .accessibilityHidden(true)
    }
}

/// A short flight ending at the orange ball already present in the brand's perspective court.
private struct RallyTrace: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 680, y: size.height / 340)
            let start = CGPoint(x: 172, y: 283)
            let ball = CGPoint(x: 452, y: 118)
            var trail = Path()
            trail.move(to: start)
            trail.addQuadCurve(to: ball, control: CGPoint(x: 306, y: 37))
            context.stroke(trail, with: .color(Theme.Colors.accent),
                           style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [10, 7]))
            context.stroke(Path(ellipseIn: CGRect(x: ball.x - 18, y: ball.y - 18, width: 36, height: 36)),
                           with: .color(Theme.Colors.accentMuted), lineWidth: 3)
            context.fill(Path(ellipseIn: CGRect(x: start.x - 5, y: start.y - 5, width: 10, height: 10)),
                         with: .color(Theme.Colors.accent))
        }
    }
}

/// Overhead setup with a landscape phone behind the near baseline (left). Its field of view
/// clears both near corners and contains the entire 44 × 20 foot court.
private struct CameraPlacement: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 320, y: size.height / 160)
            let camera = CGPoint(x: 20, y: 80)
            let court = CGRect(x: 113, y: 39, width: 180.4, height: 82)
            var field = Path()
            field.addLines([camera, CGPoint(x: 208, y: -16), CGPoint(x: 208, y: 176)])
            field.closeSubpath()
            context.fill(field, with: .linearGradient(Gradient(colors: [Theme.Colors.accent.opacity(0.20), .clear]),
                                                      startPoint: camera, endPoint: CGPoint(x: court.midX, y: camera.y)))
            let lines = Theme.Colors.courtMotifNet
            context.fill(Path(court), with: .color(Theme.Colors.courtMotifFill))
            context.stroke(Path(court), with: .color(lines), lineWidth: 1.5)
            let kitchen = court.width * 7 / 44
            var markings = Path()
            for x in [court.midX - kitchen, court.midX + kitchen] {
                markings.move(to: CGPoint(x: x, y: court.minY))
                markings.addLine(to: CGPoint(x: x, y: court.maxY))
            }
            markings.move(to: CGPoint(x: court.minX, y: court.midY))
            markings.addLine(to: CGPoint(x: court.midX - kitchen, y: court.midY))
            markings.move(to: CGPoint(x: court.midX + kitchen, y: court.midY))
            markings.addLine(to: CGPoint(x: court.maxX, y: court.midY))
            context.stroke(markings, with: .color(lines), lineWidth: 1.2)
            var net = Path()
            net.move(to: CGPoint(x: court.midX, y: court.minY - 4))
            net.addLine(to: CGPoint(x: court.midX, y: court.maxY + 4))
            context.stroke(net, with: .color(Theme.Colors.inkOnDark), lineWidth: 2)
            for x in [court.minX, court.maxX] {
                for y in [court.minY, court.maxY] {
                    context.fill(Path(ellipseIn: CGRect(x: x - 3.5, y: y - 3.5, width: 7, height: 7)),
                                 with: .color(Theme.Colors.accent))
                }
            }
            let phone = CGRect(x: camera.x - 16, y: camera.y - 8, width: 32, height: 16)
            let frame = Path(roundedRect: phone, cornerRadius: 4)
            context.fill(frame, with: .color(Theme.Colors.videoBackground))
            context.stroke(frame, with: .color(Theme.Colors.inkOnDark), lineWidth: 1.8)
            let notch = CGRect(x: phone.minX + 2.5, y: phone.midY - 3, width: 1.8, height: 6)
            context.fill(Path(roundedRect: notch, cornerRadius: 0.9), with: .color(Theme.Colors.inkOnDark))
        }
        .clipped()
    }
}

private struct LocalVideo: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Theme.Colors.courtMotifNet, lineWidth: 2)
            CourtMotif()
                .aspectRatio(2, contentMode: .fit)
                .padding(Theme.Spacing.m)
            Image(systemName: "lock.fill")
                .accessibilityHidden(true)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.Colors.videoBackground)
                .frame(width: 42, height: 42)
                .background(Theme.Colors.accent, in: .circle)
                .overlay { Circle().strokeBorder(Theme.Colors.videoBackground, lineWidth: 3) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .offset(x: Theme.Spacing.s, y: Theme.Spacing.s)
        }
        .padding(.vertical, Theme.Spacing.l)
        .padding(.horizontal, Theme.Spacing.xxl)
    }
}
