import Foundation
import os
import VantageKit

/// The synthetic sample game, the web's "Sample game": the same stats (the web's
/// `pipeline/vantage/web/demo-stats.json`, bundled as `sample-game-stats.json`;
/// `test_design_parity.py` keeps the copies identical). It has no video and isn't part of the
/// library, so a new player can see what Vantage measures before analyzing a game of their own.
enum SampleGame {
    static let title = "Sample game"
    static let eyebrow = "Pickleball · Synthetic footage"
    static let caption = "Synthetic footage · Not a recorded match."

    static let stats: GameStats? = {
        guard let url = Bundle.main.url(forResource: "sample-game-stats", withExtension: "json") else {
            log.error("sample-game-stats.json is missing from the app bundle")
            return nil
        }
        do {
            return try GameStats.decoder.decode(GameStats.self, from: Data(contentsOf: url))
        } catch {
            log.error("Unreadable sample-game-stats.json: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }()

    private static let log = Logger(subsystem: "Vantage", category: "SampleGame")
}
