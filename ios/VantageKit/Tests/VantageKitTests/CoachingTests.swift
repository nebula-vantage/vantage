import XCTest
@testable import VantageKit

/// What the coach does beyond the parity fixtures: which questions it refuses, how a focus
/// reorders the same evidence, and the numbers it formats as Python does.
final class CoachingTests: XCTestCase {
    func testRefusesQuestionsTheWebRefuses() {
        let report = Coach.report(for: .sample)
        XCTAssertNil(Coach.answer("", report: report))
        XCTAssertNil(Coach.answer(" \n\t ", report: report))
        XCTAssertNil(Coach.answer("What happened?\u{7}", report: report))
        XCTAssertNil(Coach.answer(String(repeating: "a", count: Coach.maxQuestionLength + 1), report: report))
        XCTAssertNotNil(Coach.answer(String(repeating: "a", count: Coach.maxQuestionLength), report: report))
        XCTAssertNotNil(Coach.answer("Line one\nline two\twith a tab", report: report))
    }

    func testFocusReordersTheSameEvidence() {
        let consistency = Coach.report(for: .sample, focus: .consistency)
        let placement = Coach.report(for: .sample, focus: .placement)
        XCTAssertEqual(consistency.insights.first?.id, "rally-reference")
        XCTAssertEqual(placement.insights.first?.id, "landing-review")
        XCTAssertEqual(placement.moments.first?.kind, .bounce)
        XCTAssertEqual(Set(consistency.insights.map(\.id)), Set(placement.insights.map(\.id)))
        XCTAssertEqual(Set(consistency.moments.map(\.id)), Set(placement.moments.map(\.id)))
        XCTAssertEqual(consistency.drills.map(\.id), ["cooperative-rally", "replay-one-pattern"])
        XCTAssertEqual(placement.drills.map(\.id), ["large-target-placement", "replay-one-pattern"])
        XCTAssertEqual(consistency.planMinutes, 15)
    }

    func testInsightsPointAtMomentsInTheReport() {
        for focus in CoachingFocus.allCases {
            let report = Coach.report(for: .sample, focus: focus)
            for insight in report.insights {
                if let id = insight.momentId { XCTAssertNotNil(report.moment(id), "\(focus): \(id)") }
            }
        }
    }

    func testSyntheticGamesSayTheyArentAMatch() {
        XCTAssertTrue(Coach.report(for: .sample, synthetic: true).summary.hasPrefix("Synthetic demo data"))
        XCTAssertFalse(Coach.report(for: .sample).summary.hasPrefix("Synthetic demo data"))
    }

    func testFormatsNumbersAsPython() {
        // Python's percent and one-decimal formats round ties to even on the exact binary value.
        XCTAssertEqual(Coach.percent(0.625), "62%")
        XCTAssertEqual(Coach.percent(0.635), "64%")
        XCTAssertEqual(Coach.percent(0.18888888888888888, decimals: 1), "18.9%")
        XCTAssertEqual(Coach.rounded(0.25), 0.2)
        XCTAssertEqual(Coach.rounded(70.54954299503203), 70.5)
        XCTAssertEqual(Coach.clock(65.99), "1:05")
        XCTAssertEqual(Coach.clock(0), "0:00")
        XCTAssertEqual(Coach.count(1, "estimated rally", "estimated rallies"), "1 estimated rally")
        XCTAssertEqual(Coach.count(3, "bounce candidate"), "3 bounce candidates")
    }
}
