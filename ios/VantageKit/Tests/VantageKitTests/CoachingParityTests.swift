import Foundation
import XCTest
@testable import VantageKit

/// The iPhone's coach writes what the web app's Python coach writes, word for word: the report
/// for each focus and the answer to each question, for the sample game, two games the desktop
/// engine measured and variants that reach the coach's other branches (Fixtures/coaching.json).
/// Regenerate the fixture with tools/coreml/make_coaching_fixtures.py.
final class CoachingParityTests: XCTestCase {
    private struct Fixture: Decodable {
        struct Answer: Decodable {
            let question: String
            let answer: String
            let evidenceIds: [String]
        }

        struct Game: Decodable {
            let name: String
            let synthetic: Bool
            /// The statistics, or the stats parity fixture whose expected statistics they are.
            let stats: GameStats?
            let statsFixture: String?
            let reports: [String: CoachingReport]
            let answers: [String: [Answer]]
        }

        let questions: [String]
        let cases: [Game]
    }

    private struct StatsFixture: Decodable {
        struct Expected: Decodable { let stats: GameStats }
        let expected: Expected
    }

    func testReportsAndAnswersMatchThePythonCoach() throws {
        let fixture = try load(Fixture.self, "coaching.json")
        XCTAssertEqual(fixture.cases.count, 11)
        for game in fixture.cases {
            let stats = try XCTUnwrap(try game.stats ?? game.statsFixture.map { try load(StatsFixture.self, $0).expected.stats },
                                      game.name)
            for focus in CoachingFocus.allCases {
                let label = "\(game.name), \(focus)"
                let expected = try XCTUnwrap(game.reports[focus.rawValue], label)
                let report = Coach.report(for: stats, focus: focus, synthetic: game.synthetic)
                assertSame(report, expected, label)
                let answers = try XCTUnwrap(game.answers[focus.rawValue], label)
                XCTAssertEqual(answers.map(\.question), fixture.questions, label)
                for expected in answers {
                    let answer = try XCTUnwrap(Coach.answer(expected.question, report: report), "\(label): \(expected.question)")
                    XCTAssertEqual(answer.answer, expected.answer, "\(label): \(expected.question)")
                    XCTAssertEqual(answer.evidenceIds, expected.evidenceIds, "\(label): \(expected.question)")
                }
            }
        }
    }

    /// Field by field, so a difference names the part that differs.
    private func assertSame(_ report: CoachingReport, _ expected: CoachingReport, _ label: String,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(report.focus, expected.focus, label, file: file, line: line)
        XCTAssertEqual(report.headline, expected.headline, label, file: file, line: line)
        XCTAssertEqual(report.summary, expected.summary, label, file: file, line: line)
        XCTAssertEqual(report.quality, expected.quality, label, file: file, line: line)
        XCTAssertEqual(report.metrics, expected.metrics, label, file: file, line: line)
        XCTAssertEqual(report.insights.map(\.id), expected.insights.map(\.id), label, file: file, line: line)
        for (insight, wanted) in zip(report.insights, expected.insights) {
            XCTAssertEqual(insight, wanted, "\(label), \(wanted.id)", file: file, line: line)
        }
        XCTAssertEqual(report.moments, expected.moments, label, file: file, line: line)
        XCTAssertEqual(report.drills, expected.drills, label, file: file, line: line)
        XCTAssertEqual(report.suggestedQuestions, expected.suggestedQuestions, label, file: file, line: line)
        XCTAssertEqual(report, expected, label, file: file, line: line)
    }

    private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try GameStats.decoder.decode(type, from: Data(contentsOf: folder.appending(path: name)))
    }
}
