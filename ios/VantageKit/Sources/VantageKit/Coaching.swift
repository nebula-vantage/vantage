import Foundation

// The desktop app's local coach (`pipeline/vantage/coaching.py`), ported so the iPhone coaches
// from its own measurements: `build_report` and `_practice_plan` here, `local_answer` in
// CoachAnswers.swift. It reads only the game's statistics and runs entirely on the device, with
// no model and no network. Reports describe the session, both sides together, never an identified
// player's skill; drills are exercises to try, not diagnoses. The words and choices are the web's,
// checked against reports the Python coach writes (CoachingParityTests, Fixtures/coaching.json).

/// What a coaching review concentrates on, as the web's Coaching focus (Consistency, Placement,
/// Video review). It reorders the insights and moments and picks the practice plan; the evidence
/// stays the same.
public enum CoachingFocus: String, CaseIterable, Codable, Sendable {
    case consistency, placement, review
}

/// One game's coaching review, with the shape and words of the web's report (coaching schema 1).
public struct CoachingReport: Codable, Sendable, Hashable {
    /// How much ball evidence the review stands on (the report's `quality`).
    public struct EvidenceQuality: Codable, Sendable, Hashable {
        public var status: Quality.Status
        /// Share of video frames with an observed ball.
        public var coverage: Double
        /// "Estimated observations", "Limited ball evidence" or "Not enough ball evidence".
        public var label: String
        /// The coach's caveats first, then the analysis's own.
        public var warnings: [String]
    }

    /// A measurement as the web's coaching tiles show it. `value` is nil when it can't be measured,
    /// or counted from so little of the ball.
    public struct Metric: Codable, Sendable, Hashable {
        public var label: String
        public var value: Double?
        public var unit: String
        public var detail: String
    }

    /// A measurement an insight rests on ("Observed video frames: 66.0%").
    public struct Evidence: Codable, Sendable, Hashable {
        public var label: String
        public var value: String
    }

    public struct Insight: Codable, Sendable, Hashable, Identifiable {
        /// "coverage", "rally-reference" or "landing-review".
        public var id: String
        public var title: String
        public var body: String
        public var evidence: [Evidence]
        /// The review moment it points to, if any.
        public var momentId: String?
    }

    /// A stretch of the video worth watching again.
    public struct Moment: Codable, Sendable, Hashable, Identifiable {
        public enum Kind: String, Codable, Sendable { case rally, bounce }
        /// "rally-3", "bounce-984".
        public var id: String
        public var title: String
        public var reason: String
        public var startS: Double
        public var endS: Double
        public var rallyId: Int?
        /// The rally's ball coverage; nil for a landing.
        public var coverage: Double?
        public var kind: Kind
    }

    public struct Drill: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var title: String
        public var minutes: Int
        public var why: String
        public var steps: [String]
        public var target: String
    }

    public var focus: CoachingFocus
    public var headline: String
    public var summary: String
    public var quality: EvidenceQuality
    public var metrics: [Metric]
    /// At most three, in the focus's order.
    public var insights: [Insight]
    /// At most three, in the focus's order.
    public var moments: [Moment]
    public var drills: [Drill]
    public var suggestedQuestions: [String]

    /// Minutes of the whole practice plan ("15 MIN PLAN").
    public var planMinutes: Int { drills.reduce(0) { $0 + $1.minutes } }

    public func moment(_ id: String?) -> Moment? { moments.first { $0.id == id } }
}

public enum Coach {
    /// The questions offered under Ask your coach, as on the web.
    public static let suggestedQuestions = [
        "What should I practice next?",
        "Which moment should I review?",
        "How reliable are these observations?",
    ]
    /// A count's caption when the ball was seen too little to count.
    static let uncounted = "Too little ball tracking to count"
    /// The command line's caveat for COCO models. The phone runs the trained pickleball model, so
    /// the desktop drops it, as for any analysis by that model.
    static let cocoNote = "; COCO may miss pickleballs and paddles."

