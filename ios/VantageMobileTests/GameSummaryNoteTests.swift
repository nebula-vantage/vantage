import VantageKit
import XCTest
@testable import VantageMobile

final class GameSummaryNoteTests: XCTestCase {
    func testWellTrackedGameWithRalliesHasNoNote() {
        XCTAssertGreaterThan(GameStats.sample.rallyCount, 0)
        XCTAssertNil(GameSummaryCard.note(for: GameStats.sample))
    }

    func testWellTrackedGameWithoutRalliesSaysWhatToTry() {
        var stats = GameStats.sample
        stats.rallyCount = 0
        XCTAssertEqual(GameSummaryCard.note(for: stats), GameSummaryCard.noRalliesNote)
    }

    func testThinBallEvidenceNoteComesFirst() {
        var stats = GameStats.sample
        stats.rallyCount = 0
        stats.quality.status = .limitedEvidence
        XCTAssertEqual(GameSummaryCard.note(for: stats), Quality.Status.limitedEvidence.note)
        stats.quality.status = .insufficientEvidence
        XCTAssertEqual(GameSummaryCard.note(for: stats), Quality.Status.insufficientEvidence.note)
    }
}
