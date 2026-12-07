import VantageKit
import XCTest
@testable import VantageMobile

final class ShareMetricsTests: XCTestCase {
    func testMeasuredGameLeadsWithTheGameSummary() {
        let metrics = ShareMetrics(duration: 180, tracked: 0.66, stats: .sample)
        XCTAssertTrue(metrics.hasEstimates)
        XCTAssertEqual(metrics.metrics.map(\.label), ["Rallies", "Longest rally", "Projected speed", "Video length"])
        XCTAssertEqual(metrics.metrics.first?.value, Format.count(GameStats.sample.rallyCount))
        XCTAssertEqual(metrics.metrics.last?.value, "3:00")
    }

    func testRallyWithoutTrackedCrossingsHasNoLongestRally() {
        var stats = GameStats.sample
        stats.longestRally = 0
        let labels = ShareMetrics(duration: 30, tracked: 0.18, stats: stats).metrics.map(\.label)
        XCTAssertFalse(labels.contains("Longest rally"))
        XCTAssertEqual(labels.first, "Rallies")
    }

    func testGameWithoutRalliesLeadsWithItsSpeed() {
        var stats = GameStats.sample
        stats.rallyCount = 0
        let metrics = ShareMetrics(duration: 10, tracked: 0.59, stats: stats)
        XCTAssertTrue(metrics.hasEstimates)
        XCTAssertEqual(metrics.metrics.map(\.label), ["Projected speed", "Video length"])
    }

    func testGameWithNothingMeasuredShowsTheClip() {
        var stats = GameStats.sample
        stats.rallyCount = 0
        stats.avgBallSpeedKmh = nil
        let metrics = ShareMetrics(duration: 10, tracked: 0.59, stats: stats)
        XCTAssertFalse(metrics.hasEstimates)
        XCTAssertEqual(metrics.metrics.map(\.label), ["Video length", "Frames tracked"])
    }

    func testClipWithoutEstimatesShowsLengthAndTracking() {
        let metrics = ShareMetrics(duration: 10, tracked: 0.59, stats: nil)
        XCTAssertFalse(metrics.hasEstimates)
        XCTAssertEqual(metrics.metrics.map(\.label), ["Video length", "Frames tracked"])
        XCTAssertEqual(metrics.metrics.last?.value, Format.percent(0.59))
    }

    func testInsufficientEvidenceFallsBackToTheClip() {
        var stats = GameStats.sample
        stats.quality.status = .insufficientEvidence
        XCTAssertFalse(ShareMetrics(duration: 10, tracked: 0.02, stats: stats).hasEstimates)
    }

    func testSummaryReadsForVoiceOver() {
        let summary = ShareMetrics(duration: 10, tracked: 0.59, stats: nil).summary
        XCTAssertEqual(summary, "video length 0:10, frames tracked \(Format.percent(0.59))")
    }
}
