import Foundation

/// The pinhole camera a four-corner court calibration implies: replay.py's `camera_model` and
/// `camera_view`. It lets the replay redraw the match from the recording's own viewpoint, and
/// place what the camera saw in 3D: feet on the court, heads above them, the ball in flight.
///
/// The calibration fixes the ground plane. Assuming square pixels and a principal point at the
/// frame's centre, the same corners also determine the focal length and the pose: the rotation's
/// first two columns must be orthogonal and equally long (Zhang 2000), and with only the focal
/// length unknown each constraint is linear in 1 / f². Only a court that recedes from the camera
/// constrains the lens; seen straight on (or from above) its corners fit any focal length, so then,
/// or when the estimate is implausible, a typical phone lens is assumed.
///
/// Arithmetic follows numpy's order of operations. numpy's LAPACK calls (`inv`, `solve`, the SVD
/// that orthogonalizes the rotation) become a pivoted LU and Newton's polar iteration, which agree
/// with them to rounding, so the camera matches the desktop's to about 1e-12 rather than bit for bit.
struct ReplayCamera: Sendable {
    /// Row-major 3×4 matrix K·[R | t] taking court metres (x, y, z, 1) to homogeneous pixels.
    let projection: [Double]
    /// Image pixels to court metres on the ground: the calibration's homography.
    let toCourt: CourtHomography
    /// The camera's position, court metres.
    let center: CourtVector
    /// Row-major rotation from court axes to the camera's (x right, y down, z forward).
    let rotation: [Double]
    /// Focal length, pixels.
    let focal: Double
    /// Whether the court's perspective fixed the focal length; otherwise a typical lens was assumed.
    let focalEstimated: Bool
    /// The largest distance between a marked corner and where the camera puts it, pixels.
    let cornerError: Double
    let width: Int
    let height: Int
    /// Depth of the court's centre in front of the camera, metres (build_replay's
    /// `typical_depth`): the ball fit divides its rows by it so their residuals read as pixels.
    let typicalDepth: Double

    /// The homography can't be inverted (numpy's LinAlgError, which replay.py reports as an
    /// invalid calibration). A validated `CourtHomography` has rank 3, so this doesn't happen.
    struct Singular: Error {}

