import XCTest

/// Games' first screen for a guest with no games: both ways into a new game, Help and Account in
/// the header, and the sample game one tap away in the empty library.
final class GamesHomeTests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Uses a disposable guest library on the simulator.")
        #endif
    }

    @MainActor
    func testEmptyLibraryShowsBothCaptureActionsAndHeaderButtons() {
        let app = launchEmptyLibrary()
        XCTAssertTrue(app.buttons["Record a match"].isHittable)
        XCTAssertTrue(app.buttons["Import a video"].isHittable)
        XCTAssertTrue(app.buttons["Help & privacy"].isHittable)
        XCTAssertTrue(app.buttons["Account"].isHittable)

        app.buttons["Import a video"].tap()
        XCTAssertTrue(app.buttons["Photo Library"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Files"].exists)
    }

    @MainActor
    func testEmptyLibraryOpensTheSampleGameAndComesBack() {
        let app = launchEmptyLibrary()
        let sample = app.buttons["Explore the sample game"]
        XCTAssertTrue(sample.waitForExistence(timeout: 5))
        if !sample.isHittable { app.swipeUp() }
        sample.tap()

        XCTAssertTrue(app.staticTexts["Synthetic footage · Not a recorded match."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Game summary"].waitForExistence(timeout: 5))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        let record = app.buttons["Record a match"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        XCTAssertTrue(record.isHittable)
    }

    @MainActor
    private func launchEmptyLibrary() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetAccount", "-resetOnboarding"]
        app.launch()
        let skip = app.buttons["onboarding.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        XCTAssertTrue(app.buttons["Record a match"].waitForExistence(timeout: 5))
        return app
    }
}
