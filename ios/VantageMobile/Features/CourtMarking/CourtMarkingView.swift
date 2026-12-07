import SwiftUI
import VantageKit

/// Full-screen editor for choosing a frame and marking its four outer corners. Drafts belong to
/// decoded frames; only the chosen calibration is saved for use on a fixed-camera clip.
struct CourtMarkingView: View {
    let video: URL
    var initial: CourtCalibration?
    var onSkip: (() -> Void)?
    let onSave: (CourtCalibration) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var clip: CourtFrameSource.Clip?
    @State private var thumbnails: [CGImage?] = []
    @State private var requested: Double?
    @State private var loadedRequest: Double?
    @State private var frame: CourtFrameSource.Frame?
    @State private var error: String?
    @State private var corners: [PixelPoint] = []
    @State private var history: [[PixelPoint]] = []
    @State private var drafts: [Double: Draft] = [:]
    @State private var initialRequest: Double?
    @State private var zoom: CGFloat = 1
    @State private var pan = CGPoint.zero
    @State private var panning = false
    @State private var outside = false
    @State private var drag: CanvasDrag?
    @GestureState private var gestureInProgress = false

    private struct Draft {
        var points: [PixelPoint]
        var history: [[PixelPoint]]
    }

    private enum CanvasDrag {
        case mark(index: Int, offset: CGPoint)
        case pan(origin: CGPoint)
        case ignored

        var index: Int? {
            if case .mark(let index, _) = self { return index }
            return nil
        }
    }

