import SwiftUI
import VantageKit

/// The replay's position in the game: a bar with each rally marked on it, filled up to now, that
/// jumps where it's touched and follows a drag. VoiceOver sees an ordinary slider.
struct ReplayScrubber: View {
    let player: ReplayPlayer
    @State private var wasPlaying = false
    /// A gesture state, so it goes back to false when a drag is cancelled (a system swipe, an alert,
    /// the app leaving) as well as when it ends: playback paused for the drag then resumes.
    @GestureState private var dragging = false

    var body: some View {
        let duration = player.duration
        let progress = min(1, max(0, player.time / duration))
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Colors.track)
                    .frame(height: Theme.Size.progressBar)
                ForEach(player.timeline.replay.rallies) { rally in
                    let start = rally.startS / duration * width
                    let length = max(3, (rally.endS - rally.startS) / duration * width)
                    Capsule().fill(Theme.Colors.accentMuted)
                        .frame(width: length, height: Theme.Size.progressBar)
                        .offset(x: start)
                }
                Capsule().fill(Theme.Colors.accent)
                    .frame(width: max(Theme.Size.progressBar, progress * width), height: Theme.Size.progressBar)
                Circle()
                    .fill(Theme.Colors.sliderThumb)
                    .overlay { Circle().stroke(Theme.Colors.hairline, lineWidth: Theme.Size.hairline) }
                    .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
                    .frame(width: dragging ? 26 : 22, height: dragging ? 26 : 22)
                    .offset(x: progress * width - (dragging ? 13 : 11))
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .updating($dragging) { _, state, _ in state = true }
                .onChanged { value in
                    player.seek(to: min(1, max(0, value.location.x / max(width, 1))) * duration)
                })
        }
        .frame(height: Theme.Size.minTouch)
        .animation(.snappy(duration: 0.15), value: dragging)
        .onChange(of: dragging) { _, isDragging in
            if isDragging {
                wasPlaying = player.playing
                if wasPlaying { player.pause() }
            } else {
                // Dragged to the end, it stops there: playing on would start over from the first rally.
                if wasPlaying, !player.atEnd { player.togglePlay() }
                wasPlaying = false
            }
        }
        .accessibilityRepresentation {
            Slider(value: Binding(get: { player.time }, set: { player.seek(to: $0) }), in: 0...duration) {
                Text("Position in replay")
            }
            .accessibilityValue("\(Format.duration(player.time)) of \(Format.duration(duration))")
        }
    }
}

/// Where the rally under way has got to: "Rally 3 of 8 · 14 shots" and a dot for each of its shots
/// over the net, filled once the ball has crossed. Between rallies it names the next one.
struct ShotStrip: View {
    let player: ReplayPlayer

    @Environment(\.dynamicTypeSize) private var typeSize

    /// More dots than this don't fit the phone's width; the rest are summed up.
    private static let maxDots = 22

    var body: some View {
        let timeline = player.timeline
        let rallies = timeline.replay.rallies
        let shots = timeline.shots(at: player.time)
        let next = rallies.first { $0.startS > player.time }
        // At accessibility sizes the rally and the time each get the full width, so "Next · rally 3
        // of 8" isn't cut short beside the clock.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Spacing.m))
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            layout {
                Text(heading(shots: shots, next: next, count: rallies.count))
                    .monoLabel()
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text("\(Format.duration(player.time)) / \(Format.duration(player.duration))")
                    .font(Theme.Fonts.label)
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .accessibilityHidden(true)
            }
            if let shots, !shots.crossings.isEmpty {
                dots(shots)
            } else {
                // In a rally with no crossing tracked, rather than "between points".
                Text(shots != nil ? "No shots tracked in this rally"
                     : rallies.isEmpty ? "Press play to watch where players moved."
                     : next == nil ? "No more rallies" : "Players reset for the next point")
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
        }
        .frame(minHeight: Theme.Size.minTouch)
        .accessibilityElement(children: .combine)
    }

    private func heading(shots: ReplayTimeline.ShotProgress?, next: MatchReplay.Rally?, count: Int) -> String {
        if let shots { return "Rally \(shots.rally.id) of \(count)" }
        if let next { return "Next · rally \(next.id) of \(count)" }
        return count == 0 ? "No rallies detected" : "After the last rally"
    }

