import Foundation

/// Least squares for the statistics engine's small dense fits (local trajectory polynomials, the
/// bounce hinge and line fits), numerically like `numpy.linalg.lstsq` (LAPACK gelsd): a
/// Householder QR factorization, then an SVD of the small triangular factor. Singular values at
/// or below `rcond` times the largest are dropped, so a rank-deficient system gets the
/// minimum-norm solution, as numpy gives it. Results agree with numpy to rounding (about 1e-15
/// relative on the engine's well-conditioned systems), not bit for bit.
enum LeastSquares {
    /// Solves min ‖A·X − B‖ for X. `a` has m rows of n values and `b` m rows of k values; the
    /// result has n rows of k values. `rcond` defaults to numpy's: machine epsilon × max(m, n).
    static func solve(_ a: [[Double]], _ b: [[Double]], rcond: Double? = nil) -> [[Double]] {
        let m = a.count, n = a.first?.count ?? 0, k = b.first?.count ?? 0
        precondition(b.count == m && a.allSatisfy { $0.count == n } && b.allSatisfy { $0.count == k },
                     "least squares needs one right-hand row per equation")
        guard n > 0 else { return [] }
        let cutoff = rcond ?? Double.ulpOfOne * Double(max(m, n))
        // Zero rows turn an underdetermined system into a square one with the same solutions.
        let rows = max(m, n)
        var r = a + Array(repeating: [Double](repeating: 0, count: n), count: rows - m)
        var c = b + Array(repeating: [Double](repeating: 0, count: k), count: rows - m)
        // Householder reflectors H = I − τ·v·vᵀ, v[0] = 1, column by column (LAPACK dgeqr2/dlarfg).
        for j in 0..<n {
            let alpha = r[j][j]
            let tail = norm((j + 1 ..< rows).map { r[$0][j] })
            if tail == 0 { continue }  // already triangular in this column
            let beta = alpha >= 0 ? -hypot(alpha, tail) : hypot(alpha, tail)
            let tau = (beta - alpha) / beta
            let scale = 1 / (alpha - beta)
            let v = [1.0] + (j + 1 ..< rows).map { r[$0][j] * scale }
            r[j][j] = beta
            for i in j + 1 ..< rows { r[i][j] = 0 }
            func reflect(_ matrix: inout [[Double]], column: Int) {
                var dot = 0.0
                for i in j..<rows { dot += v[i - j] * matrix[i][column] }
                let factor = tau * dot
                for i in j..<rows { matrix[i][column] -= factor * v[i - j] }
            }
            for column in j + 1 ..< n { reflect(&r, column: column) }
            for column in 0..<k { reflect(&c, column: column) }
        }
        // R·V = W = U·Σ, so x = V·Σ⁻¹·Uᵀ·d = Σⱼ vⱼ·(wⱼ·d)/σⱼ² over the singular values above the cutoff.
        let triangle = (0..<n).map { Array(r[$0][0..<n]) }
        let svd = jacobiSVD(triangle)
        let largest = svd.sigma.max() ?? 0
        var x = [[Double]](repeating: [Double](repeating: 0, count: k), count: n)
        for j in 0..<n where svd.sigma[j] > 0 && svd.sigma[j] > cutoff * largest {
            for column in 0..<k {
                var dot = 0.0
                for i in 0..<n { dot += svd.w[i][j] * c[i][column] }
                let coefficient = dot / (svd.sigma[j] * svd.sigma[j])
                for i in 0..<n { x[i][column] += svd.v[i][j] * coefficient }
            }
        }
        return x
    }

    /// `numpy.polynomial.polynomial.polyfit(x, y, degree)` for y with one or more columns
    /// (`y[i]` is sample i's row): the Vandermonde columns are scaled to unit norm, solved with
    /// rcond = len(x) × machine epsilon, and unscaled. Returns `coefficients[power][column]`.
    static func polyfit(_ x: [Double], _ y: [[Double]], degree: Int) -> [[Double]] {
        precondition(degree >= 0, "polynomial degree must not be negative")
        let terms = degree + 1
        // numpy's polyvander: 1, x, then each power as the previous one times x.
        let vandermonde = x.map { value in
            var row = [1.0]
            while row.count < terms { row.append(row.count == 1 ? value : row[row.count - 1] * value) }
            return row
        }
        let scale = (0..<terms).map { power -> Double in
            let norm = numpySum(vandermonde.map { $0[power] * $0[power] }).squareRoot()
            return norm == 0 ? 1 : norm
        }
        let scaled = vandermonde.map { row in (0..<terms).map { row[$0] / scale[$0] } }
        let solution = solve(scaled, y, rcond: Double(x.count) * .ulpOfOne)
        return (0..<terms).map { power in solution[power].map { $0 / scale[power] } }
    }

    /// Singular values of a square matrix, as `numpy.linalg.svd(..., compute_uv=False)` gives
    /// them (in no particular order).
    static func singularValues(_ matrix: [[Double]]) -> [Double] { jacobiSVD(matrix).sigma }

    /// One-sided Jacobi SVD of a small square matrix A: rotates A's columns until they're
    /// orthogonal, so W = A·V has columns σⱼ·uⱼ.
    private static func jacobiSVD(_ a: [[Double]]) -> (w: [[Double]], v: [[Double]], sigma: [Double]) {
        let n = a.count
        var w = a
        var v = (0..<n).map { i in (0..<n).map { $0 == i ? 1.0 : 0.0 } }
        for _ in 0..<64 {
            var rotated = false
            for p in 0..<max(n - 1, 0) {
                for q in p + 1 ..< n {
                    var alpha = 0.0, beta = 0.0, gamma = 0.0
                    for i in 0..<n {
                        alpha += w[i][p] * w[i][p]
                        beta += w[i][q] * w[i][q]
                        gamma += w[i][p] * w[i][q]
                    }
                    if gamma == 0 || abs(gamma) <= .ulpOfOne * (alpha * beta).squareRoot() { continue }
                    rotated = true
                    let zeta = (beta - alpha) / (2 * gamma)
                    let t = (zeta >= 0 ? 1.0 : -1.0) / (abs(zeta) + (1 + zeta * zeta).squareRoot())
                    let cosine = 1 / (1 + t * t).squareRoot(), sine = cosine * t
                    for i in 0..<n {
                        (w[i][p], w[i][q]) = (cosine * w[i][p] - sine * w[i][q], sine * w[i][p] + cosine * w[i][q])
                        (v[i][p], v[i][q]) = (cosine * v[i][p] - sine * v[i][q], sine * v[i][p] + cosine * v[i][q])
                    }
                }
            }
            if !rotated { break }
        }
        let sigma = (0..<n).map { j in norm((0..<n).map { w[$0][j] }) }
        return (w, v, sigma)
    }

    /// Euclidean norm, scaled so large or tiny values don't overflow or underflow.
    private static func norm(_ values: [Double]) -> Double {
        let largest = values.reduce(0) { max($0, abs($1)) }
        guard largest > 0, largest.isFinite else { return largest }
        return values.reduce(0) { $0 + ($1 / largest) * ($1 / largest) }.squareRoot() * largest
    }
}
