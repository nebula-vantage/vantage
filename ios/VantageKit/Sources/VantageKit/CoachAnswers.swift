import Foundation

// The coach's practice plans (`_practice_plan`) and its answers to questions (`local_answer`) from
// `pipeline/vantage/coaching.py`: a small curated drill library, and fixed answers chosen by what
// a question mentions and filled in from the report. Nothing is generated and nothing leaves the
// device.

/// An answer from the coach: fixed text filled in from the report, never generated.
public struct CoachAnswer: Codable, Sendable, Hashable {
    public var answer: String
    /// The insights and moments it comes from, by id, to link back to them.
    public var evidenceIds: [String]
}

extension Coach {
    /// The longest question the coach answers, as on the web.
    public static let maxQuestionLength = 2_000

    /// Answers a question about a report. Nil for an empty question, one longer than
    /// `maxQuestionLength` or one with control characters, as the web refuses those.
    public static func answer(_ question: String, report: CoachingReport) -> CoachAnswer? {
        let scalars = question.unicodeScalars
        guard scalars.count <= maxQuestionLength,
              !scalars.contains(where: { $0.value < 32 && $0 != "\n" && $0 != "\t" }) else { return nil }
        let message = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return nil }
        let query = message.lowercased()
        let insights = Dictionary(report.insights.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let answer: String
        let evidence: [String]
        switch Intent(query) {
        case .outOfScope:
            answer = mentions(query, ["injur", "pain", "diagnos"])
                ? "The tracking data cannot assess pain or diagnose an injury. Avoid using these practice suggestions "
                    + "to make a medical decision."
                : "This analysis does not identify players, attribute shots, classify technique, or establish winners "
                    + "and errors. Use the replay to verify what happened; the practice plan offers general exercises "
                    + "rather than a personal performance assessment."
            evidence = ["coverage"]
        case .reliability:
            answer = (insights["coverage"]?.body ?? "") + " " + (report.quality.warnings.first ?? "")
            evidence = ["coverage"]
        case .speed:
            let speed = report.metrics.first { $0.label == "Projected speed" }?.value
            answer = (speed.map { "The average projected speed is \(oneDecimal($0)) km/h. " }
                ?? "A supported average speed is unavailable for this session. ")
                + "This is movement projected onto the court plane, not true airborne ball speed. It does not show "
                + "a player's power or serve speed."
            evidence = ["coverage"]
        case .practice:
            answer = report.drills.map { drill in
                "\(drill.title) (\(drill.minutes) min): \(drill.steps.joined(separator: " ")) Target: \(drill.target)"
            }.joined(separator: "\n\n")
            evidence = report.insights.map(\.id)
        case .moments where report.moments.isEmpty:
            answer = "There are no supported moments to highlight. Review the recording and improve ball visibility "
                + "before treating zero detections as evidence about play."
            evidence = ["coverage"]
        case .moments:
            answer = report.moments.map { "\(clock($0.startS))–\(clock($0.endS)): \($0.title). \($0.reason)" }
                .joined(separator: "\n\n")
            evidence = report.moments.map(\.id)
        case .landings:
            if let landing = insights["landing-review"] {
                answer = landing.body
                evidence = ["landing-review"]
            } else {
                answer = "There are no supported bounce candidates to discuss. That does not establish that no balls "
                    + "landed. Review the video before drawing conclusions about placement."
                evidence = ["coverage"]
            }
        case .overview:
            answer = report.summary + "\n\nThis local evidence assistant uses fixed responses. I can explain the "
                + "practice plan, review moments, ball coverage, projected speed, and candidate landings."
            evidence = report.insights.map(\.id)
        }
        let known = Set(report.insights.map(\.id) + report.moments.map(\.id))
        return CoachAnswer(answer: answer, evidenceIds: evidence.filter(known.contains))
    }

    /// What a question asks about, by the first group of words it mentions, in the web's order.
    private enum Intent {
        case outOfScope, reliability, speed, practice, moments, landings, overview