    /// The camera of `corners` (near-left, near-right, far-right, far-left, pixels), marked on a
    /// `width`×`height` frame whose image-to-court homography is `toCourt`. Nil when the camera
    /// it implies isn't finite or stands below `minCameraHeightM`: a calibration that doesn't
    /// place it above the court.
    static func make(corners: [PixelPoint], toCourt: CourtHomography, width: Int, height: Int,
                     config: ReplayConfig) throws -> ReplayCamera? {
        guard let toImage = Matrix3.inverse(toCourt.matrix) else { throw Singular() }
        let w = Double(width), cx = w / 2, cy = Double(height) / 2
        // g = [[1, 0, -cx], [0, 1, -cy], [0, 0, 1]] · toImage: the court-to-image homography with
        // the principal point moved to the origin, so K⁻¹ is diag(1/f, 1/f, 1).
        var g = toImage
        for j in 0..<3 {
            g[j] = toImage[j] - cx * toImage[6 + j]
            g[3 + j] = toImage[3 + j] - cy * toImage[6 + j]
        }
        var focal = estimatedFocal(g)
        let court = courtCorners(config)
        let depths = court.map { abs(g[6] * $0.x + g[7] * $0.y + g[8] * 1) }
        let receding = (depths.max() ?? 0) >= config.minPerspectiveRatio * (depths.min() ?? 0)
        let low = config.focalRangeWidths.first ?? 0, high = config.focalRangeWidths.last ?? 0
        let estimated = receding && low * w <= focal && focal <= high * w
        if !estimated { focal = config.defaultFocalWidths * w }
        // m = K⁻¹ · toImage, as LAPACK's triangular solve computes it for np.linalg.solve(K, …).
        var m = toImage
        for j in 0..<3 {
            m[j] = (toImage[j] - toImage[6 + j] * cx) / focal
            m[3 + j] = (toImage[3 + j] - toImage[6 + j] * cy) / focal
        }
        let column0 = (m[0] * m[0] + m[3] * m[3] + m[6] * m[6]).squareRoot()
        let column1 = (m[1] * m[1] + m[4] * m[4] + m[7] * m[7]).squareRoot()
        var scale = 2 / (column0 + column1)
        if m[6] * (config.courtWidthM / 2) + m[7] * (config.courtLengthM / 2) + m[8] * 1 < 0 {
            scale = -scale  // The court must lie in front of the camera.
        }
        let r1 = CourtVector(x: scale * m[0], y: scale * m[3], z: scale * m[6])
        let r2 = CourtVector(x: scale * m[1], y: scale * m[4], z: scale * m[7])
        let t = CourtVector(x: scale * m[2], y: scale * m[5], z: scale * m[8])
        let r3 = CourtVector(x: r1.y * r2.z - r1.z * r2.y, y: r1.z * r2.x - r1.x * r2.z, z: r1.x * r2.y - r1.y * r2.x)
        // The nearest rotation to [r1 r2 r1×r2] (numpy: U·Vᵀ of its SVD).
        guard let rotation = Matrix3.nearestOrthogonal([r1.x, r2.x, r3.x, r1.y, r2.y, r3.y, r1.z, r2.z, r3.z])
        else { return nil }
        // -Rᵀ·t
        let center = CourtVector(x: -rotation[0] * t.x + -rotation[3] * t.y + -rotation[6] * t.z,
                                 y: -rotation[1] * t.x + -rotation[4] * t.y + -rotation[7] * t.z,
                                 z: -rotation[2] * t.x + -rotation[5] * t.y + -rotation[8] * t.z)
        guard center.x.isFinite, center.y.isFinite, center.z.isFinite, center.z >= config.minCameraHeightM else {
            return nil
        }
        // K·[R | t]
        let translation = [t.x, t.y, t.z]
        var projection = [Double](repeating: 0, count: 12)
        for j in 0..<4 {
            let column = (0..<3).map { j < 3 ? rotation[$0 * 3 + j] : translation[$0] }
            projection[j] = focal * column[0] + cx * column[2]
            projection[4 + j] = focal * column[1] + cy * column[2]
            projection[8 + j] = column[2]
        }
        let error = zip(court, corners).map { point, corner in
            pythonDist(imagePoint(projection, CourtVector(x: point.x, y: point.y, z: 0)), corner)
        }.max() ?? 0
        let middle = projection[8] * (config.courtWidthM / 2) + projection[9] * (config.courtLengthM / 2)
            + projection[10] * 0 + projection[11] * 1
        return ReplayCamera(projection: projection, toCourt: toCourt, center: center, rotation: rotation, focal: focal,
                            focalEstimated: estimated, cornerError: error, width: width, height: height,
                            typicalDepth: middle)
    }

    /// Zhang's two constraints on the centred homography `g` (r1·r2 = 0 and |r1| = |r2|), each
    /// a·w + b = 0 in w = 1 / f², solved together by least squares. NaN when no positive w fits.
    private static func estimatedFocal(_ g: [Double]) -> Double {
        let a0 = g[0] * g[1] + g[3] * g[4]
        let a1 = g[0] * g[0] + g[3] * g[3] - g[1] * g[1] - g[4] * g[4]
        let b0 = g[6] * g[7], b1 = g[6] * g[6] - g[7] * g[7]
        let aa = a0 * a0 + a1 * a1
        let w = aa > 0 ? -(a0 * b0 + a1 * b1) / aa : 0
        return w > 0 ? 1 / w.squareRoot() : .nan
    }

    /// The court's outer corners in metres, in calibration order (replay.py `_court_corners`).
    static func courtCorners(_ config: ReplayConfig) -> [CourtPoint] {
        let w = config.courtWidthM, length = config.courtLengthM
        return [CourtPoint(x: 0, y: 0), CourtPoint(x: w, y: 0), CourtPoint(x: w, y: length), CourtPoint(x: 0, y: length)]
    }

    /// Where `projection` puts a court point in the image (replay.py `_image_point`).
    static func imagePoint(_ projection: [Double], _ point: CourtVector) -> PixelPoint {
        let p = (0..<3).map { r in
            projection[r * 4] * point.x + projection[r * 4 + 1] * point.y + projection[r * 4 + 2] * point.z
                + projection[r * 4 + 3] * 1
        }
        return PixelPoint(x: p[0] / p[2], y: p[1] / p[2])
    }

