import XCTest

final class CameraDismissalTests: XCTestCase {
    @MainActor
    func testAccountRespondsAfterClosingCameraRepeatedly() throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-seedSignedIn"]
        app.launch()

        let recordMatch = app.buttons["Record a match"]
        let close = app.buttons["Close camera"]
        let account = app.buttons["Account"]
        let accountBar = app.navigationBars["Account"]
        let done = accountBar.buttons["Done"]

        for cycle in 1...4 {
            XCTContext.runActivity(named: "Camera exit and Account navigation, cycle \(cycle)") { activity in
                XCTAssertTrue(recordMatch.waitForExistence(timeout: 5))
                recordMatch.tap()
                XCTAssertTrue(close.waitForExistence(timeout: 5))
                let shutter = app.buttons["camera-shutter"]
                XCTAssertTrue(shutter.exists)
                XCTAssertFalse(shutter.isEnabled)
                XCTAssertTrue(close.isHittable)

                let start = ProcessInfo.processInfo.systemUptime
                close.tap()
                XCTAssertTrue(close.waitForNonExistence(timeout: 5))
                XCTAssertTrue(account.isHittable)
                account.tap()
                XCTAssertTrue(done.waitForExistence(timeout: 5))
                XCTAssertTrue(done.isHittable)
                XCTAssertEqual(app.state, .runningForeground)

                let seconds = ProcessInfo.processInfo.systemUptime - start
                let timing = XCTAttachment(string: String(format: "Close camera tap to Account Done: %.2f s", seconds))
                timing.name = "Camera exit, cycle \(cycle)"
                timing.lifetime = .keepAlways
                activity.add(timing)
                done.tap()
                XCTAssertTrue(done.waitForNonExistence(timeout: 5))
                XCTAssertTrue(recordMatch.isHittable)
            }
        }
        #else
        throw XCTSkip("Uses the simulator-only camera-unavailable path and a disposable signed-in account.")
        #endif
    }
}
