import SwiftUI
import VantageKit

enum ShareCardStyle: String, CaseIterable {
  case card = "Card"
  case story = "Story"
  case sticker = "Sticker"
}

/// What the stats image shows. A measured game leads with the Game summary's numbers (rallies, the
/// longest rally and the ball's projected speed) and the video's length; a clip without match
/// estimates shows its length and how much of it had the ball tracked.
struct ShareMetrics {
  struct Metric: Equatable {
    let value: String
    var unit: String?
    let label: String
  }

  let metrics: [Metric]
  /// Whether the numbers are match estimates (rallies and the rest), not just the clip's own.
  let hasEstimates: Bool

  init(run: AnalysisRun, stats: GameStats?) {
    self.init(duration: run.durationSeconds, tracked: run.ballTrackedFraction(with: stats), stats: stats)
  }

  init(duration: Double?, tracked: Double?, stats: GameStats?) {
    let length = Metric(value: Format.duration(duration), label: "Video length")
    // A recap shows what was measured: no rally count of 0 (nothing anyone wants to post), and no
    // "0 shots" longest rally for a rally the trained model found by sound with no tracked crossing.
    var estimates: [Metric] = []
    if let stats, stats.quality.status != .insufficientEvidence, stats.quality.observedFrames > 0 {
      if stats.rallyCount > 0 {
        estimates.append(Metric(value: Format.count(stats.rallyCount), label: stats.rallyCount == 1 ? "Rally" : "Rallies"))
        if stats.longestRally > 0 {
          estimates.append(Metric(value: Format.count(stats.longestRally), unit: "shots", label: "Longest rally"))
        }
      }
      if let speed = stats.avgBallSpeedKmh {
        estimates.append(Metric(value: Format.speed(speed), unit: Format.kmh, label: "Projected speed"))
      }
    }
    // Nothing measured to show: the clip's own length and tracking.
    guard !estimates.isEmpty else {
      hasEstimates = false
      metrics = [
        length,
        Metric(value: Format.percent(tracked.flatMap { (0...1).contains($0) ? $0 : nil }), label: "Frames tracked"),
      ]
      return
    }
    hasEstimates = true
    metrics = estimates + [length]
  }

  /// For VoiceOver: "8 rallies, longest rally 14 shots, projected speed 28 km/h, video length 3:00".
  var summary: String {
    metrics.map { metric in
      let value = [metric.value, metric.unit].compactMap { $0 }.joined(separator: " ")
      return metric.label == "Rallies" || metric.label == "Rally"
        ? "\(value) \(metric.label.lowercased())" : "\(metric.label.lowercased()) \(value)"
    }
    .joined(separator: ", ")
  }
}

/// The stats image: a card, a story or a transparent sticker, drawn in the app's own faces
/// (Bricolage Grotesque for the title and numbers, IBM Plex for labels) over the brand panel.
struct StatsShareCard: View {
  let metrics: ShareMetrics
  let style: ShareCardStyle
  private let ink = Color(red: 0.055, green: 0.075, blue: 0.105)
  private var isStory: Bool { style == .story }
  private var isSticker: Bool { style == .sticker }

  /// The faces `Theme.Fonts` registers, at the fixed pixel sizes an exported image needs.
  private enum Face {
    static let display = "BricolageGrotesque-96ptExtraBold_ExtraBold"
    static let label = "IBMPlexSans-SemiBold"
    static let mono = "IBMPlexMono-Medium"
  }

  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      if !isSticker {
        LinearGradient(
          colors: [Color(red: 0.14, green: 0.195, blue: 0.25), ink], startPoint: .topTrailing,
          endPoint: .bottomLeading)
        CourtMotif()
          .frame(width: isStory ? 345 : 380, height: isStory ? 175 : 190)
          .opacity(isStory ? 0.72 : 0.28)
          .offset(x: isStory ? -7 : 76, y: isStory ? -67 : -12)
      }
      VStack(alignment: .leading, spacing: 0) {
        brand
        if isStory { Spacer() } else { Spacer(minLength: 16) }
        Text("Pickleball recap")
          .font(.custom(Face.display, fixedSize: isStory ? 38 : 44))
          .tracking(-1.4)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
          .padding(.bottom, isStory ? 22 : 16)
        if isStory {
          let rows = stride(from: 0, to: metrics.metrics.count, by: 2).map {
            Array(metrics.metrics[$0..<min($0 + 2, metrics.metrics.count)])
          }
          VStack(alignment: .leading, spacing: 22) {
            ForEach(rows.indices, id: \.self) { row in
              HStack(alignment: .top, spacing: 18) {
                ForEach(rows[row].indices, id: \.self) { index in metric(rows[row][index]) }
                if rows[row].count == 1 { Color.clear.frame(maxWidth: .infinity) }
              }
            }
          }
        } else {
          HStack(alignment: .top, spacing: 15) {
            ForEach(metrics.metrics.indices, id: \.self) { index in metric(metrics.metrics[index]) }
          }
        }
        Spacer(minLength: 16)
        Text(metrics.hasEstimates ? "TRACKING-BASED ESTIMATES  /  NOT AN OFFICIAL SCORE"
                                  : "CLIP SUMMARY  /  MATCH ESTIMATES UNAVAILABLE")
          .font(.custom(Face.mono, fixedSize: isStory ? 9 : 11))
          .tracking(0.8)
          .foregroundStyle(isSticker ? Color.white : Color.white.opacity(0.7))
      }
      .padding(isStory ? 26 : 28)
      .foregroundStyle(.white)
      .shadow(color: isSticker ? .black.opacity(0.85) : .clear, radius: 2, x: 0, y: 1)
    }
    .frame(width: isStory ? 360 : 540, height: isStory ? 640 : (isSticker ? 248 : 285))
    .clipped()
  }

  private var brand: some View {
    HStack {
      Wordmark(onDark: true)
      Spacer()
      Text("MATCH REVIEW")
        .font(.custom(Face.mono, fixedSize: isStory ? 9 : 11))
        .tracking(1.3).foregroundStyle(Theme.Colors.accent)
    }
  }

  private func metric(_ metric: ShareMetrics.Metric) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Capsule().fill(Theme.Colors.accent).frame(width: 16, height: 2)
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(metric.value)
          .font(.custom(Face.display, fixedSize: isStory ? 40 : 34))
          .monospacedDigit()
        if let unit = metric.unit {
          Text(unit)
            .font(.custom(Face.label, fixedSize: isStory ? 13 : 12))
            .foregroundStyle(isSticker ? Color.white : Color.white.opacity(0.73))
        }
      }
      .lineLimit(1).minimumScaleFactor(0.55)
      Text(metric.label)
        .font(.custom(Face.label, fixedSize: 12))
        .foregroundStyle(isSticker ? Color.white : Color.white.opacity(0.73))
        .lineLimit(1).minimumScaleFactor(0.72)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

#Preview("Card") {
  StatsShareCard(metrics: ShareMetrics(duration: 180, tracked: 0.66, stats: .sample), style: .card)
}

#Preview("Story") {
  StatsShareCard(metrics: ShareMetrics(duration: 180, tracked: 0.66, stats: .sample), style: .story)
}

#Preview("Clip only") {
  StatsShareCard(metrics: ShareMetrics(duration: 10, tracked: 0.59, stats: nil), style: .card)
}