    /// The review of a game for a focus. `synthetic` marks the sample game, whose summary then says
    /// it isn't a real match.
    public static func report(for stats: GameStats, focus: CoachingFocus = .consistency,
                              synthetic: Bool = false) -> CoachingReport {
        let game = MeasuredGame(stats)
        var insights = [coverageInsight(game)]
        var moments: [CoachingReport.Moment] = []
        let rallies = rallyReview(game)
        moments += rallies.moments
        insights += rallies.insights
        let landings = landingReview(game)
        moments += landings.moments
        insights += landings.insights
        switch focus {
        case .placement:
            insights = stableSorted(insights) { ($0.id != "landing-review" ? 2 : 0) + ($0.id != "coverage" ? 1 : 0) }
            moments = stableSorted(moments) { $0.kind != .bounce ? 1 : 0 }
        case .consistency where !game.limited:
            insights = stableSorted(insights) { $0.id != "rally-reference" ? 1 : 0 }
        default:
            break
        }
        var drills = practicePlan(focus: focus, available: game.available, limited: game.limited)
        let (headline, summary) = takeaway(game, focus: focus, synthetic: synthetic)
        if game.available, focus == .consistency, game.played.isEmpty,
           let index = drills.firstIndex(where: { $0.id == "replay-one-pattern" }) {
            drills[index].steps[0] = "Choose a short part of your recording and watch it once at normal speed, "
                + "then replay it slowly."
        }
        return CoachingReport(
            focus: focus, headline: headline, summary: summary, quality: evidenceQuality(game),
            metrics: metrics(game), insights: Array(insights.prefix(3)), moments: Array(moments.prefix(3)),
            drills: drills, suggestedQuestions: suggestedQuestions)
    }

    // MARK: - Report parts

    private static let labels: [Quality.Status: String] = [
        .insufficientEvidence: "Not enough ball evidence",
        .limitedEvidence: "Limited ball evidence",
        .heuristic: "Estimated observations",
    ]

    private static func evidenceQuality(_ game: MeasuredGame) -> CoachingReport.EvidenceQuality {
        var warnings = [
            "Net crossings and rally boundaries are estimates, not official shots or scoring.",
            "Bounce candidates need video review; an OUT candidate is not a confirmed error.",
            "This session has no player attribution, shot-type labels, or technique analysis.",
            "Observation coverage measures visibility, not detection accuracy.",
        ]
        if game.limited {
            warnings.insert("Missing detections can hide play or split rallies; zero counts do not prove nothing happened.",
                            at: 0)
        }
        var seen = Set<String>()
        warnings = (warnings + game.warnings).filter { seen.insert($0).inserted }
        return .init(status: game.status, coverage: game.coverage, label: labels[game.status] ?? "", warnings: warnings)
    }

    private static func metrics(_ game: MeasuredGame) -> [CoachingReport.Metric] {
        // With too little of the ball seen, zero would only mean it was missed (four players
        // rallying read "0 rallies"), so the count says so instead.
        func count(_ label: String, _ value: Int, _ detail: String) -> CoachingReport.Metric {
            if game.available, !(game.limited && value == 0) {
                return .init(label: label, value: Double(value), unit: "", detail: detail)
            }
            return .init(label: label, value: nil, unit: "", detail: uncounted)
        }
        return [
            count("Estimated rallies", game.rallyCount, "Grouped by ball loss or inactivity; not official points."),
            count("Net crossings", game.shotCount, "Supported projected crossings; not paddle impacts."),
            .init(label: "Ball observed", value: rounded(game.coverage * 100), unit: "%",
                  detail: "Share of video frames with an observed ball."),
            .init(label: "Projected speed", value: game.available ? game.speedKmh.map { rounded($0) } : nil,
                  unit: "km/h", detail: "Court-plane projection; not true airborne ball speed."),
        ]
    }

    private static func coverageInsight(_ game: MeasuredGame) -> CoachingReport.Insight {
        let body = game.available
            ? "This is a partial sample of play. Missing detections can shorten exchanges or hide landings; "
                + "coverage is not an accuracy score."
            : "There is not enough evidence to assess play. Review the recording and tracking before drawing conclusions."
        return .init(
            id: "coverage",
            title: game.available ? "Read the session through its coverage" : "Start with clearer ball evidence",
            body: "The ball was observed in \(percent(game.coverage)) of frames. " + body,
            evidence: [.init(label: "Observed video frames", value: percent(game.coverage, decimals: 1)),
                       .init(label: "Evidence status", value: labels[game.status] ?? "")])
    }

