import Foundation

/// Where players stood, sampled as the desktop coach's positioning evidence is
/// (`pipeline/vantage/coach_evidence.py`): ten times a second, each player box's foot point (its
/// bottom middle) projected onto the court, keeping points on or near it (1.5 m past the
/// sidelines, 4 m past the baselines) and, on each side of the net, the two most confident. Each
/// point is in a zone by its distance from the net: the kitchen line (up to the kitchen's depth
/// plus 0.9 m, since a box's bottom is the back heel plus the detector's padding), the baseline
/// (5.2 m or more) or the transition zone between. Estimates: anyone standing on the court
/// counts, and nobody is identified.
public struct CourtPositions: Codable, Sendable, Hashable {
    public static let fileName = "positions.json"
    public static let sampleHz = 10.0

    static let marginXM = 1.5
    static let marginYM = 4.0
    static let kitchenSlackM = 0.9
    static let baselineDepthM = 5.2
    static let playersPerSide = 2
    static let maxPlayersPerFrame = 200

    public enum Zone: String, Codable, Sendable, CaseIterable {
        case kitchen, transition, baseline
    }

    /// Shares of positions in each zone, adding up to 1.
    public struct ZoneShare: Codable, Sendable, Hashable {
        public var kitchen: Double
        public var transition: Double
        public var baseline: Double

        public subscript(zone: Zone) -> Double {
            switch zone {
            case .kitchen: kitchen
            case .transition: transition
            case .baseline: baseline
            }
        }
    }

    /// One side of the net.
    public struct Side: Codable, Sendable, Hashable {
        /// Samples with someone on this side.
        public var samples: Int
        /// Positions counted, up to two a sample.
        public var positions: Int
        /// Nil without positions.
        public var zoneShare: ZoneShare?
        /// Of the samples with two people on this side, the share with both at the kitchen line;
        /// nil without such samples (singles, or one side rarely seen).
        public var bothAtKitchenShare: Double?
        /// Average distance from the net, in metres.
        public var averageDepthM: Double?
    }

    /// Positions counted on a grid over everywhere they're kept (the court, 1.5 m past the
    /// sidelines and 4 m past the baselines), for the heat map.
    public struct Grid: Codable, Sendable, Hashable {
        public static let cellM = 0.2

        /// Court metres of the near-left corner of cell (0, 0).
        public var originX: Double
        public var originY: Double
        public var cellM: Double
        public var columns: Int
        public var rows: Int
        /// Row-major from the near edge: index `row * columns + column`.
        public var counts: [Int]

        init(court: CourtDimensions) {
            originX = -CourtPositions.marginXM
            originY = -CourtPositions.marginYM
            cellM = Self.cellM
            // One more cell than the span needs, so a point on the far edge has a cell too.
            columns = Int(((court.widthM + 2 * CourtPositions.marginXM) / Self.cellM).rounded(.down)) + 1
            rows = Int(((court.lengthM + 2 * CourtPositions.marginYM) / Self.cellM).rounded(.down)) + 1
            counts = Array(repeating: 0, count: columns * rows)
        }

        mutating func add(_ point: CourtPoint) {
            let column = Int(((point.x - originX) / cellM).rounded(.down))
            let row = Int(((point.y - originY) / cellM).rounded(.down))
            guard (0..<columns).contains(column), (0..<rows).contains(row) else { return }
            counts[row * columns + column] += 1
        }

        /// The counts smoothed with a Gaussian of `sigmaM` metres and scaled so the peak is 1, as
        /// the desktop's landing heat map does (`heatmap.py`); all zeros without positions.
        public func density(sigmaM: Double = 0.4) -> [Double] {
            let sigma = sigmaM / cellM
            let radius = max(1, Int((3 * sigma).rounded(.up)))
            let kernel = (-radius...radius).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
            // Separable blur: along rows, then along columns, zero outside the grid.
            var across = [Double](repeating: 0, count: counts.count)
            for row in 0..<rows {
                for column in 0..<columns {
                    var sum = 0.0
                    for offset in -radius...radius {
                        let c = column + offset
                        if c >= 0, c < columns { sum += Double(counts[row * columns + c]) * kernel[offset + radius] }
                    }
                    across[row * columns + column] = sum
                }
            }
            var blurred = [Double](repeating: 0, count: counts.count)
            for row in 0..<rows {
                for column in 0..<columns {
                    var sum = 0.0
                    for offset in -radius...radius {
                        let r = row + offset
                        if r >= 0, r < rows { sum += across[r * columns + column] * kernel[offset + radius] }
                    }
                    blurred[row * columns + column] = sum
                }
            }
            guard let peak = blurred.max(), peak > 0 else { return blurred }
            return blurred.map { $0 / peak }
        }
    }

    /// Frames sampled (at most `sampleHz` a second of video).
    public var samples: Int
    /// The camera's side of the net.
    public var near: Side
    public var far: Side
    public var grid: Grid

    /// Positions from a game's detections, with `project` mapping image pixels to court metres
    /// (nil where it can't, such as above the horizon).
    public static func measure(frames: [FrameDetections], court: CourtDimensions = .pickleball,
                               project: (PixelPoint) -> CourtPoint?) -> CourtPositions {
        var grid = Grid(court: court)
        var sides = (near: Tally(), far: Tally())
        var lastBucket = Int.min
        var samples = 0
        for frame in frames where frame.timeSeconds.isFinite {
            // One frame per tenth of a second, whatever rate the video was analyzed at.
            let bucket = Int((frame.timeSeconds * sampleHz + 1e-6).rounded(.down))
            guard bucket != lastBucket else { continue }
            lastBucket = bucket
            samples += 1
            let located = locate(frame.detections, court: court, project: project)
            for player in located.near + located.far { grid.add(player.point) }
            sides.near.add(located.near)
            sides.far.add(located.far)
        }
        return CourtPositions(samples: samples, near: sides.near.side, far: sides.far.side, grid: grid)
    }

