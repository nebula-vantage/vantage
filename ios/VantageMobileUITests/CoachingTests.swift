import XCTest

/// Coaching on the sample game, as a new player finds it: the coach's review, a focus, a question
/// and the practice plan's checklist, which is still checked when the game is opened again.
final class CoachingTests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Uses a disposable guest library on the simulator.")
        #endif
    }

    @MainActor
    func testSampleGameCoachingAnswersQuestionsAndKeepsThePlan() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetAccount", "-resetOnboarding"]
        app.launch()
        XCTAssertTrue(app.staticTexts["onboarding.step.1"].waitForExistence(timeout: 5))
        app.buttons["onboarding.next"].tap()
        app.buttons["onboarding.next"].tap()
        app.buttons["onboarding.sample"].tap()

        openCoaching(in: app)
        XCTAssertTrue(app.staticTexts["Build your next session around a repeatable rally"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Find a repeatable exchange to study"].exists)
        capture("coaching", in: app)

        // A focus reorders the review and changes the plan.
        app.buttons["Placement"].tap()
        XCTAssertTrue(app.staticTexts["Turn reviewed landings into a practice target"].waitForExistence(timeout: 5))
        let drill = app.switches["Choose a generous landing target, 10 minutes"]
        XCTAssertTrue(drill.waitForExistence(timeout: 5))
        // The checklist outlives the account and the introduction, so an earlier run may have left it ticked.
        if drill.value as? String == "Completed" { drill.tap() }
        XCTAssertEqual(drill.value as? String, "Not completed")

        // A suggested question gets the plan's drills back, from this game's report.
        app.buttons["What should I practice next?"].tap()
        let answer = app.staticTexts.containing(
            NSPredicate(format: "label BEGINSWITH %@", "Choose a generous landing target (10 min):")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        capture("coaching-answer", in: app)

        drill.tap()
        XCTAssertEqual(drill.value as? String, "Completed")
        XCTAssertTrue(app.staticTexts["1 of 2 drills completed"].exists)

        // Back on Games and into the sample again: the checklist is saved, the conversation isn't.
        app.navigationBars.buttons.firstMatch.tap()
        // In an empty library the sample is offered under the tips, otherwise beside the game count.
        let sample = app.buttons.matching(NSPredicate(format: "label IN %@", ["Explore the sample game", "Sample game"]))
            .firstMatch
        XCTAssertTrue(sample.waitForExistence(timeout: 5))
        sample.tap()
        openCoaching(in: app)
        app.buttons["Placement"].tap()
        XCTAssertEqual(app.switches["Choose a generous landing target, 10 minutes"].value as? String, "Completed")
        XCTAssertFalse(answer.exists)
        app.switches["Choose a generous landing target, 10 minutes"].tap()
    }

    @MainActor
    private func openCoaching(in app: XCUIApplication) {
        let coaching = app.buttons["Coaching"]
        XCTAssertTrue(coaching.waitForExistence(timeout: 5))
        coaching.tap()
        XCTAssertTrue(app.staticTexts["Session insights"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
