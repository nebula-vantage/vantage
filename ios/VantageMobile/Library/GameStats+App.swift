import VantageKit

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
            "Vantage couldn’t establish a ball track. Zero detections don’t mean there was no play."
        case .limitedEvidence:
            "Vantage tracked the ball in only part of the clip. These counts may miss some of the play."
        case .heuristic:
            "These patterns come from observed ball movement. Check the video before treating an estimate "
                + "as a finding."
        }
    }
}
