import XCTest

final class OnboardingTests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Uses a disposable guest library on the simulator.")
        #endif
    }

    @MainActor
    func testSkipPersistsAcrossLaunchesAndHelpCanReplayIntroduction() {
        let app = launchFirstRun()
        app.buttons["onboarding.skip"].tap()
        let help = app.buttons["Help & privacy"]
        XCTAssertTrue(help.waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(help.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["onboarding.skip"].exists)
        help.tap()
        let replay = app.buttons["Replay introduction"]
        XCTAssertTrue(replay.waitForExistence(timeout: 5))
        replay.tap()
        XCTAssertTrue(app.staticTexts["onboarding.step.1"].waitForExistence(timeout: 5))
        app.buttons["onboarding.skip"].tap()
        XCTAssertTrue(help.waitForExistence(timeout: 5))
        XCTAssertTrue(help.isHittable)
    }

    @MainActor
    func testImportOffersPhotosAndFilesAfterNavigatingBack() {
        let originalAppearance = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = originalAppearance }
        XCUIDevice.shared.appearance = .light
        let app = launchFirstRun()
        captureStep(1, in: app, appearance: "light")
        app.buttons["onboarding.next"].tap()
        captureStep(2, in: app, appearance: "light")
        app.buttons["onboarding.back"].tap()
        XCTAssertTrue(app.staticTexts["onboarding.step.1"].waitForExistence(timeout: 5))
        app.buttons["onboarding.next"].tap()
        XCTAssertTrue(app.staticTexts["onboarding.step.2"].waitForExistence(timeout: 5))
        app.buttons["onboarding.next"].tap()
        captureStep(3, in: app, appearance: "light")
        app.buttons["onboarding.import"].tap()
        XCTAssertTrue(app.buttons["Photo Library"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Files"].isHittable)
        // Leaving the source chooser without importing still completes the introduction.
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.buttons["Record a match"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["onboarding.skip"].exists)
    }

    @MainActor
    func testSampleOpensWithoutAnAccountAndCompletesIntroduction() {
        let originalAppearance = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = originalAppearance }
        XCUIDevice.shared.appearance = .dark
        let app = launchFirstRun()
        captureStep(1, in: app, appearance: "dark")
        app.buttons["onboarding.next"].tap()
        captureStep(2, in: app, appearance: "dark")
        app.buttons["onboarding.next"].tap()
        captureStep(3, in: app, appearance: "dark")
        app.buttons["onboarding.sample"].tap()
        XCTAssertTrue(app.staticTexts["Synthetic footage · Not a recorded match."].waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = []
        app.launch()
        let record = app.buttons["Record a match"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        XCTAssertTrue(record.isHittable)
        XCTAssertFalse(app.buttons["onboarding.skip"].exists)
    }

    @MainActor
    private func launchFirstRun() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetAccount", "-resetOnboarding"]
        app.launch()
        XCTAssertTrue(app.staticTexts["onboarding.step.1"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func captureStep(_ step: Int, in app: XCUIApplication, appearance: String) {
        XCTAssertTrue(app.staticTexts["onboarding.step.\(step)"].waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "onboarding-\(step)-\(appearance)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
