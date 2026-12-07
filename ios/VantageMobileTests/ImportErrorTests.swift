import AVFoundation
import XCTest
@testable import VantageMobile

final class ImportErrorTests: XCTestCase {
    private func avError(_ code: AVError.Code) -> NSError {
        NSError(domain: AVFoundationErrorDomain, code: code.rawValue)
    }

    func testDecoderLostInTheBackgroundIsWorthResuming() {
        let error = avError(.decoderTemporarilyUnavailable)
        XCTAssertTrue(RunImporter.isInterruption(error))
        XCTAssertFalse(RunImporter.isUnreadableVideo(error))
        XCTAssertEqual(RunImporter.failureKind(error), "interrupted")
        XCTAssertTrue(RunImporter.message(for: error).contains("Resume"))
    }

    func testFileThatCantBeDecodedIsUnreadable() {
        for code in [AVError.Code.decoderNotFound, .fileFormatNotRecognized, .failedToParse, .undecodableMediaData] {
            let error = avError(code)
            XCTAssertTrue(RunImporter.isUnreadableVideo(error), "\(code)")
            XCTAssertEqual(RunImporter.failureKind(error), "not_a_video")
            XCTAssertEqual(RunImporter.message(for: error), "This file couldn't be opened as a video. Choose another video.")
        }
    }

    func testFullDiskIsAboutSpaceNotTheVideo() {
        let error = avError(.diskFull)
        XCTAssertFalse(RunImporter.isUnreadableVideo(error))
        XCTAssertEqual(RunImporter.failureKind(error), "no_space")
        XCTAssertTrue(RunImporter.message(for: error).contains("enough space"))
    }

    func testOtherFailuresKeepTheVideo() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError)
        XCTAssertFalse(RunImporter.isUnreadableVideo(error))
        XCTAssertFalse(RunImporter.isInterruption(error))
    }
}
