import Foundation
import XCTest
@testable import VantageKit

/// The iPhone app bundles the web's synthetic sample game (VantageMobile/Resources/
/// sample-game-stats.json, kept identical to pipeline/vantage/web/demo-stats.json by
/// test_design_parity.py). If it stopped decoding, the app's sample game would show only "—".
final class SampleGameStatsTests: XCTestCase {
    func testTheBundledSampleGameDecodes() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // VantageKitTests
            .deletingLastPathComponent()  // Tests
            .deletingLastPathComponent()  // VantageKit
            .deletingLastPathComponent()  // ios
            .appending(path: "VantageMobile/Resources/sample-game-stats.json")
        let stats = try GameStats.decoder.decode(GameStats.self, from: Data(contentsOf: url))
        XCTAssertLessThanOrEqual(stats.schemaVersion, GameStats.currentSchemaVersion)
        XCTAssertEqual(stats.rallyCount, 8)
        XCTAssertEqual(stats.shotCount, 59)
        XCTAssertEqual(stats.inOutCalls.count, 12)
        XCTAssertEqual(stats.quality.ballDetectionCoverage, 0.66)
    }
}
