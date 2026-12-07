import VantageKit
import XCTest
@testable import VantageMobile

/// The practice plan's saved checklist and the coach's conversation.
final class CoachingStateTests: XCTestCase {
    func testChecklistIsSavedPerGameAndFocusAndForgottenWithTheGame() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: newSuite()))
        PracticePlanProgress.setCompleted(true, drill: "cooperative-rally", game: "a", focus: .consistency, defaults: defaults)
        PracticePlanProgress.setCompleted(true, drill: "replay-one-pattern", game: "a", focus: .consistency, defaults: defaults)
        PracticePlanProgress.setCompleted(true, drill: "replay-one-pattern", game: "a", focus: .review, defaults: defaults)
        PracticePlanProgress.setCompleted(true, drill: "cooperative-rally", game: "b", focus: .consistency, defaults: defaults)
        PracticePlanProgress.setCompleted(false, drill: "cooperative-rally", game: "a", focus: .consistency, defaults: defaults)

        XCTAssertEqual(PracticePlanProgress.completed(game: "a", focus: .consistency, defaults: defaults), ["replay-one-pattern"])
        XCTAssertEqual(PracticePlanProgress.completed(game: "a", focus: .review, defaults: defaults), ["replay-one-pattern"])
        XCTAssertEqual(PracticePlanProgress.completed(game: "a", focus: .placement, defaults: defaults), [])
        XCTAssertEqual(PracticePlanProgress.completed(game: "b", focus: .consistency, defaults: defaults), ["cooperative-rally"])

        PracticePlanProgress.forget(game: "a", defaults: defaults)
        for focus in CoachingFocus.allCases {
            XCTAssertNil(defaults.object(forKey: PracticePlanProgress.key(game: "a", focus: focus)))
        }
        XCTAssertEqual(PracticePlanProgress.completed(game: "b", focus: .consistency, defaults: defaults), ["cooperative-rally"])
    }

    func testUncheckingTheLastDrillLeavesNothingSaved() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: newSuite()))
        PracticePlanProgress.setCompleted(true, drill: "clear-recording", game: "a", focus: .review, defaults: defaults)
        PracticePlanProgress.setCompleted(false, drill: "clear-recording", game: "a", focus: .review, defaults: defaults)
        XCTAssertNil(defaults.object(forKey: PracticePlanProgress.key(game: "a", focus: .review)))
    }

    @MainActor
    func testConversationAnswersFromTheReportAndSkipsEmptyQuestions() {
        let conversation = CoachConversation()
        let report = Coach.report(for: .sample, focus: .consistency)
        XCTAssertFalse(conversation.ask("   ", report: report))
        XCTAssertTrue(conversation.messages.isEmpty)

        XCTAssertTrue(conversation.ask("  Which moment should I review? ", report: report))
        XCTAssertEqual(conversation.messages.map(\.role), [.player, .coach])
        XCTAssertEqual(conversation.messages[0].text, "Which moment should I review?")
        XCTAssertEqual(conversation.messages[1].evidence, report.moments.map(\.id))
        XCTAssertTrue(conversation.messages[1].text.hasPrefix(Coach.clock(report.moments[0].startS)))
    }

    private func newSuite() -> String {
        let name = "CoachingStateTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return name
    }
}
