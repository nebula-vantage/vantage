import XCTest

final class GuestLibraryTests: XCTestCase {
    @MainActor
    func testGuestCanOpenLibraryAndBackOutOfOptionalAccountCreation() throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-resetAccount"]
        app.launch()

        let record = app.buttons["Record a match"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Help & privacy"].exists)
        app.buttons["Account"].tap()

        let create = app.buttons["Create optional local account"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        let back = app.buttons["Back to Games"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        XCTAssertTrue(record.isHittable)
        #else
        throw XCTSkip("Uses a disposable local account on a simulator.")
        #endif
    }
}