    /// The longest supported exchange as a reference, and the shortest other one to compare.
    private static func rallyReview(_ game: MeasuredGame)
        -> (moments: [CoachingReport.Moment], insights: [CoachingReport.Insight]) {
        let candidates = game.supported.isEmpty ? game.played : game.supported
        guard game.available, var best = candidates.first else { return ([], []) }
        // Python's max(): the first with the most crossings, then the most coverage.
        for rally in candidates.dropFirst()
        where (rally.shots, rally.ballObservationCoverage) > (best.shots, best.ballObservationCoverage) {
            best = rally
        }
        let supported = !game.supported.isEmpty
        let momentID = "rally-\(best.id)"
        var moments = [CoachingReport.Moment(
            id: momentID, title: "Rally \(best.id) · \(count(best.shots, "estimated crossing"))",
            reason: supported ? "Use the longest supported exchange as a review reference."
                : "Coverage is sparse; inspect this candidate exchange before interpreting it.",
            startS: best.startS, endS: best.endS, rallyId: best.id, coverage: best.ballObservationCoverage, kind: .rally)]
        let insight = CoachingReport.Insight(
            id: "rally-reference",
            title: supported ? "Find a repeatable exchange to study" : "Check how missing detections affect an exchange",
            body: "Rally \(best.id) contains \(count(best.shots, "estimated net crossing")) over "
                + "\(oneDecimal(best.endS - best.startS)) seconds, with \(percent(best.ballObservationCoverage)) ball "
                + "coverage. Watch the sequence and choose one repeatable pattern to practice. These measurements do "
                + "not identify who played a shot or why the rally ended.",
            evidence: [.init(label: "Review window", value: "\(clock(best.startS))–\(clock(best.endS))"),
                       .init(label: "Rally ball coverage", value: percent(best.ballObservationCoverage, decimals: 1))],
            momentId: momentID)
        let others = game.supported.filter { $0.id != best.id }
        if var shortest = others.first {
            // Python's min(): the first with the fewest crossings, then the earliest.
            for rally in others.dropFirst() where (rally.shots, rally.startS) < (shortest.shots, shortest.startS) {
                shortest = rally
            }
            moments.append(.init(
                id: "rally-\(shortest.id)", title: "Compare rally \(shortest.id)",
                reason: "Compare with the reference exchange; a shorter detected sequence is not proof of a mistake.",
                startS: shortest.startS, endS: shortest.endS, rallyId: shortest.id,
                coverage: shortest.ballObservationCoverage, kind: .rally))
        }
        return (moments, [insight])
    }

    /// A near-line landing to check, else one projected out, else the first.
    private static func landingReview(_ game: MeasuredGame)
        -> (moments: [CoachingReport.Moment], insights: [CoachingReport.Insight]) {
        let bounces = game.available ? game.bounces : []
        guard let first = bounces.first else { return ([], []) }
        let uncertain = bounces.filter { $0.qualityFlags.contains("near_boundary") }
        let outside = bounces.filter { $0.call == .out }
        let candidate = uncertain.first ?? outside.first ?? first
        let momentID = "bounce-\(candidate.frameIndex)"
        let moment = CoachingReport.Moment(
            id: momentID, title: uncertain.isEmpty ? "Review a candidate landing" : "Check a near-line landing",
            reason: "Confirm the contact and location in the video. This is an unverified bounce candidate.",
            startS: max(0, candidate.timeS - 2), endS: min(game.durationS, candidate.timeS + 2), kind: .bounce)
        let insight = CoachingReport.Insight(
            id: "landing-review", title: "Review placement before changing your target",
            body: "The tracker found \(count(bounces.count, "bounce candidate")): \(bounces.count - outside.count) "
                + "projected inside and \(outside.count) outside the court. \(uncertain.count) "
                + "\(uncertain.count == 1 ? "is" : "are") marked near a boundary. Check these locations in the video; "
                + "they are not verified line calls, an error rate, or a complete map of either player's shots.",
            evidence: [.init(label: "Bounce candidates", value: "\(bounces.count)"),
                       .init(label: "Near a boundary", value: "\(uncertain.count)")],
            momentId: momentID)
        return ([moment], [insight])
    }

    /// The headline and summary; the sample game's summary first says it isn't a real match.
    private static func takeaway(_ game: MeasuredGame, focus: CoachingFocus, synthetic: Bool) -> (String, String) {
        let (headline, summary) = takeaway(game, focus: focus)
        return (headline, (synthetic ? "Synthetic demo data — this is not an analysis of a real match. " : "") + summary)
    }

