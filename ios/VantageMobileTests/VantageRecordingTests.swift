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

    func testRemovingAnOriginalTouchesOnlyTheCamerasTakes() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let take = "Match-2026-12-07T091530-1A2B3C.mov"
        for name in [take, "Kept_take.mp4"] {
            try Data([0]).write(to: folder.appending(path: name))
        }
        VantageRecording.removeOriginal(named: take, in: folder)
        VantageRecording.removeOriginal(named: "Kept_take.mp4", in: folder)
        VantageRecording.removeOriginal(named: "../Kept_take.mp4", in: folder)
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        XCTAssertEqual(left, ["Kept_take.mp4"])
    }

    func testDeletingARecordingSaysItsTheOnlyCopy() {
        let recorded = DeleteGameConfirmation.message(for: run(named: "Match-2026-12-07T091530-1A2B3C.mov"))
        XCTAssertTrue(recorded.contains("only here, not in Photos"), recorded)
        let imported = DeleteGameConfirmation.message(for: run(named: "IMG_4021.MOV"))
        XCTAssertTrue(imported.contains("original in Photos or Files isn't touched"), imported)
    }
}
