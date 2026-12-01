import Foundation

/// Four-corner court homography: maps source-video pixels to court metres, origin at the
/// near-left outer corner, x across the court, y toward the far baseline. Port of the desktop
/// court.py (`compute_homography`, `project`, `stands_near_court`). The matrix equals OpenCV's
/// `getPerspectiveTransform` bit for bit, and projections follow numpy's arithmetic.
public struct CourtHomography: Sendable {
    /// Row-major 3×3 matrix taking [x, y, 1] in pixels to homogeneous court coordinates.
    let matrix: [Double]
    let config: StatsConfig

    /// Validates like `compute_homography`: exactly four finite corners (near-left, near-right,
    /// far-right, far-left) inside the frame or at most `cornerMarginFraction` of its shorter side
    /// outside it, convex, covering at least `minCourtAreaFraction` of the frame, with a
    /// non-singular result. Throws `AnalysisError.message` with a short reason to show the user.
    public init(calibration: CourtCalibration, config: StatsConfig = StatsConfig()) throws {
        // Like the desktop (np.float32 corners for OpenCV), everything below works on float32 corners.
        let corners = calibration.corners.map { FloatPoint(x: Float($0.x), y: Float($0.y)) }
        guard corners.count == 4, corners.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            throw AnalysisError.message("Mark exactly four court corners.")
        }
        let width = Double(calibration.width), height = Double(calibration.height)
        // A corner may sit a little outside the frame, where a steep mount cuts one off. The bounds
        // are compared in float32, as numpy compares the desktop's float32 corners with them.
        let margin = Self.cornerMargin(width: width, height: height, config: config)
        let low = Float(-margin), right = Float(width + margin), bottom = Float(height + margin)
        guard corners.allSatisfy({ $0.x >= low && $0.y >= low && $0.x < right && $0.y < bottom }) else {
            throw AnalysisError.message("Court corners must be inside the video frame or just outside it.")
        }
        guard Self.isConvex(corners), Self.area(corners) >= width * height * config.minCourtAreaFraction else {
            throw AnalysisError.message("Corners must form a non-crossing court with a visible area.")
        }
        let w = Float(config.courtWidthM), l = Float(config.courtLengthM)
        let matrix = Self.perspectiveTransform(corners, [FloatPoint(x: 0, y: 0), FloatPoint(x: w, y: 0),
                                                         FloatPoint(x: w, y: l), FloatPoint(x: 0, y: l)])
        guard matrix.allSatisfy(\.isFinite), Self.rank(matrix) == 3 else {
            throw AnalysisError.message("Calibration is singular; mark the court corners again.")
        }
        self.init(matrix: matrix, config: config)
    }

    /// How far outside a frame of this size, in pixels, a court corner may lie: the dark border
    /// court marking draws around the frame.
    public static func cornerMargin(width: Double, height: Double, config: StatsConfig = StatsConfig()) -> Double {
        config.cornerMarginFraction * min(width, height)
    }

    /// A homography from a known matrix (row-major, 9 values), without validation.
    init(matrix: [Double], config: StatsConfig = StatsConfig()) {
        precondition(matrix.count == 9, "a homography has 9 values")
        self.matrix = matrix
        self.config = config
    }

    /// The court position of an image point; nil (like `court.project`) when the result isn't
    /// finite or the point is within `projectionEpsilon` of the horizon.
    public func project(_ point: PixelPoint) -> CourtPoint? {
        let h = matrix, x = point.x, y = point.y
        let u = h[0] * x + h[1] * y + h[2] * 1.0
        let v = h[3] * x + h[4] * y + h[5] * 1.0
        let w = h[6] * x + h[7] * y + h[8] * 1.0
        guard u.isFinite, v.isFinite, w.isFinite, abs(w) > config.projectionEpsilon else { return nil }
        return CourtPoint(x: u / w, y: v / w)
    }

    /// Whether a person's feet (the bottom middle of their [x1, y1, x2, y2] box) are on the
    /// court or near enough to be playing: within `playerSideMarginM` past a sideline and
    /// `playerEndMarginM` behind a baseline. Spectators and people on the next court stand
    /// further out. Same rule as the desktop's `stands_near_court`.
    public func standsNearCourt(box: [Double]) -> Bool {
        guard box.count == 4, let ground = project(PixelPoint(x: (box[0] + box[2]) / 2, y: box[3])) else {
            return false
        }
        let side = config.playerSideMarginM, end = config.playerEndMarginM
        return -side <= ground.x && ground.x <= config.courtWidthM + side
            && -end <= ground.y && ground.y <= config.courtLengthM + end
    }

    // MARK: - OpenCV and numpy, reproduced

    struct FloatPoint { var x: Float; var y: Float }

    /// `cv2.isContourConvex` on float32 points: every turn has the same orientation, and none
    /// is straight (collinear or repeated corners aren't convex).
    static func isConvex(_ points: [FloatPoint]) -> Bool {
        let n = points.count
        guard n >= 2 else { return false }
        var current = points[n - 1]
        var dx0 = current.x - points[n - 2].x, dy0 = current.y - points[n - 2].y
        var orientation = 0
        for point in points {
            let dx = point.x - current.x, dy = point.y - current.y
            let dxdy0 = dx * dy0, dydx0 = dy * dx0
            orientation |= dydx0 > dxdy0 ? 1 : dydx0 < dxdy0 ? 2 : 3
            if orientation == 3 { return false }
            (current, dx0, dy0) = (point, dx, dy)
        }
        return true
    }

    /// `abs(cv2.contourArea(points))`: the shoelace formula in double precision.
    static func area(_ points: [FloatPoint]) -> Double {
        guard var previous = points.last else { return 0 }
        var twiceArea = 0.0
        for point in points {
            twiceArea += Double(previous.x) * Double(point.y) - Double(previous.y) * Double(point.x)
            previous = point
        }
        return abs(twiceArea * 0.5)
    }

    /// `cv2.getPerspectiveTransform(source, destination)` (DECOMP_LU): the 8×8 system with its
    /// coordinate products taken in float32, as OpenCV does, solved with OpenCV's LU. A singular
    /// system gives OpenCV's zero solution.
    static func perspectiveTransform(_ source: [FloatPoint], _ destination: [FloatPoint]) -> [Double] {
        var a = [[Double]](repeating: [Double](repeating: 0, count: 8), count: 8)
        var b = [Double](repeating: 0, count: 8)
        for i in 0..<4 {
            let s = source[i], d = destination[i]
            a[i][0] = Double(s.x); a[i + 4][3] = Double(s.x)
            a[i][1] = Double(s.y); a[i + 4][4] = Double(s.y)
            a[i][2] = 1; a[i + 4][5] = 1
            a[i][6] = Double(-s.x * d.x)
            a[i][7] = Double(-s.y * d.x)
            a[i + 4][6] = Double(-s.x * d.y)
            a[i + 4][7] = Double(-s.y * d.y)
            b[i] = Double(d.x)
            b[i + 4] = Double(d.y)
        }
        return (luSolve(a, b) ?? [Double](repeating: 0, count: 8)) + [1]
    }

    /// OpenCV's LU solve with partial pivoting (`hal::LU64f`), whose elimination and back
    /// substitution use fused multiply-adds. Nil when a pivot is below 100 × machine epsilon.
    static func luSolve(_ matrix: [[Double]], _ rhs: [Double]) -> [Double]? {
        var a = matrix, b = rhs
        let m = b.count
        for i in 0..<m {
            var k = i
            for j in i + 1 ..< m where abs(a[j][i]) > abs(a[k][i]) { k = j }
            if abs(a[k][i]) < Double.ulpOfOne * 100 { return nil }
            if k != i {
                a.swapAt(i, k)
                b.swapAt(i, k)
            }
            let d = -1 / a[i][i]
            for j in i + 1 ..< m {
                let alpha = a[j][i] * d
                for column in i + 1 ..< m { a[j][column] = a[j][column].addingProduct(alpha, a[i][column]) }
                b[j] = b[j].addingProduct(alpha, b[i])
            }
        }
        var x = [Double](repeating: 0, count: m)
        for i in stride(from: m - 1, through: 0, by: -1) {
            var s = b[i]
            for column in i + 1 ..< m { s = s.addingProduct(-a[i][column], x[column]) }
            x[i] = s / a[i][i]
        }
        return x
    }

    /// `np.linalg.matrix_rank` of a row-major 3×3 matrix: singular values above
    /// largest × 3 × machine epsilon.
    static func rank(_ matrix: [Double]) -> Int {
        let sigma = LeastSquares.singularValues((0..<3).map { Array(matrix[$0 * 3 ..< $0 * 3 + 3]) })
        let tolerance = (sigma.max() ?? 0) * 3 * .ulpOfOne
        return sigma.filter { $0 > tolerance }.count
    }
}