    private static func takeaway(_ game: MeasuredGame, focus: CoachingFocus) -> (String, String) {
        let duration = clock(game.durationS)
        if !game.available {
            return ("Build a clearer picture of your session",
                    "This \(duration) recording does not contain enough ball evidence for play-specific coaching. "
                        + "Start with a short review and a cleaner recording.")
        }
        switch focus {
        case .placement:
            return ("Turn reviewed landings into a practice target",
                    "Review \(count(game.bounces.count, "candidate landing")) from this \(duration) session, then choose "
                        + "a controlled placement exercise. All suggestions are for practice; player-specific accuracy is "
                        + "not measured.")
        case .review:
            return ("Find one useful pattern in the replay",
                    "Use the timestamped evidence from this \(duration) session to review an exchange, check the "
                        + "tracking, and choose one thing to repeat in practice.")
        case .consistency where game.played.isEmpty:
            return ("Review the recording before choosing a practice goal",
                    "There is no supported exchange to highlight from this \(duration) session. Missing detections can "
                        + "hide play; zero estimates do not mean no play occurred. Review the recording and ball "
                        + "tracking before choosing a general practice exercise.")
        case .consistency:
            return ("Build your next session around a repeatable rally",
                    "This \(duration) session contains \(count(game.rallyCount, "estimated rally", "estimated rallies")) "
                        + "and \(count(game.shotCount, "supported net crossing")). Review a reference exchange, then "
                        + "practice keeping a controlled rally going.")
        }
    }

    // MARK: - Formatting, as the Python coach writes numbers

    /// "1 estimated rally", "3 estimated rallies".
    static func count(_ number: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(number) \(number == 1 ? singular : plural ?? singular + "s")"
    }

    /// "1:05": whole seconds, cut rather than rounded, as Python's `int()` and the web's moment times.
    public static func clock(_ seconds: Double) -> String {
        let whole = seconds.isFinite ? Int(max(0, seconds)) : 0
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }

    /// Python's `f"{x:.0%}"` ("66%") and `f"{x:.1%}"` ("66.0%"): both multiply by 100 and round
    /// the result correctly, ties to even.
    static func percent(_ fraction: Double, decimals: Int = 0) -> String {
        String(format: "%.\(decimals)f%%", fraction * 100)
    }

    /// Python's `f"{x:.1f}"`.
    static func oneDecimal(_ value: Double) -> String { String(format: "%.1f", value) }

    /// Python's `round(x, 1)`: the decimal printf rounds to, read back.
    static func rounded(_ value: Double) -> Double { Double(oneDecimal(value)) ?? value }

    /// Python's `sort(key=…)`, which keeps tied items in order.
    private static func stableSorted<T>(_ items: [T], by rank: (T) -> Int) -> [T] {
        items.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}

/// A game's statistics as the coach reads them, normalized as the desktop's `validate_stats`
/// does: a status never better than the ball coverage supports, no speed without valid speed
/// samples, rallies by start and bounces by time.
struct MeasuredGame {
    let status: Quality.Status
    let coverage: Double
    let durationS: Double
    let rallyCount: Int
    let shotCount: Int
    let speedKmh: Double?
    /// Rallies with at least one crossing, by start.
    let played: [Rally]
    /// Of those, the ones with the ball seen in at least 30% of their frames.
    let supported: [Rally]
    /// Bounce candidates by time.
    let bounces: [Bounce]
    /// The analysis's caveats.
    let warnings: [String]

    var available: Bool { status != .insufficientEvidence }
    var limited: Bool { status != .heuristic }

    init(_ stats: GameStats) {
        let quality = stats.quality
        coverage = quality.ballDetectionCoverage
        var status = quality.status
        if coverage == 0 || quality.observedFrames == 0 {
            status = .insufficientEvidence
        } else if coverage < 0.3, status == .heuristic {
            status = .limitedEvidence
        }
        self.status = status
        durationS = stats.video.durationS
        rallyCount = stats.rallyCount
        shotCount = stats.shotCount
        speedKmh = quality.validSpeedDurationS == 0 || quality.validSpeedCoverage == 0 ? nil : stats.avgBallSpeedKmh
        played = stats.rallies.sorted { ($0.startS, $0.id) < ($1.startS, $1.id) }.filter { $0.shots > 0 }
        supported = played.filter { $0.ballObservationCoverage >= 0.3 && !$0.qualityFlags.contains("low_ball_coverage") }
        bounces = stats.inOutCalls.enumerated()
            .sorted { ($0.element.timeS, $0.offset) < ($1.element.timeS, $1.offset) }
            .map(\.element)
        warnings = quality.warnings.map { $0.replacingOccurrences(of: Coach.cocoNote, with: ".") }
    }
}
