import XCTest
@testable import VantageKit

final class AnalysisTimeLeftTests: XCTestCase {
    func testNoEstimateUntilThePaceIsSteady() {
        XCTAssertNil(AnalysisTimeLeft.estimate(progress: 0.04, elapsed: 30))
        XCTAssertNil(AnalysisTimeLeft.estimate(progress: 0.5, elapsed: 3))
        XCTAssertNil(AnalysisTimeLeft.estimate(progress: 1, elapsed: 60))
        XCTAssertNil(AnalysisTimeLeft.estimate(progress: .nan, elapsed: 60))
    }

    func testTheRestTakesAsLongAsTheSameShareDid() throws {
        // A quarter done in 40 s: three quarters left, about 120 s.
        let remaining = try XCTUnwrap(AnalysisTimeLeft.estimate(progress: 0.25, elapsed: 40))
        XCTAssertEqual(remaining, 120, accuracy: 0.001)
    }

    func testItReadsLikeTheWebApp() {
        XCTAssertEqual(AnalysisTimeLeft.text(20), "less than a minute left")
        XCTAssertEqual(AnalysisTimeLeft.text(49), "less than a minute left")
        XCTAssertEqual(AnalysisTimeLeft.text(50), "about 1 min left")
        XCTAssertEqual(AnalysisTimeLeft.text(150), "about 3 min left")
    }

    func testThePaceCountsOnlyProgressSinceTheClockRestarted() {
        // 20% after a minute, then 10 minutes in the background (analysis paused): back in the
        // app the clock restarts at 20%, and 30% ten seconds later means 70 s to go, not 40 min.
        XCTAssertNil(AnalysisTimeLeft.estimate(progress: 0.22, elapsed: 3, from: 0.20))
        XCTAssertEqual(AnalysisTimeLeft.estimate(progress: 0.30, elapsed: 10, from: 0.20)!, 70, accuracy: 0.001)
    }
}
