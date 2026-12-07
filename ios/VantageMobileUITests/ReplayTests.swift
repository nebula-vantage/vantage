import XCTest

/// The sample game's 3D replay: reached from its game screen, it skips between rallies, switches
/// camera views and plays to the end. Nothing is touched while it plays, as a playing replay
/// redraws every frame and the test runner waits for the app to settle before each step.
final class ReplayTests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Uses a disposable local account on the simulator.")
        #endif
    }

    @MainActor
    func testTheSampleGameOpensItsReplayWhichSkipsRalliesAndSwitchesViews() {
        let app = XCUIApplication()
        app.launchArguments = ["-seedSignedIn", "-openSampleGame"]
        app.launch()

        let card = app.buttons["game.replay"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()

        let play = app.buttons["Play replay"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        let position = app.sliders["Position in replay"]
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        // It opens half a second before the first rally.
        XCTAssertEqual(position.value as? String, "0:07 of 3:00")

        app.buttons["Next rally"].tap()
        XCTAssertEqual(position.value as? String, "0:28 of 3:00", "just before rally 2")
        app.buttons["Previous rally"].tap()
        XCTAssertEqual(position.value as? String, "0:07 of 3:00", "back to rally 1")

        let overhead = app.buttons["Overhead view"]
        overhead.tap()
        XCTAssertTrue(overhead.isSelected)
        XCTAssertFalse(app.buttons["Angled view"].isSelected)

        app.buttons["Replay options"].tap()
        let about = app.buttons["About this replay"]
        XCTAssertTrue(about.waitForExistence(timeout: 5))
        about.tap()
        XCTAssertTrue(app.navigationBars["About this replay"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Landed out"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
    }

    @MainActor
    func testTheReplayPlaysToTheEndAndStops() {
        let app = XCUIApplication()
        // Two seconds before the end, playing: it reaches the end on its own and stops there.
        app.launchArguments = ["-seedSignedIn", "-openSampleReplay", "-replaySeek", "178", "-replayPlay"]
        app.launch()

        let position = app.sliders["Position in replay"]
        XCTAssertTrue(position.waitForExistence(timeout: 15))
        let ended = NSPredicate(format: "value == %@", "3:00 of 3:00")
        wait(for: [XCTNSPredicateExpectation(predicate: ended, object: position)], timeout: 30)
        XCTAssertTrue(app.buttons["Play replay"].waitForExistence(timeout: 5), "stopped at the end")
    }
}
