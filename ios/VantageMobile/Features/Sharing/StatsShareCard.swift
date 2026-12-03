import SwiftUI
import VantageKit

enum ShareCardStyle: String, CaseIterable {
  case card = "Card"
  case story = "Story"
  case sticker = "Sticker"
}

struct ShareMetrics {
  let duration: String
  let tracked: String
  let estimates: [(value: String, label: String)]

  init(run: AnalysisRun, stats: GameStats?) {
    duration = Format.duration(run.durationSeconds)
    tracked = Format.percent(
      run.ballTrackedFraction(with: stats).flatMap { (0...1).contains($0) ? $0 : nil })
    if let stats, stats.quality.status != .insufficientEvidence, stats.quality.observedFrames > 0 {
      estimates = [
        (Format.count(stats.rallyCount), "Est. rallies"),
        (Format.count(stats.shotCount), "Est. net crossings"),
      ]
    } else {
      estimates = []
    }
  }

  var summary: String { "clip duration \(duration), ball tracked \(tracked) of frames" }
}

struct StatsShareCard: View {
  let metrics: ShareMetrics
  let style: ShareCardStyle
  private let ink = Color(red: 0.055, green: 0.075, blue: 0.105)
  private let warm = Color(red: 1, green: 0.52, blue: 0.17)
  private var isStory: Bool { style == .story }
  private var isSticker: Bool { style == .sticker }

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
          .font(.system(size: isStory ? 35 : 46, weight: .bold, design: .rounded))
          .tracking(-1.5)
          .padding(.bottom, 16)
        if isStory {
          VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 18) {
              durationMetric
              trackedMetric
            }
            estimates
          }
        } else {
          HStack(alignment: .top, spacing: 15) {
            durationMetric
            trackedMetric
            estimateMetrics
          }
        }
        Spacer(minLength: 16)
        Text(
          metrics.estimates.isEmpty
            ? "CLIP SUMMARY  /  MATCH ESTIMATES UNAVAILABLE"
            : "TRACKING-BASED ESTIMATES  /  NOT AN OFFICIAL SCORE"
        )
        .font(.system(size: isStory ? 9 : 11, weight: .semibold, design: .monospaced))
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
        .font(.system(size: isStory ? 9 : 11, weight: .bold, design: .monospaced))
        .tracking(1.3).foregroundStyle(warm)
    }
  }

  private var durationMetric: some View { metric(metrics.duration, "Clip duration") }
  private var trackedMetric: some View { metric(metrics.tracked, "Frames tracked") }

  @ViewBuilder private var estimates: some View {
    if !metrics.estimates.isEmpty {
      HStack(alignment: .top, spacing: 18) { estimateMetrics }
    }
  }

  private var estimateMetrics: some View {
    ForEach(metrics.estimates.indices, id: \.self) { index in
      let stat = metrics.estimates[index]
      metric(stat.value, stat.label)
    }
  }

  private func metric(_ value: String, _ label: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Capsule().fill(warm).frame(width: 16, height: 2)
      Text(value).font(.system(size: isStory ? 36 : 33, weight: .bold, design: .rounded))
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
      Text(label).font(.system(size: 12, weight: .semibold))
        .foregroundStyle(isSticker ? Color.white : Color.white.opacity(0.73))
        .lineLimit(1).minimumScaleFactor(0.72)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
