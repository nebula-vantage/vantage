import AVFoundation
import SwiftUI
import VantageKit

/// Marking the court's four outer corners on a frame of the game's video, as the web's guided
/// court marking does: a mini court and the next step say which corner comes next, a touch places
/// it, dragging any mark moves it with a magnifier over the lines, and the outline turns red with
/// a reason when the marks can't be the court. A dark border around the frame, 12% of its shorter
/// side wide (`CourtHomography.cornerMargin`), takes a corner a steep or fence mount cuts off just
/// past the edge. With the corners, the game's saved detections are measured on this iPhone:
/// rallies, shots, ball speed and where the ball landed.
///
/// `onSkip` (while a new video is analyzing) leaves the game without the court; it can be marked
/// later from the game screen.
struct CourtMarkingView: View {
    let video: URL
    var initial: CourtCalibration?
    var onSkip: (() -> Void)?
    let onSave: (CourtCalibration) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var frame: CGImage?
    @State private var frameError: String?
    @State private var corners: [PixelPoint] = []
    /// The mark being placed or dragged, and where the finger is (in the frame's points).
    @State private var active: Int?
    @State private var touch: CGPoint?
    /// The frame to mark on, in seconds, and the video's length for the picker.
    @State private var frameTime: Double = 0
    @State private var duration: Double = 0

    private var pixelSize: CGSize { frame.map { CGSize(width: $0.width, height: $0.height) } ?? .zero }
    /// How far outside the frame a corner can go, in the frame's pixels: the border around it.
    private var margin: CGFloat { CourtHomography.cornerMargin(width: pixelSize.width, height: pixelSize.height) }
    /// The frame with its border, in the frame's pixels: what the marking area shows.
    private var canvasSize: CGSize {
        CGSize(width: pixelSize.width + 2 * margin, height: pixelSize.height + 2 * margin)
    }
    private var next: Int? { corners.count < 4 ? corners.count : nil }