        init(_ query: String) {
            let outOfScope = ["who won", "winner", "win rate", "score", "my backhand", "my forehand", "my serve",
                              "technique", "which player", "my errors", "my mistakes", "who am i", "identify",
                              "injury", "injured", "pain", "diagnos"]
            let groups: [(Intent, [String])] = [
                (.reliability, ["reliab", "coverage", "accur", "trust", "confiden", "missing", "quality", "detect"]),
                (.speed, ["speed", "fast", "km/h", "mph"]),
                (.practice, ["drill", "practi", "train", "plan", "improv", "next", "work on"]),
                (.moments, ["moment", "watch", "replay", "review", "rally", "rallies", "clip"]),
                (.landings, ["land", "bounce", "placement", "out of bounds", "line call"]),
            ]
            // Questions about coverage or its accuracy score are about the evidence, not out of scope.
            if mentions(query, outOfScope), !mentions(query, ["coverage", "accuracy score"]) {
                self = .outOfScope
            } else {
                self = groups.first { mentions(query, $0.1) }?.0 ?? .overview
            }
        }
    }

    private static func mentions(_ query: String, _ words: [String]) -> Bool {
        words.contains { query.contains($0) }
    }

    // MARK: - Practice plans

    /// The drills for a focus: a recording drill and a video check without enough evidence;
    /// otherwise the focus's exercise first, with the recording drill added when evidence is limited.
    static func practicePlan(focus: CoachingFocus, available: Bool, limited: Bool) -> [CoachingReport.Drill] {
        guard available else { return [Drills.recording, Drills.review] }
        switch focus {
        case .placement:
            return limited ? [Drills.placement, Drills.review, Drills.recording] : [Drills.placement, Drills.review]
        case .review:
            return limited ? [Drills.review, Drills.recording] : [Drills.review, Drills.consistency]
        case .consistency:
            return limited ? [Drills.consistency, Drills.review, Drills.recording] : [Drills.consistency, Drills.review]
        }
    }

    private enum Drills {
        static let recording = CoachingReport.Drill(
            id: "clear-recording", title: "Capture a clearer reference", minutes: 5,
            why: "Better observed evidence makes the next review more useful.",
            steps: ["Keep the camera fixed with all four court corners visible.",
                    "Record a short exchange in good light and review whether the ball is visible.",
                    "Run analysis again and check coverage before comparing results."],
            target: "One short clip with visible ball movement and stable court calibration.")
        static let review = CoachingReport.Drill(
            id: "replay-one-pattern", title: "Watch, name, repeat", minutes: 5,
            why: "A video check helps separate actual play from tracking gaps.",
            steps: ["Watch a highlighted exchange once at normal speed, then replay it slowly.",
                    "Check whether detected crossings and candidate landings match the video.",
                    "Write down one pattern you can see and choose a practice cue from it."],
            target: "One video-verified observation and one cue for the next session.")
        static let consistency = CoachingReport.Drill(
            id: "cooperative-rally", title: "Build a controlled rally", minutes: 10,
            why: "A neutral consistency exercise gives you a repeatable practice goal; it is not a diagnosis of this "
                + "session.",
            steps: ["With a partner, choose a comfortable pace and a large target area.",
                    "Count successful exchanges together, resetting the count when the rally stops.",
                    "Complete three rounds and record your best controlled sequence."],
            target: "10 consecutive controlled exchanges; adjust the target to your current level.")
        static let placement = CoachingReport.Drill(
            id: "large-target-placement", title: "Choose a generous landing target", minutes: 10,
            why: "Manual target tracking gives you a placement measure that the current video estimates cannot provide.",
            steps: ["Agree on a large target area comfortably inside the court lines.",
                    "Take 10 controlled feeds and have a partner count confirmed target landings.",
                    "Repeat for a second set at the same pace, keeping the target unchanged."],
            target: "Record confirmed target landings out of 10 for each set; use your own first set as the reference.")
    }
}
