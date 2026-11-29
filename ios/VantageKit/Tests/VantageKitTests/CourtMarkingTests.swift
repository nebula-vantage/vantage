import XCTest
@testable import VantageKit

final class CourtMarkingTests: XCTestCase {
    /// The outdoor evaluation clip's corners (1920x1080), in marking order.
    private let court = [PixelPoint(x: 435, y: 712), PixelPoint(x: 1482, y: 712),
                         PixelPoint(x: 1244, y: 323), PixelPoint(x: 676, y: 324)]

    func testCorrectOrderHasNoIssue() {
        XCTAssertNil(CourtMarking.issue(in: court))
    }

    func testFewerThanFourCornersHaveNoIssueYet() {
        XCTAssertNil(CourtMarking.issue(in: Array(court.prefix(3))))
        XCTAssertNil(CourtMarking.issue(in: []))
    }

    func testSwappedFarCornersCross() throws {
        let swapped = [court[0], court[1], court[3], court[2]]
        let issue = try XCTUnwrap(CourtMarking.issue(in: swapped))
        XCTAssertTrue(issue.contains("crosses itself"), issue)
    }

    func testSwappedNearCornersCross() {
        XCTAssertNotNil(CourtMarking.issue(in: [court[1], court[0], court[2], court[3]]))
    }

    func testTwoMarksOnOneSpot() throws {
        let doubled = [court[0], court[1], court[2], PixelPoint(x: court[2].x + 3, y: court[2].y + 4)]
        let issue = try XCTUnwrap(CourtMarking.issue(in: doubled))
        XCTAssertTrue(issue.contains("same spot"), issue)
    }

    func testTouchingEndsDontCountAsCrossing() {
        XCTAssertFalse(CourtMarking.segmentsCross(PixelPoint(x: 0, y: 0), PixelPoint(x: 10, y: 0),
                                                  PixelPoint(x: 10, y: 0), PixelPoint(x: 10, y: 10)))
    }

    func testCornerNamesMatchTheDesktopOrder() {
        XCTAssertEqual(CourtMarking.cornerNames, ["near-left", "near-right", "far-right", "far-left"])
    }
}
