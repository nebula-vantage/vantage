import SwiftUI
import VantageKit

/// The game's video with the detection overlays, in a rounded card: tap it to play or pause, or
/// use the row under it to scrub, see the time and slow it down for a closer look. The
/// ball-tracked trust signal is a badge on the video. With the court marked, only people on or
/// beside the court are boxed, as on the web: spectators and line judges aren't players.
struct GameVideoCard: View {
    let run: AnalysisRun
    let videoURL: URL
    let detectionsURL: URL
    let trackedFraction: Double?
    var court: CourtCalibration? = nil
    /// Set by the screen to play from a moment (a rally, a landing spot).
    var seek: VideoSeek? = nil

    /// Created once in `.task`, not in `init`: the parent rebuilds this view often (toggle taps,
    /// import progress), and each init would otherwise build and drop a whole AVPlayer.
    @State private var controller: PlaybackController?
    @State private var timeline: DetectionTimeline?
    /// Where the scrubber is while it's being dragged.
    @State private var scrubTime: Double?
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var trackedText: String { "\(Format.percent(trackedFraction)) of frames tracked" }

    var body: some View {
        VStack(spacing: 0) {
            if let controller {
                video(controller)
                controls(controller)
            } else {
                Theme.Colors.videoBackground.aspectRatio(run.videoAspectRatio, contentMode: .fit)
            }
        }
        .background(Theme.Colors.videoBackground)
        .clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .modifier(FitsScreenHeight(enabled: verticalSizeClass == .compact))
        .task(id: court) {
            if controller == nil { controller = PlaybackController(url: videoURL) }
            await loadTimeline()
        }
        .onChange(of: seek) { _, request in
            guard let request, let controller else { return }
            controller.seek(to: request.time)
            if !controller.isPlaying { controller.togglePlay() }
        }
        // Pause only: the screen comes back after debug playback, so the controller must stay live.
        .onDisappear { controller?.player.pause() }
    }

    private func video(_ controller: PlaybackController) -> some View {
        OverlayVideo(player: controller.player, timeline: timeline, options: OverlayOptions(),
                     aspectRatio: run.videoAspectRatio, paused: !controller.isPlaying)
            .overlay {
                if !controller.isPlaying {
                    Image(systemName: "play.fill")
                        .font(Theme.Fonts.title)
                        .foregroundStyle(Theme.Colors.videoBackground)
                        .frame(width: Theme.Size.playButton, height: Theme.Size.playButton)
                        .background(Theme.Colors.headingOnDark, in: .circle)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                badge(trackedText, color: Theme.Colors.positiveOnDark)
                    .padding(Theme.Spacing.m)
            }
            // Chrome drawn over the video stops growing before it covers the picture; VoiceOver
            // still reads the full text.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .contentShape(.rect)
            .onTapGesture { controller.togglePlay() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(controller.isPlaying ? "Pause video" : "Play video")
            .accessibilityValue(trackedText)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { controller.togglePlay() }
    }

    /// Play or pause, a scrubber, the time and the speed, on the card's dark panel as on the web's
    /// replay.
    private func controls(_ controller: PlaybackController) -> some View {
        let time = scrubTime ?? controller.currentTime
        let length = controller.duration > 0 ? controller.duration : run.durationSeconds
        return HStack(spacing: Theme.Spacing.s) {
            Button { controller.togglePlay() } label: {
                Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
            }
            .accessibilityLabel(controller.isPlaying ? "Pause" : "Play")
            Slider(value: Binding(
                get: { time },
                set: { value in
                    scrubTime = value
                    controller.seek(to: value, precise: false)
                }), in: 0...max(length, 0.01)) { editing in
                if !editing, let scrubTime {
                    controller.seek(to: scrubTime, precise: true)
                    self.scrubTime = nil
                }
            }
            .tint(Theme.Colors.accent)
            .accessibilityLabel("Position in video")
            .accessibilityValue("\(Format.duration(time)) of \(Format.duration(length))")
            Text("\(Format.duration(time)) / \(Format.duration(length))")
                .font(Theme.Fonts.label)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.inkOnDark)
                .lineLimit(1)
                .fixedSize()
                .accessibilityHidden(true)
            Menu {
                ForEach(PlaybackController.rates, id: \.self) { rate in
                    Button { controller.setRate(rate) } label: {
                        if rate == controller.rate {
                            Label(rateLabel(rate), systemImage: "checkmark")
                        } else {
                            Text(rateLabel(rate))
                        }
                    }
                }
            } label: {
                Text(rateLabel(controller.rate))
                    .font(Theme.Fonts.label)
                    .monospacedDigit()
                    .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
            }
            .accessibilityLabel("Playback speed")
            .accessibilityValue(rateLabel(controller.rate))
        }
        .foregroundStyle(Theme.Colors.headingOnDark)
        .padding(.horizontal, Theme.Spacing.s)
        // Like the badges, the row stops growing before it crowds the scrubber out.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func rateLabel(_ rate: Float) -> String { rate == 1 ? "1×" : String(format: "%g×", rate) }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(Theme.Fonts.label)
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, Theme.Spacing.xs)
            .background(Theme.Colors.scrim, in: .rect(cornerRadius: Theme.Radius.badge))
    }

    private func loadTimeline() async {
        let url = detectionsURL
        let court = court
        // Without detections the video still plays, just without overlays.
        timeline = try? await Task.detached(priority: .userInitiated) {
            var frames = try DetectionTimeline.load(url)
            if let court, let homography = try? CourtHomography(calibration: court) {
                frames = frames.map { frame in
                    FrameDetections(timeSeconds: frame.timeSeconds, width: frame.width, height: frame.height,
                                    inferenceMilliseconds: frame.inferenceMilliseconds,
                                    detections: frame.detections.filter {
                                        $0.classID != DetectionClass.player || homography.standsNearCourt(box: $0.box)
                                    })
                }
            }
            return DetectionTimeline(frames: frames)
        }.value
    }
}

/// A request to play the video from a moment; a new one each time, so the same moment can be
/// asked for twice.
struct VideoSeek: Equatable {
    let id = UUID()
    let time: Double
}

/// Held sideways, a full-width video is taller than the screen, putting Play and the badges below
/// it. In a compact height the card instead fits the screen's height, keeping the video's shape,
/// centred.
private struct FitsScreenHeight: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content
                .containerRelativeFrame(.vertical) { height, _ in max(0, height - 2 * Theme.Spacing.xl) }
                .frame(maxWidth: .infinity)
        } else {
            content
        }
    }
}