    /// Why these four marks can't be the court, from the marking rules, then the court maths.
    private var issue: String? {
        guard corners.count == 4 else { return nil }
        if let issue = CourtMarking.issue(in: corners) { return issue }
        do {
            _ = try CourtHomography(calibration: calibration)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private var calibration: CourtCalibration {
        CourtCalibration(width: Int(pixelSize.width), height: Int(pixelSize.height), corners: corners)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    intro
                    guide
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        frameView
                        Text("A corner just out of view? Mark it in the dark border, where its two lines would meet.")
                            .font(Theme.Fonts.footnote)
                            .foregroundStyle(Theme.Colors.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    framePicker
                    actions
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .scrollDisabled(active != nil)
            .background(Theme.Colors.background)
            .navigationTitle("Mark the court")
            .onAppear { UsageReporter.shared.track("court_marking_opened") }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(onSkip == nil ? "Cancel" : "Skip") {
                        UsageReporter.shared.track("court_marking_skipped")
                        onSkip?()
                        dismiss()
                    }
                }
                // Held sideways there's no room for a bar over the frame: the action moves up here.
                if verticalSizeClass == .compact {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(saveTitle, action: save).disabled(!canSave)
                    }
                }
            }
            .modifier(BottomBar(shown: verticalSizeClass != .compact) { saveBar })
        }
        .task { await loadDuration() }
        .task(id: frameTime) { await loadFrame(at: frameTime) }
        .sensoryFeedback(.selection, trigger: corners.count)
    }

    private var intro: some View {
        Text("Touch the four outer corners of the court, near end first. Drag a mark to fine-tune it; "
             + "the magnifier shows the line.")
            .font(Theme.Fonts.callout)
            .foregroundStyle(Theme.Colors.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The mini court and the next step, or why the marks can't be the court.
    private var guide: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.l) {
            MiniCourt(states: (0..<4).map { index in
                index < corners.count ? (issue == nil ? .done : .problem) : index == next ? .active : .pending
            })
            .frame(width: 96, height: 58)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(stepTitle)
                    .font(Theme.Fonts.headline)
                    .foregroundStyle(issue == nil ? Theme.Colors.ink : Theme.Colors.error)
                Text(stepDetail)
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(issue == nil ? Theme.Colors.inkSecondary : Theme.Colors.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        .padding(Theme.Spacing.m)
        .background(Theme.Colors.surface, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(issue == nil ? Theme.Colors.hairline : Theme.Colors.errorLine, lineWidth: Theme.Size.hairline)
        }
    }

    private var stepTitle: String {
        if issue != nil { return "Check the corners" }
        if let next { return "Corner \(next + 1): \(CourtMarking.cornerNames[next])" }
        return "All four corners marked"
    }

    private var stepDetail: String {
        if let issue { return issue }
        if next == 0 { return "The near end is the one closest to the camera." }
        if let next {
            let after = CourtMarking.cornerNames[(next + 1)...]
            return after.isEmpty ? "The last corner." : "Then \(after.joined(separator: ", "))."
        }
        return "Check the outline follows the outer lines, then save."
    }

    // MARK: - The frame

    private var frameView: some View {
        let aspect = canvasSize.width > 0 ? canvasSize.width / canvasSize.height : 16 / 9
        return GeometryReader { proxy in
            let scale = canvasSize.width > 0 ? proxy.size.width / canvasSize.width : 1
            // Where the frame starts inside its border, in points.
            let inset = margin * scale
            ZStack(alignment: .topLeading) {
                if let frame {
                    // The border is the card's own video colour, so it reads as outside the picture.
                    Theme.Colors.videoBackground
                    Image(decorative: frame, scale: 1)
                        .resizable()
                        .frame(width: pixelSize.width * scale, height: pixelSize.height * scale)
                        .overlay { FrameEdge() }
                        .offset(x: inset, y: inset)
                } else {
                    Theme.Colors.videoBackground
                    if let frameError {
                        Text(frameError).font(Theme.Fonts.footnote).foregroundStyle(Theme.Colors.inkOnDark).padding()
                    } else {
                        ProgressView().tint(Theme.Colors.headingOnDark)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                outline(scale: scale, inset: inset)
                if let touch, let frame {
                    Loupe(image: frame, point: touch, origin: CGPoint(x: inset, y: inset), scale: scale,
                          bounds: proxy.size)
                }
            }
            .contentShape(.rect)
            // Ahead of the sheet's scrolling, which otherwise moves the frame under the finger.
            .highPriorityGesture(drag(scale: scale, inset: inset, bounds: proxy.size))
        }
        .aspectRatio(aspect, contentMode: .fit)
        .clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
        // A portrait video's frame, or any frame held sideways, would run under the floating
        // Measure button: no taller than fits above it, narrower instead, centred.
        .frame(maxWidth: (verticalSizeClass == .compact ? Theme.Size.markingFrameCompact : Theme.Size.markingFrame)
               * aspect)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Video frame for marking the court")
        .accessibilityValue("\(corners.count) of 4 corners marked")
    }

    /// The outline between the marks and the numbered marks themselves.
    private func outline(scale: CGFloat, inset: CGFloat) -> some View {
        let points = corners.map { CGPoint(x: $0.x * scale + inset, y: $0.y * scale + inset) }
        let color = issue == nil ? Theme.Colors.positiveOnDark : Theme.Colors.error
        return ZStack(alignment: .topLeading) {
            if points.count > 1 {
                Path { path in
                    path.addLines(points)
                    if points.count == 4 { path.closeSubpath() }
                }
                .fill(points.count == 4 ? color.opacity(0.14) : .clear)
                Path { path in
                    path.addLines(points)
                    if points.count == 4 { path.closeSubpath() }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineJoin: .round, dash: issue == nil ? [] : [6, 4]))
            }
            ForEach(points.indices, id: \.self) { index in
                CornerMark(number: index + 1, active: index == active)
                    .position(points[index])
            }
        }
        .allowsHitTesting(false)
    }

    /// A touch on a mark moves it; elsewhere it places the next corner, which the same drag then
    /// fine-tunes. Marks stay within the frame and its border.
    private func drag(scale: CGFloat, inset: CGFloat, bounds: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard frame != nil, scale > 0 else { return }
                let point = CGPoint(x: min(max(value.location.x, 0), bounds.width - 0.5),
                                    y: min(max(value.location.y, 0), bounds.height - 0.5))
                // In the frame's pixels: negative, or past its size, in the border.
                let pixel = PixelPoint(x: (point.x - inset) / scale, y: (point.y - inset) / scale)
                if active == nil {
                    if let index = nearestMark(to: value.startLocation, scale: scale, inset: inset) {
                        active = index
                    } else if corners.count < 4 {
                        corners.append(pixel)
                        active = corners.count - 1
                    } else {
                        return
                    }
                }
                if let active {
                    corners[active] = pixel
                }
                touch = point
            }
            .onEnded { _ in
                active = nil
                touch = nil
            }
    }

    private func nearestMark(to location: CGPoint, scale: CGFloat, inset: CGFloat) -> Int? {
        let reach = Theme.Size.minTouch * 0.75
        return corners.indices
            .map { ($0, hypot(corners[$0].x * scale + inset - location.x, corners[$0].y * scale + inset - location.y)) }
            .filter { $0.1 <= reach }
            .min { $0.1 < $1.1 }?.0
    }

    /// Players can stand on a corner: another moment of the video can show it clearly.
    @ViewBuilder
    private var framePicker: some View {
        if duration > 1 {
            HStack(spacing: Theme.Spacing.m) {
                Text("Frame").font(Theme.Fonts.fieldLabel).foregroundStyle(Theme.Colors.ink)
                Slider(value: $frameTime, in: 0...max(0, duration - 0.1), step: 0.5)
                    .tint(Theme.Colors.ink)
                    .accessibilityLabel("Frame to mark on")
                    .accessibilityValue(Format.duration(frameTime))
                Text(Format.duration(frameTime))
                    .font(Theme.Fonts.label)
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
        }
    }

    private var actions: some View {
        GlassGroup(spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.m) {
                Button("Undo", systemImage: "arrow.uturn.backward") { if !corners.isEmpty { corners.removeLast() } }
                    .font(Theme.Fonts.button)
                    .glassButton()
                    .disabled(corners.isEmpty)
                Button("Reset", systemImage: "arrow.counterclockwise") { corners.removeAll() }
                    .font(Theme.Fonts.button)
                    .glassButton()
                    .disabled(corners.isEmpty)
            }
        }
    }

    private var saveTitle: String { initial == nil ? "Measure the game" : "Save corners" }
    private var canSave: Bool { corners.count == 4 && issue == nil && frame != nil }

    private func save() {
        onSave(calibration)
        dismiss()
    }

    /// The one action, floating over the frame in prominent glass on iOS 26 (on a bar before).
    private var saveBar: some View {
        Button(action: save) {
            Text(saveTitle)
                .font(Theme.Fonts.button)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.primaryButton - 2 * Theme.Spacing.s)
        }
        .glassButton(prominent: true)
        .controlSize(.large)
        .disabled(!canSave)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.s)
    }

    // MARK: - Loading

    private func loadDuration() async {
        if let initial, corners.isEmpty { corners = initial.corners }
        duration = (try? await AVURLAsset(url: video).load(.duration).seconds) ?? 0
    }

    private func loadFrame(at seconds: Double) async {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        // The same oriented pixels the analysis read, so the corners line up with its detections.
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
        do {
            let image = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
            // The picker moved on while this frame was decoding: a newer one is on its way.
            guard !Task.isCancelled else { return }
            if let frame, frame.width != image.width || frame.height != image.height { corners.removeAll() }
            frame = image
            frameError = nil
        } catch {
            guard !Task.isCancelled else { return }
            frameError = "This video's frames can't be read."
        }
    }
}

/// A numbered mark on a corner: a white ring around the number, larger while it's being moved.
private struct CornerMark: View {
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
private struct Loupe: View {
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
private struct FrameEdge: View {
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

/// The bottom action: in the scroll view's glass edge (`safeAreaBar`, iOS 26), so the content
/// blurs softly under it; on a material bar before.
private struct BottomBar<Bar: View>: ViewModifier {
    var shown = true
    @ViewBuilder var bar: Bar

    func body(content: Content) -> some View {
        if !shown {
            content
        } else if #available(iOS 26.0, *) {
            content.safeAreaBar(edge: .bottom) { bar }
        } else {
            content.safeAreaInset(edge: .bottom) { bar.background(.bar) }
        }
    }
}
