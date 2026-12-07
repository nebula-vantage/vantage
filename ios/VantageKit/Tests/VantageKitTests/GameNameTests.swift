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
            "4b2a9c1d-77e0-4c55-9d2a-7f1e2b3c4d5e.mp4", "C0042.MP4", "video.mp4", "Movie 2.mov",
            "untitled.mov",
        ] {
            XCTAssertEqual(name(fileName), "Saturday evening game", fileName)
        }
    }

    func testSeparatorsAroundACameraNameAreIgnored() {
        // "clip_" is a bare "clip", as a camera names it. Kept as "Clip", it would read as a camera
        // name the next time, which the web app does when it lists saved games.
        for fileName in [
            "clip__.mov", "_video.mp4", "video-.mp4", "untitled_3_.mov", "-IMG_4021-.MOV", "untitled\t3.mov",
            "img__20261128__20261128_img_.mp4",
        ] {
            XCTAssertEqual(name(fileName), "Saturday evening game", fileName)
        }
    }

    func testEveryMadeNameReadsBackUnchanged() {
        for fileName in [
            "IMG_4021.MOV", "clip__.mov", "_video.mp4", "clipboard.mp4", "Clipper Cup.mp4", "C0042 finals.mp4",
            "Video of the final.mov", "no-suffix", "Mixed   doubles__semis.webm", "tuesday-league-final.mov",
            "Finals - game 2.mp4", "2026-05-01-doubles.mp4", "round_01.mp4", "Video\tof the final.mov",
            // Cut to 120 characters, these lose their only spaces, which kept their dashes.
            String(repeating: "league-night-", count: 12) + "final round.mp4",
            "a-b " + String(repeating: "x", count: 130) + ".mp4",
        ] {
            let made = name(fileName)
            XCTAssertEqual(name(made), made, fileName)
        }
    }

    func testATimestampInTheFileNameWinsOverTheAnalysisTime() {
        XCTAssertEqual(name("VID_20261126_073015.mp4"), "Thursday morning game")
        XCTAssertEqual(name("VID_20261127_134501.mp4"), "Friday afternoon game")
        XCTAssertEqual(name("20261129_221500.mp4"), "Sunday night game")
        // Not a real date: fall back to when it was analyzed.
        XCTAssertEqual(name("VID_20261399_250000.mp4"), "Saturday evening game")
        // With separators, as WhatsApp writes it.
        XCTAssertEqual(name("WhatsApp Video 2026-11-26 at 07.30.15.mp4"), "Thursday morning game")
        XCTAssertEqual(name("2026-11-26 07.30.15.mov"), "Thursday morning game")
    }

    func testTwelveHourTimesAreReadAsSuch() {
        XCTAssertEqual(name("Screen Recording 2026-11-28 at 10.05.12 PM.mov"), "Saturday night game")
        XCTAssertEqual(name("Screen Recording 2026-11-28 at 7.05.12 PM.mov"), "Saturday evening game")
        XCTAssertEqual(name("Screen Recording 2026-11-28 at 12.30.00 AM.mov"), "Saturday night game")
        XCTAssertEqual(name("Screen Recording 2026-11-28 at 12.30.00 PM.mov"), "Saturday afternoon game")
    }

    func testPixelNamesAreUTCTimes() {
        // 00:05 UTC on Nov 29 is 19:05 on Saturday Nov 28 in Toronto (the tests' time zone).
        XCTAssertEqual(name("PXL_20261129_000500123.mp4"), "Saturday evening game")
    }

    func testVantageCameraNamesAreUTCTimes() {
        // The app's camera names a take by when it started, in UTC: 00:05 UTC on Nov 29 is 19:05
        // on Saturday Nov 28 in Toronto.
        XCTAssertEqual(name("Match-2026-11-29T000500-4F2A9C.mov"), "Saturday evening game")
        XCTAssertEqual(name("Match-2026-11-26T123015-0B1C2D.mov"), "Thursday morning game")
        // Names people give their matches are kept.
        XCTAssertEqual(name("Match-point-final.mov"), "Match point final")
        XCTAssertEqual(name("Match 2026-11-28.mov"), "Match 2026-11-28")
    }

    func testFileNameDatesAreGregorianWhateverThePhonesCalendar() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = calendar.timeZone
        XCTAssertEqual(GameName.make(fileName: "VID_20261127_134501.mp4", analyzedAt: saturdayEvening, calendar: buddhist),
                       "Friday afternoon game")
    }

    func testNamesWithACameraLikeWordAreKept() {
        XCTAssertEqual(name("C0042 finals.mp4"), "C0042 finals")
        XCTAssertEqual(name("Video of the final.mov"), "Video of the final")
        XCTAssertEqual(name("clipboard.mp4"), "Clipboard")
    }

    func testNamesPeopleWroteAreKeptAndReadAsWords() {
        let cases = [
            "Weekend match.mp4": "Weekend match",
            "../Weekend match.mp4": "Weekend match",
            "C:\\Videos\\Sam vs PJ.mov": "Sam vs PJ",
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

    func testLongCodedNamesToolsMakeBecomeTheDayAndTime() {
        // Four or more parts joined by underscores or dashes, one a code (a four-digit zero-padded
        // number, or nine or more digits): a tool or a dataset named it, not the player.
        for fileName in [
            "indoor_doubles_fwuks_0500_long_mid_baseline.mp4",
            "burlington_gold_0300_low_steep_corner.mp4",
            "court-cam-export-1700000000.mp4",
        ] {
            XCTAssertEqual(name(fileName), "Saturday evening game", fileName)
        }
        // Names people number themselves, short names, and names with spaces are the player's.
        let kept = [
            "round_01.mp4": "Round 01",
            "Club_Finals_Game_01.mp4": "Club Finals Game 01",
            "league-night-week-03.mov": "League night week 03",
            "tournament_round_2_court_07.mp4": "Tournament round 2 court 07",
            "smith-jones-vs-lee-02.mp4": "Smith jones vs lee 02",
            "2026-05-01-doubles.mp4": "2026 05 01 doubles",
            "sunday-doubles-round-robin-game-2.mp4": "Sunday doubles round robin game 2",
            "Finals 0500 doubles final cut.mp4": "Finals 0500 doubles final cut",
        ]
        for (fileName, expected) in kept {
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
        XCTAssertEqual(name("VID_20261126_073015.mp4"), "Thursday morning game")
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
