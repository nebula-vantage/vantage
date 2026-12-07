import Foundation

// The estimated 3D replay of one game, as the desktop's pipeline/vantage/replay.py builds it and
// the web app's replay.js draws it: the same keys and shapes as the web's replay JSON (version 1),
// so a desktop replay decodes and the parity tests can compare the two.
//
// Conventions (replay.py's): court metres with the origin at the near-left outer corner, x across
// the court, y toward the far baseline, z up; times in seconds from the start of the video. The
// ball is analytic: gravity-only flight pieces, each X(τ) = p0 + v0·τ + ½·g·τ² for τ = t − t0 in
// [0, t1 − t0], with g straight down. Players are court positions sampled `playerRateHz` times a
// second, nil where nobody was placed. Every value is an estimate for review, not a measurement.

/// A point or direction in court space, metres. Encoded as `[x, y, z]`.
public struct CourtVector: Codable, Sendable, Hashable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(x: Double, y: Double, z: Double) { self.x = x; self.y = y; self.z = z }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        x = try container.decode(Double.self)
        y = try container.decode(Double.self)
        z = try container.decode(Double.self)
        guard container.isAtEnd else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected [x, y, z].")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(x)
        try container.encode(y)
        try container.encode(z)
    }

    public static func + (a: CourtVector, b: CourtVector) -> CourtVector { CourtVector(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    public static func - (a: CourtVector, b: CourtVector) -> CourtVector { CourtVector(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    public static func * (a: CourtVector, s: Double) -> CourtVector { CourtVector(x: a.x * s, y: a.y * s, z: a.z * s) }
    public var length: Double { (x * x + y * y + z * z).squareRoot() }
}

public struct MatchReplay: Codable, Sendable, Hashable {
    /// replay.py's REPLAY_VERSION.
    public static let currentVersion = 1

    public var version: Int
    /// "estimated_3d_reconstruction".
    public var measurementType: String
    public var court: Court
    public var gravityMS2: Double
    public var video: Video
    public var rallies: [Rally]
    /// Generated play (the sample game), not a reconstruction of a recorded one.
    public var synthetic: Bool
    /// The recording's own viewpoint.
    public var camera: Camera
    public var players: [Player]
    public var playerRateHz: Double
    /// Flight pieces in time order; neighbours share their boundary time.
    public var ball: [BallPiece]
    /// Bounces, net crossings and hits, in time order.
    public var events: [Event]
    public var quality: Quality

    public init(version: Int = currentVersion, measurementType: String = "estimated_3d_reconstruction", court: Court,
                gravityMS2: Double, video: Video, rallies: [Rally], synthetic: Bool, camera: Camera,
                players: [Player], playerRateHz: Double, ball: [BallPiece], events: [Event], quality: Quality) {
        self.version = version; self.measurementType = measurementType; self.court = court
        self.gravityMS2 = gravityMS2; self.video = video; self.rallies = rallies; self.synthetic = synthetic
        self.camera = camera; self.players = players; self.playerRateHz = playerRateHz; self.ball = ball
        self.events = events; self.quality = quality
    }

    enum CodingKeys: String, CodingKey {
        case version, court, video, rallies, synthetic, camera, players, ball, events, quality
        case measurementType = "measurement_type"
        case gravityMS2 = "gravity_m_s2"
        case playerRateHz = "player_rate_hz"
    }

    public struct Court: Codable, Sendable, Hashable {
        public var widthM: Double
        public var lengthM: Double
        /// Distance of the net from the near baseline.
        public var netYM: Double
        public var kitchenDepthM: Double
        public var netPostHeightM: Double
        public var netCenterHeightM: Double

        public init(widthM: Double, lengthM: Double, netYM: Double, kitchenDepthM: Double, netPostHeightM: Double,
                    netCenterHeightM: Double) {
            self.widthM = widthM; self.lengthM = lengthM; self.netYM = netYM; self.kitchenDepthM = kitchenDepthM
            self.netPostHeightM = netPostHeightM; self.netCenterHeightM = netCenterHeightM
        }

        /// replay.py's `_court_json`.
        public init(config: ReplayConfig) {
            self.init(widthM: config.courtWidthM, lengthM: config.courtLengthM, netYM: config.courtLengthM / 2,
                      kitchenDepthM: config.kitchenDepthM, netPostHeightM: config.netPostHeightM,
                      netCenterHeightM: config.netCenterHeightM)
        }

        /// Height of the net's top at `x`: a parabola from the posts, which stand a foot outside
        /// the sidelines, down to the centre (replay.js `netTop`).
        public func netTop(atX x: Double) -> Double {
            let half = widthM / 2 + 0.3048
            let f = (x - widthM / 2) / half
            return netCenterHeightM + (netPostHeightM - netCenterHeightM) * f * f
        }

        enum CodingKeys: String, CodingKey {
            case widthM = "width_m"
            case lengthM = "length_m"
            case netYM = "net_y_m"
            case kitchenDepthM = "kitchen_depth_m"
            case netPostHeightM = "net_post_height_m"
            case netCenterHeightM = "net_center_height_m"
        }
    }

    public struct Video: Codable, Sendable, Hashable {
        public var fps: Double
        public var durationS: Double
        public var width: Int
        public var height: Int

        public init(fps: Double, durationS: Double, width: Int, height: Int) {
            self.fps = fps; self.durationS = durationS; self.width = width; self.height = height
        }

        enum CodingKeys: String, CodingKey {
            case fps, width, height
            case durationS = "duration_s"
        }
    }

    public struct Rally: Codable, Sendable, Hashable, Identifiable {
        public var id: Int
        public var startS: Double
        public var endS: Double
        /// Net crossings in the rally.
        public var shots: Int

        public init(id: Int, startS: Double, endS: Double, shots: Int) {
            self.id = id; self.startS = startS; self.endS = endS; self.shots = shots
        }

        enum CodingKeys: String, CodingKey {
            case id, shots
            case startS = "start_s"
            case endS = "end_s"
        }
    }

    /// The recording's viewpoint: where the camera stood, where it looked and what it saw.
    public struct Camera: Codable, Sendable, Hashable {
        public var positionM: CourtVector
        public var forward: CourtVector
        public var up: CourtVector
        public var verticalFovDeg: Double
        /// Width over height of the recorded frame.
        public var aspect: Double
        /// Whether the court's perspective fixed the lens; otherwise a typical phone lens was assumed.
        public var focalEstimated: Bool
        /// How far the court's corners land from where they were marked, in pixels.
        public var cornerErrorPx: Double

        public init(positionM: CourtVector, forward: CourtVector, up: CourtVector, verticalFovDeg: Double,
                    aspect: Double, focalEstimated: Bool, cornerErrorPx: Double) {
            self.positionM = positionM; self.forward = forward; self.up = up; self.verticalFovDeg = verticalFovDeg
            self.aspect = aspect; self.focalEstimated = focalEstimated; self.cornerErrorPx = cornerErrorPx
        }

        enum CodingKeys: String, CodingKey {
            case forward, up, aspect
            case positionM = "position_m"
            case verticalFovDeg = "vertical_fov_deg"
            case focalEstimated = "focal_estimated"
            case cornerErrorPx = "corner_error_px"
        }
    }

    /// A court position on one side of the net, followed through the game. Not an identity:
    /// partners who cross over can swap.
    public struct Player: Codable, Sendable, Hashable, Identifiable {
        public enum Side: String, Codable, Sendable { case near, far }

        /// "near-1", "far-2".
        public var id: String
        public var side: Side
        /// As the camera sees them: "Near left", "Far right", or "Near player" alone on a side.
        public var label: String
        public var heightM: Double
        /// Share of the video with a position.
        public var coverage: Double
        public var distanceM: Double
        /// One court position per 1/`playerRateHz` s from the start of the video; nil where unseen.
        public var samples: [CourtPoint?]

        public init(id: String, side: Side, label: String, heightM: Double, coverage: Double, distanceM: Double,
                    samples: [CourtPoint?]) {
            self.id = id; self.side = side; self.label = label; self.heightM = heightM; self.coverage = coverage
            self.distanceM = distanceM; self.samples = samples
        }

        enum CodingKeys: String, CodingKey {
            case id, side, label, coverage, samples
            case heightM = "height_m"
            case distanceM = "distance_m"
        }
    }

    /// How a stretch of ball flight was placed.
    public enum FlightQuality: String, Codable, Sendable {
        /// Fitted to enough observations by gravity alone.
        case fitted
        /// A short track leaning on a typical rally height.
        case approximate
        /// Estimated flight across a short gap between tracked arcs.
        case bridged
        /// Generated for the sample game.
        case synthetic

        /// Drawn fainter, with shorter dashes, as the web does.
        public var isEstimated: Bool { self == .approximate || self == .bridged }
    }

    /// Gravity-only flight from `t0` to `t1`.
    public struct BallPiece: Codable, Sendable, Hashable {
        public var t0: Double
        public var t1: Double
        /// Position at `t0`.
        public var p0: CourtVector
        /// Velocity at `t0`, metres per second.
        public var v0: CourtVector
        public var quality: FlightQuality
        /// Fitted arcs only: the ball observations used and the fit's RMS residual in pixels.
        public var observations: Int?
        public var rmsPx: Double?

        public init(t0: Double, t1: Double, p0: CourtVector, v0: CourtVector, quality: FlightQuality,
                    observations: Int? = nil, rmsPx: Double? = nil) {
            self.t0 = t0; self.t1 = t1; self.p0 = p0; self.v0 = v0; self.quality = quality
            self.observations = observations; self.rmsPx = rmsPx
        }

        /// Where the ball is `t` seconds into the video, under gravity `g` (unclamped).
        public func position(at t: Double, gravity g: Double) -> CourtVector {
            let tau = t - t0
            return CourtVector(x: p0.x + v0.x * tau, y: p0.y + v0.y * tau, z: p0.z + v0.z * tau - 0.5 * g * tau * tau)
        }

        enum CodingKeys: String, CodingKey {
            case t0, t1, p0, v0, quality, observations
            case rmsPx = "rms_px"
        }
    }

    public struct Event: Codable, Sendable, Hashable {
        public enum Kind: String, Codable, Sendable {
            case bounce
            case netCrossing = "net_crossing"
            /// A paddle contact candidate (or, in the sample game, the generated hit).
            case hit
        }

        public var type: Kind
        public var timeS: Double
        /// Bounces: where, and the call.
        public var courtM: CourtPoint?
        public var call: Bounce.Call?
        public var nearLine: Bool?
        /// Hits: the player's `id`, when one was close enough to the paddle.
        public var player: String?

        public init(type: Kind, timeS: Double, courtM: CourtPoint? = nil, call: Bounce.Call? = nil,
                    nearLine: Bool? = nil, player: String? = nil) {
            self.type = type; self.timeS = timeS; self.courtM = courtM; self.call = call
            self.nearLine = nearLine; self.player = player
        }

        public static func bounce(at time: Double, court: CourtPoint, call: Bounce.Call?, nearLine: Bool) -> Event {
            Event(type: .bounce, timeS: time, courtM: court, call: call, nearLine: nearLine)
        }

        public static func netCrossing(at time: Double) -> Event { Event(type: .netCrossing, timeS: time) }

        public static func hit(at time: Double, player: String?) -> Event { Event(type: .hit, timeS: time, player: player) }

        enum CodingKeys: String, CodingKey {
            case type, call, player
            case timeS = "time_s"
            case courtM = "court_m"
            case nearLine = "near_line"
        }

        /// Only the keys of the event's kind, as replay.py writes them (a hit with no player
        /// writes `"player": null`).
        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(type, forKey: .type)
            try container.encode(timeS, forKey: .timeS)
            switch type {
            case .bounce:
                try container.encodeIfPresent(courtM, forKey: .courtM)
                try container.encode(call, forKey: .call)
                try container.encode(nearLine ?? false, forKey: .nearLine)
            case .netCrossing:
                break
            case .hit:
                try container.encode(player, forKey: .player)
            }
        }
    }

    public struct Quality: Codable, Sendable, Hashable {
        /// Share of the ball observations the fitted arcs used.
        public var ballObservationsUsed: Double
        /// Seconds of flight of each kind.
        public var ballFittedS: Double
        public var ballApproximateS: Double
        public var ballBridgedS: Double
        /// Share of the video with ball flight.
        public var ballTimeFraction: Double
        public var playerCount: Int
        /// What to keep in mind, in sentences to show.
        public var warnings: [String]

        public init(ballObservationsUsed: Double, ballFittedS: Double, ballApproximateS: Double, ballBridgedS: Double,
                    ballTimeFraction: Double, playerCount: Int, warnings: [String]) {
            self.ballObservationsUsed = ballObservationsUsed; self.ballFittedS = ballFittedS
            self.ballApproximateS = ballApproximateS; self.ballBridgedS = ballBridgedS
            self.ballTimeFraction = ballTimeFraction; self.playerCount = playerCount; self.warnings = warnings
        }

        enum CodingKeys: String, CodingKey {
            case warnings
            case ballObservationsUsed = "ball_observations_used"
            case ballFittedS = "ball_fitted_s"
            case ballApproximateS = "ball_approximate_s"
            case ballBridgedS = "ball_bridged_s"
            case ballTimeFraction = "ball_time_fraction"
            case playerCount = "player_count"
        }
    }

    /// Replay JSON, keys as the web's (explicit, so it round-trips).
    public static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
    public static var decoder: JSONDecoder { JSONDecoder() }
}

extension MatchReplay {
    /// replay.py's `_shared`: what every replay carries from the game's stats and the config.
    public static func shared(stats: GameStats, config: ReplayConfig) -> (court: Court, video: Video, rallies: [Rally]) {
        (Court(config: config),
         Video(fps: stats.video.fps, durationS: stats.video.durationS, width: stats.video.width,
               height: stats.video.height),
         stats.rallies.map { Rally(id: $0.id, startS: $0.startS, endS: $0.endS, shots: $0.crossingTimesS.count) })
    }
}

/// Why a game has no replay, in a sentence to show (replay.py's `ReplayUnavailable`).
public struct ReplayUnavailable: LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
