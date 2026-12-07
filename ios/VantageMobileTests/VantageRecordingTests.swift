import XCTest
@testable import VantageMobile

final class VantageRecordingTests: XCTestCase {
    private func run(named sourceName: String) -> AnalysisRun {
        AnalysisRun(id: UUID(), createdAt: .now, sourceName: sourceName, videoFileName: "video.mov", frames: 10,
                    ballFrames: 5, averageMilliseconds: 20, width: 1920, height: 1080, durationSeconds: 1)
    }

    func testTheCamerasOwnNamesAreRecognized() {
        let date = Date(timeIntervalSince1970: 1_796_635_000)
        let name = VantageRecording.fileName(startedAt: date)
        XCTAssertTrue(name.hasPrefix("Match-20"), name)
        XCTAssertTrue(VantageRecording.isRecording(fileName: name), name)
        XCTAssertTrue(VantageRecording.isRecording(fileName: "Match-2026-12-07T091530-1A2B3C.mov"))
        XCTAssertTrue(run(named: name).recordedInVantage)
    }

    func testImportsAreNotRecordings() {
        for name in ["IMG_4021.MOV", "PXL_20261128_014502123.mp4", "Match-final.mov", "Match point.mov",
                     "Match-2026-12-07T091530-1A2B3C copy.mov", "Match-2026-12-07T091530-1A2B3C.mp4"] {
            XCTAssertFalse(VantageRecording.isRecording(fileName: name), name)
        }
    }

    func testDeletingARecordingSaysItsTheOnlyCopy() {
        let recorded = DeleteGameConfirmation.message(for: run(named: "Match-2026-12-07T091530-1A2B3C.mov"))
        XCTAssertTrue(recorded.contains("only here, not in Photos"), recorded)
        let imported = DeleteGameConfirmation.message(for: run(named: "IMG_4021.MOV"))
        XCTAssertTrue(imported.contains("original in Photos or Files isn't touched"), imported)
    }
}
