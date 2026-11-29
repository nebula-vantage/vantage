import Foundation
import XCTest
@testable import VantageKit

/// Same cases as the web app's pipeline/tests/test_game_names.py.
final class GameNameTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar
    }()

    private var saturdayEvening: Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 19, minute: 5))!
    }

    private func name(_ fileName: String) -> String {
        GameName.make(fileName: fileName, analyzedAt: saturdayEvening, calendar: calendar)
    }

    func testDeviceNamesBecomeTheDayAndTime() {
        for fileName in [
            "IMG_4021.MOV", "IMG_E4021.mov", "MVI_0042.MP4", "DSC_0012.mp4", "DSCN0012.AVI",
            "GX010123.MP4", "GOPR0042.MP4", "DJI_0001.MP4", "VID-0001.mp4", "Video 1.mov",
            "trim.4B2A9C1D-77E0-4C55-9D2A-7F1E2B3C4D5E.MOV", "RPReplay_Final1690000000.MP4",
            "Screen Recording 2026-11-28 at 7.05.12 PM.mov", "1700000000.mp4",
            "4b2a9c1d-77e0-4c55-9d2a-7f1e2b3c4d5e.mp4",
        ] {
            XCTAssertEqual(name(fileName), "Saturday evening game", fileName)
        }
    }

    func testATimestampInTheFileNameWinsOverTheAnalysisTime() {
        XCTAssertEqual(name("PXL_20261126_073015123.mp4"), "Thursday morning game")
        XCTAssertEqual(name("VID_20261127_134501.mp4"), "Friday afternoon game")
        XCTAssertEqual(name("20261129_221500.mp4"), "Sunday night game")
        // Not a real date: fall back to when it was analyzed.
        XCTAssertEqual(name("VID_20261399_250000.mp4"), "Saturday evening game")
    }

    func testNamesPeopleWroteAreKeptAndReadAsWords() {
        let cases = [
            "Weekend match.mp4": "Weekend match",
            "../Weekend match.mp4": "Weekend match",
            "C:\\Videos\\Sam vs PJ.mov": "Sam vs PJ",
            "indoor_doubles_fwuks_0500_long_mid_baseline.mp4": "Indoor doubles fwuks 0500 long mid baseline",
            "tuesday-league-final.mov": "Tuesday league final",
            "Finals - game 2.mp4": "Finals - game 2",
            "Mixed   doubles__semis.webm": "Mixed doubles semis",
            "Videos of the finals.mp4": "Videos of the finals",
            "Clipper Cup.mp4": "Clipper Cup",
            "no-suffix": "No suffix",
        ]
        for (fileName, expected) in cases {
            XCTAssertEqual(name(fileName), expected, fileName)
        }
    }

    func testTheRecordingTimeNamesCameraFilesOnly() {
        let played = calendar.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 10, minute: 15))!
        func name(_ fileName: String) -> String {
            GameName.make(fileName: fileName, analyzedAt: saturdayEvening, recordedAt: played, calendar: calendar)
        }
        XCTAssertEqual(name("IMG_6001.MOV"), "Saturday morning game")
        XCTAssertEqual(name("League final.mov"), "League final")
        // A time in the file name is the recording time too, and wins.
        XCTAssertEqual(name("PXL_20261126_073015123.mp4"), "Thursday morning game")
    }

    func testLongNamesAreCutToTheStoredLength() {
        XCTAssertEqual(name(String(repeating: "A", count: 200) + ".mp4").count, 120)
    }

    func testPartsOfTheDay() {
        XCTAssertEqual(
            [4, 5, 11, 12, 16, 17, 20, 21, 23].map(GameName.partOfDay(hour:)),
            ["night", "morning", "morning", "afternoon", "afternoon", "evening", "evening", "night", "night"]
        )
    }

    func testTheRecordedClockTimeIsKeptAcrossTimeZones() {
        // Recorded at 10:15 in Vancouver (-08:00); this phone is in Toronto.
        let date = GameName.recordedWallClock("2026-11-28T10:15:00-0800", in: calendar.timeZone)
        XCTAssertEqual(date.map { calendar.component(.hour, from: $0) }, 10)
        XCTAssertEqual(date.map { GameName.timeName($0, calendar: calendar) }, "Saturday morning game")
        XCTAssertNil(GameName.recordedWallClock("Sat, 28 Nov 2026", in: calendar.timeZone))
    }
}