    /// replay.py `_height_at`: the height above `ground` (court metres) of the point the camera
    /// sees at image row `top`, which is how tall a person standing there whose box's top is that
    /// row is; nil when that row's plane of sight is vertical there.
    func height(above ground: CourtPoint, imageRow top: Double) -> Double? {
        let row = (0..<4).map { projection[4 + $0] - top * projection[8 + $0] }
        if abs(row[2]) < 1e-12 { return nil }
        return -(row[0] * ground.x + row[1] * ground.y + row[3]) / row[2]
    }

    /// replay.py `camera_view`: the recording's viewpoint in the replay's terms, unrounded.
    var view: MatchReplay.Camera {
        // Rᵀ·[0, 0, 1] is the camera's forward axis, Rᵀ·[0, -1, 0] its up (image rows grow downward).
        MatchReplay.Camera(
            positionM: center,
            forward: CourtVector(x: rotation[6], y: rotation[7], z: rotation[8]),
            up: CourtVector(x: -rotation[3], y: -rotation[4], z: -rotation[5]),
            verticalFovDeg: 180 / Double.pi * (2 * atan(Double(height) / 2 / focal)),
            aspect: Double(width) / Double(height),
            focalEstimated: focalEstimated,
            cornerErrorPx: cornerError)
    }
}

/// Row-major 3×3 matrices for the camera model.
enum Matrix3 {
    /// The inverse, by LU factorization with partial pivoting and a triangular solve per column of
    /// the identity, in the order LAPACK's dgesv works (which np.linalg.inv calls). Nil when a
    /// pivot is zero or not a number.
    static func inverse(_ matrix: [Double]) -> [Double]? {
        var lu = matrix
        var rows = [0, 1, 2]
        for k in 0..<3 {
            // The first row with the largest magnitude at or below the diagonal (idamax).
            var pivot = k
            for i in k + 1 ..< 3 where abs(lu[i * 3 + k]) > abs(lu[pivot * 3 + k]) { pivot = i }
            guard lu[pivot * 3 + k] != 0, !lu[pivot * 3 + k].isNaN else { return nil }
            if pivot != k {
                for j in 0..<3 { lu.swapAt(k * 3 + j, pivot * 3 + j) }
                rows.swapAt(k, pivot)
            }
            let reciprocal = 1 / lu[k * 3 + k]
            for i in k + 1 ..< 3 {
                lu[i * 3 + k] *= reciprocal
                for j in k + 1 ..< 3 { lu[i * 3 + j] -= lu[i * 3 + k] * lu[k * 3 + j] }
            }
        }
        var inverse = [Double](repeating: 0, count: 9)
        for column in 0..<3 {
            // P·e_column, then L·y = it (unit lower) and U·x = y, column-oriented as dtrsm.
            var b = rows.map { $0 == column ? 1.0 : 0.0 }
            for k in 0..<3 {
                for i in k + 1 ..< 3 { b[i] -= b[k] * lu[i * 3 + k] }
            }
            for k in stride(from: 2, through: 0, by: -1) {
                b[k] /= lu[k * 3 + k]
                for i in 0..<k { b[i] -= b[k] * lu[i * 3 + k] }
            }
            for i in 0..<3 { inverse[i * 3 + column] = b[i] }
        }
        return inverse
    }

    /// The orthogonal matrix nearest `matrix` (its polar factor, U·Vᵀ of its SVD) by Newton's
    /// iteration X ← (X + X⁻ᵀ) / 2, which converges quadratically for any non-singular matrix.
    /// Nil for a singular one.
    static func nearestOrthogonal(_ matrix: [Double]) -> [Double]? {
        var x = matrix
        for _ in 0..<100 {
            guard let inverse = inverse(x) else { return nil }
            var change = 0.0
            var next = x
            for i in 0..<3 {
                for j in 0..<3 {
                    next[i * 3 + j] = (x[i * 3 + j] + inverse[j * 3 + i]) / 2
                    change = max(change, abs(next[i * 3 + j] - x[i * 3 + j]))
                }
            }
            x = next
            // Entries of an orthogonal matrix are at most 1: this is a few units in the last place.
            if !(change > 4 * .ulpOfOne) { break }
        }
        return x
    }
}
