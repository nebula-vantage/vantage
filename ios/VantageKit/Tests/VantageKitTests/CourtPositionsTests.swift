import XCTest
@testable import VantageKit

final class CourtPositionsTests: XCTestCase {
    private let court = CourtDimensions.pickleball

    /// Pixels are centimetres of court here: (x, y) px is (x / 100, y / 100) m.
    private func project(_ point: PixelPoint) -> CourtPoint? { CourtPoint(x: point.x / 100, y: point.y / 100) }

    /// A player box whose foot point (bottom middle) stands at (x, y) metres.
    private func player(_ x: Double, _ y: Double, confidence: Double = 0.9) -> Detection {
        Detection(classID: DetectionClass.player, confidence: confidence,
                  box: [x * 100 - 30, y * 100 - 170, x * 100 + 30, y * 100])
    }

    private func frame(_ time: Double, _ detections: [Detection]) -> FrameDetections {
        FrameDetections(timeSeconds: time, width: 1920, height: 1080, inferenceMilliseconds: 10, detections: detections)
    }

    func testZonesFollowTheDesktopDepths() {
        let kitchenLine = court.kitchenDepthM + CourtPositions.kitchenSlackM
        XCTAssertEqual(CourtPositions.zone(depth: 0.5, court: court), .kitchen)
        XCTAssertEqual(CourtPositions.zone(depth: kitchenLine, court: court), .kitchen)
        XCTAssertEqual(CourtPositions.zone(depth: kitchenLine + 0.01, court: court), .transition)
        XCTAssertEqual(CourtPositions.zone(depth: 5.19, court: court), .transition)
        XCTAssertEqual(CourtPositions.zone(depth: 5.2, court: court), .baseline)
    }

    func testKeepsTheTwoMostConfidentOnEachSideAndDropsBystanders() {
        let detections = [
            player(1.5, 1.0, confidence: 0.6),   // near baseline
            player(4.5, 4.0, confidence: 0.9),   // near kitchen line
            player(3.0, 2.0, confidence: 0.3),   // near, third most confident: dropped
            player(2.0, 9.0, confidence: 0.8),   // far kitchen line
            player(9.5, 3.0, confidence: 0.99),  // 3.4 m past the right sideline: a bystander
            player(3.0, -5.0, confidence: 0.99), // 5 m behind the near baseline
            Detection(classID: DetectionClass.ball, confidence: 0.9, box: [100, 100, 110, 110]),
        ]
        let located = CourtPositions.locate(detections, court: court, project: project)
        XCTAssertEqual(located.near.map(\.confidence).sorted(), [0.6, 0.9])
        XCTAssertEqual(located.far.map(\.zone), [.kitchen])
        XCTAssertEqual(located.near.first { $0.confidence == 0.6 }?.zone, .baseline)
    }

    func testSamplesTenTimesASecondAndSummarizesEachSide() {
        // 60 fps for one second: ten samples. Near side: both at the kitchen line for the first
        // half second, then one back at the baseline. Far side: one player, in transition.
        var frames: [FrameDetections] = []
        for index in 0..<60 {
            let time = Double(index) / 60
            let back = time >= 0.5
            frames.append(frame(time, [
                player(1.5, back ? 0.8 : 4.0), player(4.5, 4.2),
                player(3.0, 10.5),
            ]))
        }
        let positions = CourtPositions.measure(frames: frames, court: court, project: project)
        XCTAssertEqual(positions.samples, 10)
        XCTAssertEqual(positions.near.samples, 10)
        XCTAssertEqual(positions.near.positions, 20)
        XCTAssertEqual(positions.near.bothAtKitchenShare ?? -1, 0.5, accuracy: 1e-9)
        XCTAssertEqual(positions.near.zoneShare?.kitchen ?? -1, 15.0 / 20, accuracy: 1e-9)
        XCTAssertEqual(positions.near.zoneShare?.baseline ?? -1, 5.0 / 20, accuracy: 1e-9)
        XCTAssertEqual(positions.far.positions, 10)
        XCTAssertNil(positions.far.bothAtKitchenShare)
        XCTAssertEqual(positions.far.zoneShare?.transition ?? -1, 1, accuracy: 1e-9)
        XCTAssertEqual(positions.far.averageDepthM ?? -1, 10.5 - court.netPositionM, accuracy: 1e-9)
        XCTAssertEqual(positions.grid.counts.reduce(0, +), 30)
    }

    func testUnprojectablePointsAreSkipped() {
        let positions = CourtPositions.measure(frames: [frame(0, [player(3, 2)])], court: court) { _ in nil }
        XCTAssertEqual(positions.samples, 1)
        XCTAssertEqual(positions.near.samples, 0)
        XCTAssertNil(positions.near.zoneShare)
        XCTAssertNil(positions.near.averageDepthM)
    }

    func testDensityPeaksAtOneWhereMostStood() {
        var frames: [FrameDetections] = []
        for index in 0..<30 { frames.append(frame(Double(index) / 10, [player(1.0, 1.0)])) }
        for index in 30..<33 { frames.append(frame(Double(index) / 10, [player(5.0, 12.0)])) }
        let grid = CourtPositions.measure(frames: frames, court: court, project: project).grid
        let density = grid.density()
        XCTAssertEqual(density.max() ?? 0, 1, accuracy: 1e-9)
        func cell(_ x: Double, _ y: Double) -> Int {
            Int(((y - grid.originY) / grid.cellM).rounded(.down)) * grid.columns
                + Int(((x - grid.originX) / grid.cellM).rounded(.down))
        }
        XCTAssertEqual(density[cell(1.0, 1.0)], 1, accuracy: 1e-9)
        XCTAssertGreaterThan(density[cell(5.0, 12.0)], 0.05)
        XCTAssertLessThan(density[cell(5.0, 12.0)], 0.2)
        XCTAssertEqual(density[cell(3.0, 6.7)], 0, accuracy: 1e-6)
    }

    func testRoundTripsThroughJSON() throws {
        let positions = CourtPositions.measure(frames: [frame(0, [player(3, 2), player(2, 10)])], court: court,
                                               project: project)
        let data = try CourtPositions.encoder.encode(positions)
        XCTAssertEqual(try CourtPositions.decoder.decode(CourtPositions.self, from: data), positions)
    }
}

final class CourtPositionsSampleTests: XCTestCase {
    func testSampleHasBothPairsMostlyAtTheLine() {
        let sample = CourtPositions.sample
        XCTAssertEqual(sample.samples, 800)
        for side in [sample.near, sample.far] {
            XCTAssertEqual(side.positions, 1600)
            XCTAssertGreaterThan(side.zoneShare?.kitchen ?? 0, 0.5)
            XCTAssertGreaterThan(side.zoneShare?.baseline ?? 0, 0.1)
            XCTAssertNotNil(side.bothAtKitchenShare)
        }
    }
}
