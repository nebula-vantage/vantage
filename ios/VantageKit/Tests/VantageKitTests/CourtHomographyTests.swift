import Foundation
import XCTest
@testable import VantageKit

/// Court calibration checks and projections, ported from pipeline/tests/test_court.py plus the
/// rejection reasons the app shows.
final class CourtHomographyTests: XCTestCase {
    /// Near-left, near-right, far-right, far-left on a 320×240 frame (test_court.py's corners).
    let corners = [PixelPoint(x: 20, y: 220), PixelPoint(x: 300, y: 220), PixelPoint(x: 280, y: 20),
                   PixelPoint(x: 40, y: 20)]

    func calibration(_ points: [(Double, Double)], width: Int = 320, height: Int = 240) -> CourtCalibration {
        CourtCalibration(width: width, height: height, corners: points.map { PixelPoint(x: $0.0, y: $0.1) })
    }

    func rejection(_ calibration: CourtCalibration, file: StaticString = #filePath, line: UInt = #line) -> String? {
        do {
            _ = try CourtHomography(calibration: calibration)
            XCTFail("corners were accepted", file: file, line: line)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func testCornersMapToTheCourtCorners() throws {
        let homography = try CourtHomography(calibration: CourtCalibration(width: 320, height: 240, corners: corners))
        let expected = [(0.0, 0.0), (6.10, 0.0), (6.10, 13.41), (0.0, 13.41)]
        for (corner, (x, y)) in zip(corners, expected) {
            let court = try XCTUnwrap(homography.project(corner))
            XCTAssertEqual(court.x, x, accuracy: 1e-5)
            XCTAssertEqual(court.y, y, accuracy: 1e-5)
        }
    }

    func testCrossedCornersAreRejected() {
        // Near-right and far-right swapped: the outline crosses itself.
        let crossed = calibration([(20, 220), (280, 20), (300, 220), (40, 20)])
        XCTAssertEqual(rejection(crossed), "Corners must form a non-crossing court with a visible area.")
        // test_court.py's crossing and degenerate cases.
        XCTAssertEqual(rejection(calibration([(0, 0), (319, 239), (319, 0), (0, 239)])),
                       "Corners must form a non-crossing court with a visible area.")
        XCTAssertEqual(rejection(calibration(Array(repeating: (0, 0), count: 4))),
                       "Corners must form a non-crossing court with a visible area.")
    }

    func testConcaveOrStraightOutlinesAreRejected() {
        // A dart (one corner pushed inside) and three corners on one line aren't courts.
        XCTAssertEqual(rejection(calibration([(20, 220), (300, 220), (150, 150), (40, 20)])),
                       "Corners must form a non-crossing court with a visible area.")
        XCTAssertEqual(rejection(calibration([(20, 220), (160, 220), (300, 220), (150, 20)])),
                       "Corners must form a non-crossing court with a visible area.")
    }

    func testTooSmallACourtIsRejected() throws {
        // At least 0.5% of the frame: 100 px² of a 200×100 frame is just enough.
        XCTAssertNoThrow(try CourtHomography(calibration: calibration([(50, 60), (60, 60), (60, 50), (50, 50)],
                                                                      width: 200, height: 100)))
        XCTAssertEqual(rejection(calibration([(50, 60), (60, 60), (60, 50.01), (50, 50.01)], width: 200, height: 100)),
                       "Corners must form a non-crossing court with a visible area.")
        XCTAssertEqual(rejection(calibration([(900, 600), (910, 600), (910, 590), (900, 590)],
                                             width: 1920, height: 1080)),
                       "Corners must form a non-crossing court with a visible area.")
    }

    func testCornersOutsideTheFrameAreRejected() {
        // Past the border court marking allows: 12% of the shorter side, 28.8 px on this 320×240 frame.
        let outside = "Court corners must be inside the video frame or just outside it."
        XCTAssertEqual(rejection(calibration([(0, 0), (999, 0), (30, 30), (0, 30)])), outside)  // test_court.py
        XCTAssertEqual(rejection(calibration([(20, 220), (348.8, 220), (280, 20), (40, 20)])), outside)  // width + border
        XCTAssertEqual(rejection(calibration([(20, 268.8), (300, 220), (280, 20), (40, 20)])), outside)  // height + border
        XCTAssertEqual(rejection(calibration([(20, 220), (300, 220), (280, -28.9), (40, 20)])), outside)
        // Compared in float32, as numpy compares the desktop's float32 corners with its Python-float
        // bounds: 348.79999 rounds to the bound and is out, though it's below 348.8 as a Double.
        XCTAssertEqual(rejection(calibration([(20, 220), (348.79999, 220), (280, 20), (40, 20)])), outside)
        XCTAssertNoThrow(try CourtHomography(calibration: calibration([(20, 220), (348.7999, 220), (280, 20), (40, 20)])))
        XCTAssertEqual(rejection(calibration([(-28.80001, 220), (300, 220), (280, 20), (40, 20)])), outside)
        XCTAssertNoThrow(try CourtHomography(calibration: calibration([(-28.8, 220), (300, 220), (280, 20), (40, 20)])))
        XCTAssertEqual(rejection(calibration([(20, 220), (300, 220), (280, 268.79999), (40, 20)])), outside)
    }

    /// test_court.py's test_corners_may_sit_just_outside_the_frame: a steep or fence mount can cut a
    /// corner off, so one may be marked up to 12% of the frame's shorter side past an edge.
    func testCornersMaySitJustOutsideTheFrame() throws {
        XCTAssertEqual(StatsConfig().cornerMarginFraction, 0.12)
        XCTAssertEqual(CourtHomography.cornerMargin(width: 320, height: 240), 0.12 * 240)
        XCTAssertEqual(CourtHomography.cornerMargin(width: 1080, height: 1920), 0.12 * 1080)
        let cropped: [(Double, Double)] = [(-28, 220), (300, 267), (280, 20), (40, -28)]
        let homography = try CourtHomography(calibration: calibration(cropped))
        let nearLeft = try XCTUnwrap(homography.project(PixelPoint(x: -28, y: 220)))
        XCTAssertEqual(nearLeft.x, 0, accuracy: 1e-5)
        XCTAssertEqual(nearLeft.y, 0, accuracy: 1e-5)
        for (corner, index) in [((-29.0, 220.0), 0), ((349.0, 220.0), 1), ((280.0, 268.9), 2), ((40.0, -28.9), 3)] {
            var corners = cropped
            corners[index] = corner
            XCTAssertEqual(rejection(calibration(corners)), "Court corners must be inside the video frame or just outside it.")
        }
    }

    /// A game marked with a corner in the border is measured like any other.
    func testStatsAcceptACornerJustOutsideTheFrame() throws {
        let fixture = try XCTUnwrap(StatsEngineParityTests.fixtures().first)
        var corners = fixture.calibration.corners
        let margin = CourtHomography.cornerMargin(width: Double(fixture.width), height: Double(fixture.height))
        corners[0] = PixelPoint(x: -margin / 2, y: corners[0].y)
        let calibration = CourtCalibration(width: fixture.width, height: fixture.height, corners: corners)
        let stats = try GameStats.compute(frames: fixture.frameDetections, calibration: calibration)
        XCTAssertEqual(stats.video.width, fixture.width)
        XCTAssertGreaterThan(stats.quality.observedFrames, 0)
        let homography = try CourtHomography(calibration: calibration)
        let positions = CourtPositions.measure(frames: fixture.frameDetections) { homography.project($0) }
        XCTAssertGreaterThan(positions.samples, 0)
    }

    func testFourFiniteCornersAreRequired() {
        XCTAssertEqual(rejection(calibration([(20, 220), (300, 220), (280, 20)])), "Mark exactly four court corners.")
        XCTAssertEqual(rejection(calibration([(20, 220), (300, 220), (280, 20), (.nan, 20)])),
                       "Mark exactly four court corners.")
        XCTAssertEqual(rejection(calibration([(20, 220), (300, 220), (280, 20), (40, .infinity)])),
                       "Mark exactly four court corners.")
    }

    func testProjectionAtTheHorizonIsUnavailable() {
        let horizon = CourtHomography(matrix: [1, 0, 0, 0, 1, 0, 0, 1, 0])
        XCTAssertNil(horizon.project(PixelPoint(x: 1, y: 0)))
        XCTAssertNotNil(horizon.project(PixelPoint(x: 1, y: 1)))
        XCTAssertNil(CourtHomography(matrix: [1, 0, 0, 0, 1, 0, 0, 0, 1]).project(PixelPoint(x: .nan, y: 1)))
        XCTAssertFalse(horizon.standsNearCourt(box: [0, -10, 2, 0]))
    }

    func testPeopleCountAsPlayersOnlyOnOrBesideTheCourt() throws {
        let homography = try CourtHomography(calibration: CourtCalibration(width: 320, height: 240, corners: corners))
        let toImage = CourtHomography(matrix: inverse(homography.matrix))

        func standingAt(_ x: Double, _ y: Double) throws -> [Double] {
            let feet = try XCTUnwrap(toImage.project(PixelPoint(x: x, y: y)))
            return [feet.x - 8, feet.y - 40, feet.x + 8, feet.y]
        }
        // Margins: 1.5 m past a sideline, 2.5 m behind a baseline.
        for (x, y) in [(3.05, 6.7), (-1.0, 5.0), (7.4, 9.0), (3.0, -2.0), (1.0, 15.5)] {
            XCTAssertTrue(homography.standsNearCourt(box: try standingAt(x, y)), "(\(x), \(y))")
        }
        for (x, y) in [(-2.0, 5.0), (8.5, 10.0), (3.0, -3.0), (3.0, 16.5), (-6.0, 20.0)] {
            XCTAssertFalse(homography.standsNearCourt(box: try standingAt(x, y)), "(\(x), \(y))")
        }
        XCTAssertFalse(homography.standsNearCourt(box: [1, 2, 3]))
    }

    func testTheRankCheckMatchesNumpy() {
        XCTAssertEqual(CourtHomography.rank([2, 0, 1, 0, 3, 0, 1, 0, 2]), 3)
        XCTAssertEqual(CourtHomography.rank([1, 2, 3, 2, 4, 6, 1, 0, 1]), 2)
        // OpenCV's answer when its LU fails: the zero solution with a 1 in the corner.
        XCTAssertEqual(CourtHomography.rank([0, 0, 0, 0, 0, 0, 0, 0, 1]), 1)
    }

    /// Inverse of a row-major 3×3 matrix.
    private func inverse(_ m: [Double]) -> [Double] {
        let cofactors = [
            m[4] * m[8] - m[5] * m[7], m[2] * m[7] - m[1] * m[8], m[1] * m[5] - m[2] * m[4],
            m[5] * m[6] - m[3] * m[8], m[0] * m[8] - m[2] * m[6], m[2] * m[3] - m[0] * m[5],
            m[3] * m[7] - m[4] * m[6], m[1] * m[6] - m[0] * m[7], m[0] * m[4] - m[1] * m[3],
        ]
        let determinant = m[0] * cofactors[0] + m[1] * cofactors[3] + m[2] * cofactors[6]
        return cofactors.map { $0 / determinant }
    }
}
