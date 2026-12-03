import os
import SwiftUI
import VantageKit

/// The game's video with the detection overlays, in a rounded card: tap it to play or pause. Its
/// controls (play, a scrubber, the time, the speed, to slow it down for a closer look, and a switch
/// for the boxes and the ball's trail, to see footwork and contact clean) float over the bottom of
/// the picture in Liquid Glass and fade out three seconds into playback, so the boxes stay in
/// view; a tap brings them back, and pausing, scrubbing or VoiceOver keeps them.
/// The ball-tracked trust signal is a badge on the video. With the court marked, only people on
/// or beside the court are boxed, as on the web: spectators and line judges aren't players.
struct GameVideoCard: View {
    let run: AnalysisRun
    let videoURL: URL
    let detectionsURL: URL
    /// The overlay saved when the analysis finished (`PlaybackTrack`), made from the detections
    /// the first time an older game is opened.
    let playbackURL: URL
    let trackedFraction: Double?
    var court: CourtCalibration?
    /// Set by the screen to play from a moment (a rally, a landing spot).
    var seek: VideoSeek?

    /// Created once in `.task`, not in `init`: the parent rebuilds this view often (toggle taps,
    /// import progress), and each init would otherwise build and drop a whole AVPlayer.
    @State private var controller: PlaybackController?
    @State private var timeline: DetectionTimeline?
    /// Where the scrubber is while it's being dragged.
    @State private var scrubTime: Double?
    /// The controls fade out during playback; each touch of the video or its controls counts
    /// again from three seconds.
    @State private var controlsHidden = false
    @State private var touches = 0
    /// Whether most of the video is on screen: scrolled partly under the toolbar, its floating
    /// controls would pile up under the toolbar's own glass buttons, so they step aside.
    @State private var mostlyOnScreen = true
    /// Whether the boxes and the ball's trail are drawn over the video. Remembered from game to
    /// game and across launches.
    @AppStorage("showsVideoOverlay") private var showsOverlay = true
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var trackedText: String { "\(Format.percent(trackedFraction)) of frames tracked" }

    var body: some View {
        Group {
            if let controller {
                video(controller)
                    .overlay(alignment: .bottom) {
                        if !controlsHidden && mostlyOnScreen {
                            controls(controller)
                                .transition(.opacity.combined(with: .offset(y: reduceMotion ? 0 : 8)))
                        }
                    }
                    .onScrollVisibilityChange(threshold: 0.8) { visible in
                        withAnimation(.easeOut(duration: 0.2)) { mostlyOnScreen = visible }
                    }
                    .task(id: autoHide(controller)) { await hideControlsLater(autoHide(controller)) }
            } else {
                Theme.Colors.videoBackground.aspectRatio(run.videoAspectRatio, contentMode: .fit)
            }
        }
        .background(Theme.Colors.videoBackground)
        .clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
        // A portrait video at full width is taller than the screen, its controls below the fold:
        // no taller than `videoMaxHeight`, narrower instead, centred.
        .frame(maxWidth: verticalSizeClass == .compact ? nil : Theme.Size.videoMaxHeight * run.videoAspectRatio)
        .frame(maxWidth: verticalSizeClass == .compact ? nil : .infinity)
        .modifier(FitsScreenHeight(enabled: verticalSizeClass == .compact))
        .task(id: court) {
            if controller == nil { controller = PlaybackController(url: videoURL) }
            await loadTimeline()
        }
        .onChange(of: seek) { _, request in
            guard let request, let controller else { return }
            controller.seek(to: request.time)
            if !controller.isPlaying { controller.togglePlay() }
            touches += 1
        }
        // Pause only: the screen comes back after debug playback, so the controller must stay live.
        .onDisappear { controller?.player.pause() }
    }