    private var source: CourtFrameSource { CourtFrameSource(url: video) }
    private var current: Bool { frame != nil && requested == loadedRequest && error == nil }
    private var calibration: CourtCalibration? {
        guard current, let frame, corners.count == 4 else { return nil }
        return CourtCalibration(width: frame.image.width, height: frame.image.height, corners: corners, frameTime: frame.time)
    }
    private var issue: String? {
        guard let calibration else { return nil }
        if let issue = CourtMarking.issue(in: corners) { return issue }
        do { _ = try CourtHomography(calibration: calibration); return nil }
        catch { return error.localizedDescription }
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height
            VStack(spacing: 6) {
                header
                let layout = wide ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 8))
                layout {
                    VStack(spacing: 5) {
                        canvas
                        if let clip, clip.end > clip.start { filmstrip(clip) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    VStack(alignment: .leading, spacing: 5) {
                        guide(wide: wide)
                        if wide { Spacer(minLength: 0) }
                        tools
                        actions
                    }
                    .frame(width: wide ? min(200, geometry.size.width * 0.31) : nil)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
        }
        .background(Color(white: 0.07).ignoresSafeArea())
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onAppear { UsageReporter.shared.track("court_marking_opened") }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .task { await loadClip() }
        .task(id: requested) { await loadRequestedFrame() }
        .onChange(of: gestureInProgress) { _, active in if !active { drag = nil } }
        .sensoryFeedback(.selection, trigger: corners.count)
    }

    private var header: some View {
        ZStack {
            Text("Mark court").font(.headline).accessibilityAddTraits(.isHeader)
            HStack {
                Button {
                    UsageReporter.shared.track("court_marking_skipped")
                    onSkip?()
                    dismiss()
                } label: {
                    // The whole 44 pt square takes the tap, not just the word.
                    Text(onSkip == nil ? "Cancel" : "Skip")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                Spacer()
            }
        }
        .frame(height: 44)
        .padding(.horizontal, 4)
    }

    /// The next step, beside a mini court that shows which corner it is ("near" is the end nearest
    /// the camera, at the bottom), the ones marked, and, when they can't be the court, those in the
    /// error colour. Sideways, where the guide is a narrow column, the court sits above the words.
    private func guide(wide: Bool) -> some View {
        let count = current ? corners.count : 0
        let layout = wide
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        return layout {
            MiniCourt(states: (0..<4).map { index in
                index < count ? (issue == nil ? .done : .problem) : index == count ? .active : .pending
            })
            .frame(width: 72, height: 44)
            .accessibilityHidden(true)
            guideText(count: count)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(wide ? 7 : 8)
        .background(.white.opacity(0.08), in: .rect(cornerRadius: 9))
        .accessibilityElement(children: .combine)
    }

    private func guideText(count: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("OUTER CORNERS").font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("\(count)/4").font(.system(.caption2, design: .monospaced)).foregroundStyle(.orange)
            }
            Text(issue == nil
                 ? (count == 4 ? "Review the outline" : "\(count + 1). \(CourtMarking.cornerNames[count].capitalized) corner")
                 : "Check the corners")
                .font(.subheadline.weight(.semibold))
            Text(issue ?? (count == 4 ? "Drag to adjust. Save only if the camera angle stays fixed."
                           : outside ? "The dashed edge shows what’s outside the picture."
                           : count == 0 ? "Vantage measures the game from these corners. Start at the end nearest the camera."
                           : "Tap where the two outer lines meet."))
                .font(.caption).foregroundStyle(issue == nil ? Color.secondary : Color.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tools: some View {
        HStack(spacing: 0) {
            tool("minus", label: "Zoom out", enabled: current && zoom > 1) { setZoom(zoom - 0.5) }
            Button { setZoom(1) } label: {
                Text("\(Double(zoom).formatted(.number.precision(.fractionLength(0...1))))×")
                    .font(.system(.caption, design: .monospaced)).frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Reset zoom")
            .disabled(!current || zoom == 1)
            tool("plus", label: "Zoom in", enabled: current && zoom < 4) { setZoom(zoom + 0.5) }
            tool("hand.raised", label: "Pan", enabled: current && zoom > 1, selected: panning) { panning.toggle() }
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain)
        .background(.white.opacity(0.08), in: .rect(cornerRadius: 9))
    }

    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) { secondaryActions; saveButton }
            VStack(spacing: 1) { HStack(spacing: 3) { secondaryActions }; saveButton }
        }
    }

    private var secondaryActions: some View {
        HStack(spacing: 0) {
            tool("arrow.uturn.backward", label: "Undo", enabled: current && !history.isEmpty) {
                if let previous = history.popLast() { corners = previous }
            }
            Menu {
                Button(outside ? "Hide extra margin" : "Show extra margin", systemImage: "crop") {
                    outside.toggle(); setZoom(1)
                }
                Button("Reset pins", systemImage: "arrow.counterclockwise", role: .destructive) {
                    history.append(corners); corners.removeAll()
                }
                .disabled(corners.isEmpty)
            } label: {
                Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .disabled(!current)
            .accessibilityLabel("Marking options")
        }
        .buttonStyle(.plain)
    }

    private var saveButton: some View {
        Button {
            guard let calibration, issue == nil else { return }
            onSave(calibration)
            dismiss()
        } label: {
            Text("Save corners").font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 6)
                .foregroundStyle(Color.black)
                .background(Color(red: 1, green: 0.70, blue: 0.52), in: .rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .disabled(calibration == nil || issue != nil)
        .opacity(calibration == nil || issue != nil ? 0.45 : 1)
        .accessibilityHint("Use these corners for the entire clip. Only save if the camera stays fixed during play.")
    }

    private func tool(_ symbol: String, label: String, enabled: Bool = true, selected: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .foregroundStyle(selected ? Color.orange : Color.white)
                .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var canvas: some View {
        GeometryReader { proxy in
            if let frame {
                let margin = outside ? CourtHomography.cornerMargin(width: frame.size.width, height: frame.size.height) : 0
                let layout = CourtFrameLayout(pixels: frame.size, viewport: proxy.size, margin: margin, zoom: zoom, pan: pan)
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(Color(white: 0.14)).frame(width: layout.canvas.width, height: layout.canvas.height)
                        .position(x: layout.canvas.midX, y: layout.canvas.midY)
                    Image(decorative: frame.image, scale: 1).resizable()
                        .frame(width: layout.image.width, height: layout.image.height)
                        .overlay { if outside { FrameEdge() } }
                        .position(x: layout.image.midX, y: layout.image.midY)
                    if current {
                        outline(layout)
                        if let index = drag?.index, corners.indices.contains(index) {
                            Loupe(image: frame.image, point: layout.position(of: corners[index]), origin: layout.image.origin,
                                  scale: layout.scale, bounds: proxy.size)
                        }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .contentShape(.rect)
                .gesture(canvasGesture(layout))
                .accessibilityLabel("Video frame")
                .accessibilityValue("\(current ? corners.count : 0) of 4 corners marked")
            }
        }
        .background(Color(white: 0.025))
        .overlay {
            if let error { Text(error).font(.callout).padding(10).background(.black.opacity(0.9), in: .rect(cornerRadius: 8)) }
            else if !current { ProgressView().tint(.white).padding(9).background(.black.opacity(0.72), in: .circle) }
        }
        .clipped()
        .clipShape(.rect(cornerRadius: 9))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in drag = nil }
    }

    private func outline(_ layout: CourtFrameLayout) -> some View {
        let points = corners.map(layout.position)
        let color = issue == nil ? Color(red: 1, green: 0.70, blue: 0.52) : Color.red
        return ZStack(alignment: .topLeading) {
            if points.count > 1 {
                let path = Path {
                    $0.addLines(points)
                    if points.count == 4 { $0.closeSubpath() }
                }
                path.fill(points.count == 4 ? color.opacity(0.13) : .clear)
                path.stroke(color, style: StrokeStyle(lineWidth: 2, lineJoin: .round, dash: issue == nil ? [] : [5, 4]))
            }
            ForEach(points.indices, id: \.self) { index in
                CornerMark(number: index + 1, active: drag?.index == index).position(points[index])
                    .accessibilityLabel("Corner \(index + 1), \(CourtMarking.cornerNames[index])")
                    .accessibilityAction(named: Text("Move left")) { nudge(index, dx: -2, dy: 0, layout: layout) }
                    .accessibilityAction(named: Text("Move right")) { nudge(index, dx: 2, dy: 0, layout: layout) }
                    .accessibilityAction(named: Text("Move up")) { nudge(index, dx: 0, dy: -2, layout: layout) }
                    .accessibilityAction(named: Text("Move down")) { nudge(index, dx: 0, dy: 2, layout: layout) }
            }
        }
        .allowsHitTesting(false)
    }

    private func nudge(_ index: Int, dx: Double, dy: Double, layout: CourtFrameLayout) {
        guard current, corners.indices.contains(index) else { return }
        history.append(corners)
        let point = corners[index]
        corners[index] = layout.pixel(at: layout.position(of: PixelPoint(x: point.x + dx, y: point.y + dy)))
    }

    private func canvasGesture(_ layout: CourtFrameLayout) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($gestureInProgress) { _, active, _ in active = true }
            .onChanged { value in
                guard current, layout.scale > 0 else { return }
                if drag == nil {
                    if panning { drag = .pan(origin: pan) }
                    else if let index = nearest(to: value.startLocation, layout: layout) {
                        let pin = layout.position(of: corners[index])
                        history.append(corners)
                        drag = .mark(index: index, offset: CGPoint(x: pin.x - value.startLocation.x, y: pin.y - value.startLocation.y))
                    } else if corners.count < 4, layout.canvas.insetBy(dx: -0.5, dy: -0.5).contains(value.startLocation) {
                        history.append(corners)
                        corners.append(layout.pixel(at: value.location))
                        drag = .mark(index: corners.count - 1, offset: .zero)
                    } else { drag = .ignored }
                }
                switch drag {
                case .pan(let origin):
                    pan = CGPoint(
                        x: layout.travel.width > 0
                            ? CourtFrameLayout.clampPan(origin.x + value.translation.width / layout.travel.width) : 0,
                        y: layout.travel.height > 0
                            ? CourtFrameLayout.clampPan(origin.y + value.translation.height / layout.travel.height) : 0)
                case .mark(let index, let offset):
                    if corners.indices.contains(index) {
                        corners[index] = layout.pixel(at: CGPoint(x: value.location.x + offset.x, y: value.location.y + offset.y))
                    }
                default: break
                }
            }
            .onEnded { _ in drag = nil }
    }

    private func nearest(to point: CGPoint, layout: CourtFrameLayout) -> Int? {
        var nearest: Int?
        var reach: CGFloat = corners.count < 4 ? 14 : 22
        for index in corners.indices {
            let pin = layout.position(of: corners[index])
            let distance = hypot(pin.x - point.x, pin.y - point.y)
            if distance <= reach { reach = distance; nearest = index }
        }
        return nearest
    }

    private func filmstrip(_ clip: CourtFrameSource.Clip) -> some View {
        let time = requested ?? clip.start
        let fraction = CGFloat((time - clip.start) / (clip.end - clip.start))
        let shownTime = current ? frame?.time ?? time : time
        let centiseconds = Int((max(0, shownTime) * 100).rounded(.down))
        let timestamp = "\(Format.duration(Double(centiseconds / 100))).\(String(format: "%02d", centiseconds % 100))"
        return HStack(spacing: 3) {
            tool("backward.frame", label: "Previous frame", enabled: time > clip.start) { step(-1) }
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("CHOOSE FRAME").foregroundStyle(.secondary)
                    Spacer()
                    Text(timestamp)
                        .foregroundStyle(.orange)
                }
                .font(.system(.caption2, design: .monospaced))
                GeometryReader { proxy in
                    HStack(spacing: 1) {
                        ForEach(0..<7) { index in
                            Color(white: 0.13).overlay {
                                if thumbnails.indices.contains(index), let image = thumbnails[index] {
                                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                                }
                            }.clipped()
                        }
                    }
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Color.orange).frame(width: 2)
                            .offset(x: max(0, (proxy.size.width - 2) * fraction))
                            .allowsHitTesting(false)
                    }
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        let fraction = Double(min(1, max(0, value.location.x / max(1, proxy.size.width))))
                        select(clip.start + (clip.end - clip.start) * fraction)
                    })
                }
                .frame(height: 32)
                .clipShape(.rect(cornerRadius: 4))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Choose frame")
            .accessibilityValue(Format.duration(time))
            .accessibilityAdjustableAction { direction in
                if direction == .increment { select(time + max(clip.step, 1)) }
                else if direction == .decrement { select(time - max(clip.step, 1)) }
            }
            tool("forward.frame", label: "Next frame", enabled: time < clip.end) { step(1) }
        }
    }

    private func setZoom(_ value: CGFloat) {
        zoom = min(4, max(1, value))
        if zoom == 1 { pan = .zero; panning = false }
    }

    private func step(_ direction: Double) {
        guard let clip else { return }
        let base = current ? frame?.time : requested
        select((base ?? clip.start) + direction * clip.step)
    }

    private func select(_ time: Double) {
        guard let clip else { return }
        let next = min(clip.end, max(clip.start, time))
        guard requested != next else { return }
        if current, let frame { drafts[frame.time] = Draft(points: corners, history: history) }
        error = nil
        drag = nil
        requested = next
    }

    private func loadClip() async {
        do {
            let meta = try await source.clip()
            guard !Task.isCancelled else { return }
            clip = meta
            let start = initial?.frameTime.flatMap { $0.isFinite ? $0 : nil } ?? meta.start
            let selection = min(meta.end, max(meta.start, start))
            initialRequest = selection
            select(selection)
            thumbnails = await source.thumbnails(in: meta, count: 7)
        } catch {
            if !Task.isCancelled { self.error = "This video's frames couldn't be read." }
        }
    }

    private func loadRequestedFrame() async {
        guard let seconds = requested else { return }
        do {
            // Coalesce fast scrubbing. The previous frame remains visible but isn't editable.
            if frame != nil { try await Task.sleep(for: .milliseconds(45)) }
            let next = try await source.frame(at: seconds)
            guard !Task.isCancelled, requested == seconds else { return }
            if let draft = drafts[next.time] {
                corners = draft.points
                history = draft.history
            } else if seconds == initialRequest, let initial, initial.width == next.image.width, initial.height == next.image.height {
                corners = initial.corners
                history = []
                outside = corners.contains { $0.x < 0 || $0.y < 0 || $0.x >= next.size.width || $0.y >= next.size.height }
            } else {
                corners = []
                history = []
            }
            frame = next
            loadedRequest = seconds
        } catch {
            if !Task.isCancelled, requested == seconds { self.error = "Couldn't load this frame. Choose another time." }
        }
    }
}
