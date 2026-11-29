import VantageKit

extension GameStats {
    /// These stats when the analysis saw the ball at all, otherwise nil. With no ball evidence the
    /// pipeline still writes 0 rallies, 0 shots and 0 bounces, which mean "not measured", not "none".
    var measured: GameStats? { quality.status == .insufficientEvidence ? nil : self }
}

extension Quality.Status {
    /// How much to trust the estimates, as the web's label beside "About these estimates".
    var label: String {
        switch self {
        case .insufficientEvidence: "Insufficient evidence"
        case .limitedEvidence: "Limited evidence"
        case .heuristic: "Estimated observations"
        }
    }

    /// What that means for reading them, as the web's tracking quality note.
    var note: String {
        switch self {
        case .insufficientEvidence:
            "This game needs more ball observations. Zero estimates don't mean there was no play."
        case .limitedEvidence:
            "The ball is visible in a limited share of frames. Use these estimates as a starting point "
                + "for video review."
        case .heuristic:
            "These patterns come from observed ball movement. Check the video before treating an estimate "
                + "as a finding."
        }
    }
}
