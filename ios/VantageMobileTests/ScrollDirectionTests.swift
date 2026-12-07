import XCTest
@testable import VantageMobile

final class ScrollDirectionTests: XCTestCase {
    func testScrollingDownPastTheThresholdReadsAsDown() {
        var direction = ScrollDirection(offset: 0, down: false)
        XCTAssertFalse(direction.update(from: 0, to: 10), "10 pt is a jitter")
        XCTAssertTrue(direction.update(from: 10, to: 30))
        XCTAssertTrue(direction.update(from: 30, to: 400))
    }

    func testTurningBackUpShowsAgainAfterTheThreshold() {
        var direction = ScrollDirection(offset: 0, down: false)
        _ = direction.update(from: 0, to: 300)
        XCTAssertTrue(direction.update(from: 300, to: 290), "a small move back keeps the direction")
        XCTAssertFalse(direction.update(from: 290, to: 270))
    }

    func testSlowScrollsAddUp() {
        var direction = ScrollDirection(offset: 100, down: false)
        var down = false
        for step in 1...10 { down = direction.update(from: 100 + CGFloat(step - 1) * 3, to: 100 + CGFloat(step) * 3) }
        XCTAssertTrue(down, "ten 3 pt steps are 30 pt down")
    }
}