    private func dots(_ shots: ReplayTimeline.ShotProgress) -> some View {
        let total = shots.crossings.count
        let shown = min(total, Self.maxDots)
        return HStack(spacing: 5) {
            ForEach(0..<shown, id: \.self) { index in
                Circle()
                    .fill(index < shots.crossed ? Theme.Colors.accent : Theme.Colors.track)
                    .frame(width: Theme.Size.dot, height: Theme.Size.dot)
                    .scaleEffect(index == shots.crossed - 1 ? 1.35 : 1)
            }
            if total > shown {
                Text("+\(total - shown)").font(Theme.Fonts.label).foregroundStyle(Theme.Colors.inkSecondary)
            }
            Text("Shot \(max(1, shots.crossed)) of \(total)")
                .font(Theme.Fonts.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.inkSecondary)
                .padding(.leading, Theme.Spacing.xs)
        }
        .animation(.snappy(duration: 0.2), value: shots.crossed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Shot \(max(1, shots.crossed)) of \(total)")
    }
}

/// Play or pause between the previous and next rally, and the speed.
struct ReplayTransport: View {
    let player: ReplayPlayer

    var body: some View {
        let timeline = player.timeline
        HStack(spacing: Theme.Spacing.m) {
            speed
            Spacer(minLength: 0)
            step(.previous, enabled: timeline.jumpTarget(.previous, from: player.time) != nil)
            Button {
                if !player.playing { UsageReporter.shared.track("replay_played") }
                player.togglePlay()
            } label: {
                Image(systemName: player.playing ? "pause.fill" : "play.fill")
                    .font(Theme.Fonts.title)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: Theme.Size.playButton, height: Theme.Size.playButton)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.Colors.surface)
            .background(Theme.Colors.ink, in: .circle)
            .accessibilityLabel(player.playing ? "Pause replay" : "Play replay")
            step(.next, enabled: timeline.jumpTarget(.next, from: player.time) != nil)
            Spacer(minLength: 0)
            // Balances the speed menu, so play stays centred.
            Color.clear.frame(width: Theme.Size.minTouch + Theme.Spacing.l, height: 1)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func step(_ direction: ReplayTimeline.JumpDirection, enabled: Bool) -> some View {
        Button {
            player.jump(direction)
        } label: {
            Image(systemName: direction == .previous ? "backward.end.fill" : "forward.end.fill")
                .font(Theme.Fonts.headline)
                .frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Theme.Colors.ink : Theme.Colors.inkTertiary)
        .disabled(!enabled)
        .accessibilityLabel(direction == .previous ? "Previous rally" : "Next rally")
    }

    private var speed: some View {
        Menu {
            ForEach(ReplayPlayer.speeds, id: \.self) { rate in
                Button {
                    player.setSpeed(rate)
                } label: {
                    if rate == player.speed {
                        Label(Self.label(rate), systemImage: "checkmark")
                    } else {
                        Text(Self.label(rate))
                    }
                }
            }
        } label: {
            Text(Self.label(player.speed))
                .font(Theme.Fonts.button)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.ink)
                .frame(minWidth: Theme.Size.minTouch + Theme.Spacing.l, minHeight: Theme.Size.minTouch)
                .background(Theme.Colors.track, in: .capsule)
        }
        .accessibilityLabel("Playback speed")
        .accessibilityValue(Self.label(player.speed))
    }

    static func label(_ rate: Double) -> String { rate == 1 ? "1×" : String(format: "%g×", rate) }
}

/// The camera views, as the You/Opponent switch looks: a track with the chosen one raised. None is
/// chosen once the camera has been turned by hand.
struct ReplayViewPicker: View {
    let selection: ReplayView3D?
    let choose: (ReplayView3D) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            ForEach(ReplayView3D.allCases) { view in
                Button { choose(view) } label: { segment(view) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(view.spokenTitle)
                    .accessibilityAddTraits(selection == view ? .isSelected : [])
            }
        }
        .padding(Theme.Spacing.xs)
        .background(Theme.Colors.track, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .animation(.snappy(duration: 0.2), value: selection)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func segment(_ view: ReplayView3D) -> some View {
        let chosen = selection == view
        return Text(view.title)
            .font(Theme.Fonts.fieldLabel)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(chosen ? Theme.Colors.ink : Theme.Colors.inkSecondary)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.minTouch - Theme.Spacing.s)
            .background {
                if chosen {
                    RoundedRectangle(cornerRadius: Theme.Radius.segment, style: .continuous)
                        .fill(Theme.Colors.segmentSelected)
                }
            }
            .contentShape(.rect)
    }
}