    private func video(_ controller: PlaybackController) -> some View {
        // The overlay keeps drawing while scrubbing and until a seek lands.
        OverlayVideo(player: controller.player, timeline: timeline, options: overlayOptions,
                     aspectRatio: run.videoAspectRatio,
                     paused: !controller.isPlaying && scrubTime == nil && !controller.isSeeking)
            .overlay {
                if !controller.isPlaying && mostlyOnScreen {
                    Image(systemName: "play.fill")
                        .font(Theme.Fonts.title)
                        .foregroundStyle(Theme.Colors.headingOnDark)
                        .frame(width: Theme.Size.playButton, height: Theme.Size.playButton)
                        .glass(in: .circle, tint: Theme.Colors.videoGlass, fallback: Theme.Colors.scrim)
                        .environment(\.colorScheme, .dark)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .topTrailing) {
                VideoBadge(text: trackedText, color: Theme.Colors.positiveOnDark)
                    .padding(Theme.Spacing.m)
            }
            // Chrome drawn over the video stops growing before it covers the picture; VoiceOver
            // still reads the full text.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .contentShape(.rect)
            .onTapGesture {
                // While the controls are faded out, the first tap only brings them back.
                if controlsHidden {
                    withAnimation(.easeOut(duration: 0.2)) { controlsHidden = false }
                } else {
                    if !controller.isPlaying { UsageReporter.shared.track("video_played") }
                    controller.togglePlay()
                }
                touches += 1
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(controller.isPlaying ? "Pause video" : "Play video")
            .accessibilityValue(trackedText)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { controller.togglePlay() }
    }

    /// Play or pause, then a scrubber, the time and the speed, floating in glass over the bottom
    /// of the video: dark glass in either appearance, since it sits on the picture.
    private func controls(_ controller: PlaybackController) -> some View {
        let time = scrubTime ?? controller.currentTime
        let length = controller.duration > 0 ? controller.duration : run.durationSeconds
        return GlassGroup(spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                Button {
                    if !controller.isPlaying { UsageReporter.shared.track("video_played") }
                    controller.togglePlay()
                    touches += 1
                } label: {
                    Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glass(in: .circle, tint: Theme.Colors.videoGlass, interactive: true, fallback: Theme.Colors.scrim)
                .accessibilityLabel(controller.isPlaying ? "Pause" : "Play")
                scrubber(controller, time: time, length: length)
            }
        }
        .foregroundStyle(Theme.Colors.headingOnDark)
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, Theme.Spacing.s)
        .padding(.bottom, Theme.Spacing.s)
        // Like the badges, the controls stop growing before they crowd the scrubber out.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func scrubber(_ controller: PlaybackController, time: Double, length: Double) -> some View {
        // swiftlint:disable:next accessibility_trait_for_button - its tap only keeps stray touches off the video
        HStack(spacing: Theme.Spacing.s) {
            Slider(value: Binding(
                get: { time },
                set: { value in
                    scrubTime = value
                    controller.seek(to: value, precise: false)
                }), in: 0...max(length, 0.01)) { editing in
                if !editing, let scrubTime {
                    UsageReporter.shared.track("video_scrubbed")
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
                .foregroundStyle(Theme.Colors.headingOnDark)
                .lineLimit(1)
                .fixedSize()
                .accessibilityHidden(true)
            Menu {
                ForEach(PlaybackController.rates, id: \.self) { rate in
                    Button {
                        if rate != controller.rate {
                            UsageReporter.shared.track("playback_speed_changed", props: ["rate": rateLabel(rate)])
                        }
                        controller.setRate(rate)
                        touches += 1
                    } label: {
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
            overlayToggle
        }
        .padding(.leading, Theme.Spacing.m)
        .frame(minHeight: Theme.Size.minTouch)
        .glass(in: .capsule, tint: Theme.Colors.videoGlass, fallback: Theme.Colors.scrim)
        // A touch between the scrubber and the speed shouldn't reach the video under it.
        .contentShape(.capsule)
        .onTapGesture { touches += 1 }
    }

    /// Labels off: confidence numbers and "est." are for judging the detector (Debug playback),
    /// not for watching a game. Without the overlay, nothing is drawn but the picture.
    private var overlayOptions: OverlayOptions {
        OverlayOptions(players: showsOverlay, ball: showsOverlay, trail: showsOverlay, paddles: showsOverlay,
                       ballLabels: false)
    }

    /// Shows or hides the boxes and the ball's trail, beside the speed. Filled while they're
    /// drawn, as the system's captions button is while captions are on.
    private var overlayToggle: some View {
        Button {
            showsOverlay.toggle()
            UsageReporter.shared.track("overlay_toggled", props: ["shown": showsOverlay ? "yes" : "no"])
            touches += 1
        } label: {
            Image(systemName: showsOverlay ? "person.crop.rectangle.fill" : "person.crop.rectangle")
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Boxes and ball trail")
        .accessibilityValue(showsOverlay ? "Shown" : "Hidden")
        .accessibilityAddTraits(.isToggle)
    }

    /// Hides the controls three seconds into playback, unless they're in use or VoiceOver is on.
    private func hideControlsLater(_ state: AutoHide) async {
        guard state.playing, !state.scrubbing, !state.voiceOver else {
            if controlsHidden { withAnimation(.easeOut(duration: 0.2)) { controlsHidden = false } }
            return
        }
        try? await Task.sleep(for: .seconds(3))
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.35)) { controlsHidden = true }
    }

    private func rateLabel(_ rate: Float) -> String { rate == 1 ? "1×" : String(format: "%g×", rate) }

    private func autoHide(_ controller: PlaybackController) -> AutoHide {
        AutoHide(playing: controller.isPlaying, scrubbing: scrubTime != nil, touches: touches, voiceOver: voiceOver)
    }

    /// What decides whether the controls fade: a change restarts the three seconds.
    private struct AutoHide: Equatable {
        let playing: Bool
        let scrubbing: Bool
        let touches: Int
        let voiceOver: Bool
    }

    private func loadTimeline() async {
        let detections = detectionsURL, saved = playbackURL
        let court = court
        #if DEBUG
        let start = ContinuousClock.now
        #endif
        // Without detections the video still plays, just without overlays.
        let loaded = try? await Task.detached(priority: .userInitiated) {
            let timeline = try PlaybackTrack.timeline(detections: detections, saved: saved)
            guard let court, let homography = try? CourtHomography(calibration: court) else { return timeline }
            return timeline.keepingDetections {
                $0.classID != DetectionClass.player || homography.standsNearCourt(box: $0.box)
            }
        }.value
        // The court changed while this loaded, so a newer load (`.task(id: court)`) took over: this
        // one, filtered by the old court, mustn't land after it.
        guard !Task.isCancelled else { return }
        timeline = loaded
        #if DEBUG
        let elapsed = (ContinuousClock.now - start).components
        let milliseconds = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
        Self.log.notice("""
            Overlay of \(run.id.uuidString, privacy: .public) ready in \(milliseconds, format: .fixed(precision: 1), privacy: .public) ms
            """)
        #endif
    }

    #if DEBUG
    /// How long a game's overlay takes to open: `log show --predicate 'subsystem == "Vantage" AND
    /// category == "Playback"'` on the Simulator.
    private static let log = Logger(subsystem: "Vantage", category: "Playback")
    #endif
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