    struct Player {
        var point: CourtPoint
        var depth: Double
        var zone: Zone
        var confidence: Double
    }

    /// Per side, the two most confident foot points on or near the court (`_locate`).
    static func locate(_ detections: [Detection], court: CourtDimensions,
                       project: (PixelPoint) -> CourtPoint?) -> (near: [Player], far: [Player]) {
        var near: [Player] = [], far: [Player] = []
        for detection in detections.prefix(maxPlayersPerFrame) where detection.classID == DetectionClass.player {
            let box = detection.box
            guard box.count == 4, box.allSatisfy(\.isFinite), detection.confidence.isFinite,
                  box[2] > box[0], box[3] > box[1],
                  let point = project(PixelPoint(x: (box[0] + box[2]) / 2, y: box[3])),
                  point.x.isFinite, point.y.isFinite,
                  point.x >= -marginXM, point.x <= court.widthM + marginXM,
                  point.y >= -marginYM, point.y <= court.lengthM + marginYM
            else { continue }
            let depth = abs(point.y - court.netPositionM)
            let player = Player(point: point, depth: depth, zone: zone(depth: depth, court: court),
                                confidence: detection.confidence)
            if point.y >= court.netPositionM { far.append(player) } else { near.append(player) }
        }
        func strongest(_ players: [Player]) -> [Player] {
            Array(players.sorted { $0.confidence > $1.confidence }.prefix(playersPerSide))
        }
        return (strongest(near), strongest(far))
    }

    static func zone(depth: Double, court: CourtDimensions) -> Zone {
        if depth <= court.kitchenDepthM + kitchenSlackM { return .kitchen }
        return depth >= baselineDepthM ? .baseline : .transition
    }

    /// Running counts for one side (`_side_summary`).
    struct Tally {
        var samples = 0
        var positions = 0
        var zones: [Zone: Int] = [:]
        var pairs = 0
        var pairsAtKitchen = 0
        var depthSum = 0.0

        mutating func add(_ players: [Player]) {
            guard !players.isEmpty else { return }
            samples += 1
            positions += players.count
            for player in players {
                zones[player.zone, default: 0] += 1
                depthSum += player.depth
            }
            if players.count == 2 {
                pairs += 1
                if players.allSatisfy({ $0.zone == .kitchen }) { pairsAtKitchen += 1 }
            }
        }

        var side: Side {
            let total = Double(positions)
            return Side(
                samples: samples, positions: positions,
                zoneShare: positions == 0 ? nil : ZoneShare(
                    kitchen: Double(zones[.kitchen, default: 0]) / total,
                    transition: Double(zones[.transition, default: 0]) / total,
                    baseline: Double(zones[.baseline, default: 0]) / total),
                bothAtKitchenShare: pairs == 0 ? nil : Double(pairsAtKitchen) / Double(pairs),
                averageDepthM: positions == 0 ? nil : depthSum / total)
        }
    }

    /// snake_case keys like stats.json, unformatted: the grid is a few thousand numbers.
    public static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return encoder
    }
    public static var decoder: JSONDecoder { GameStats.decoder }
}

// MARK: - Sample data for the sample game and SwiftUI previews

extension CourtPositions {
    /// A made-up 80-second doubles game: in each 16-second point both pairs start back for the
    /// serve and return, then move up to the kitchen line, one partner a beat behind the other.
    public static let sample: CourtPositions = {
        var seed: UInt64 = 7
        func noise() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 11) / Double(UInt64(1) << 53) - 0.5
        }
        let court = CourtDimensions.pickleball
        func depth(at phase: Double, lag: Double) -> Double {
            let progress = min(1, max(0, (phase - 0.2 - lag) / 0.25))
            return 6.3 - progress * (6.3 - 2.4)
        }
        func feet(_ x: Double, _ y: Double) -> Detection {
            Detection(classID: DetectionClass.player, confidence: 0.9,
                      box: [x * 100 - 30, y * 100 - 170, x * 100 + 30, y * 100])
        }
        var frames: [FrameDetections] = []
        for step in 0..<800 {
            let time = Double(step) / sampleHz
            let phase = time.truncatingRemainder(dividingBy: 16) / 16
            var detections: [Detection] = []
            for (x, lag) in [(1.6, 0.0), (4.5, 0.1)] {
                detections.append(feet(x + noise() * 0.8, court.netPositionM - depth(at: phase, lag: lag) + noise() * 0.6))
            }
            for (x, lag) in [(1.5, 0.05), (4.6, 0.0)] {
                detections.append(feet(x + noise() * 0.8, court.netPositionM + depth(at: phase, lag: lag) + noise() * 0.6))
            }
            frames.append(FrameDetections(timeSeconds: time, width: 1920, height: 1080, inferenceMilliseconds: 0,
                                          detections: detections))
        }
        return measure(frames: frames, court: court) { CourtPoint(x: $0.x / 100, y: $0.y / 100) }
    }()
}
