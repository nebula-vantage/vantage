import Foundation
import XCTest
@testable import VantageKit

/// The CPython and numpy arithmetic the statistics engine reproduces. Expected values are
/// Python 3.13 / numpy 2.3 results.
final class NumericParityTests: XCTestCase {
    func testHypotMatchesPythonBitForBit() {
        // Inputs where Darwin's hypot is one ulp away from Python's math.hypot.
        let cases: [(Double, Double, Double)] = [
            (-704.6689406673506, -1396.6033043019925, 1564.3078678855036),
            (-7.660727035922626, 12.645054364801254, 14.78459125602379),
            (190.97786283823143, -1748.8441001067074, 1759.240810853448),
            (19.206993899703285, -15.277368869801515, 24.54193582925397),
            (319.58081712996864, -175.1786747943479, 364.44405164601375),
            (-0.0008786611448055605, 20.14920213044239, 20.149202149600605),
        ]
        for (x, y, python) in cases {
            XCTAssertEqual(pythonHypot(x, y), python, "hypot(\(x), \(y))")
            XCTAssertEqual(pythonHypot(y, x), python, "hypot(\(y), \(x))")
        }
        XCTAssertEqual(pythonDist(PixelPoint(x: 1, y: 2), PixelPoint(x: 4, y: 6)), 5)
        XCTAssertEqual(pythonHypot(0, -0.0), 0)
        XCTAssertEqual(pythonHypot(.infinity, .nan), .infinity)
        XCTAssertTrue(pythonHypot(.nan, 1).isNaN)
        XCTAssertEqual(pythonHypot(5e-324, 0), 5e-324)
        XCTAssertEqual(pythonHypot(3e-320, 4e-320), 5e-320)
    }

    func testSumIsCompensatedLikePython() {
        // sum() is Neumaier-compensated since Python 3.12; adding left to right gives 0.7.
        XCTAssertEqual(pythonSum([0.1, 0.2, 0.3, 1e16, 1.0, -1e16, 0.7]), 2.3)
        XCTAssertEqual(pythonSum([Double]()), 0)
        XCTAssertEqual(pythonSum([-0.0]), 0)
    }

    func testNumpySumIsPairwise() {
        let values = [-7.399, -0.047, 0.001, -3233.49, 0.008, -331951.982, 400.197, -6611.716, 902.542, -0.686,
                      -0.09, 12538.103, -873.345, 0.006, 0.838, 348.472, 7.792, 822.759, -0.0, -0.001]
        XCTAssertEqual(numpySum(values), -327658.03799999994)  // left to right: -327658.038
        XCTAssertEqual(numpyMean([1, 2, 3, 4]), 2.5)
        XCTAssertEqual(numpySum(Array(repeating: 0.1, count: 300)), 29.999999999999996)  // blocks of 144 and 156
    }

    func testMedianLikeNumpy() {
        XCTAssertEqual(numpyMedian([3, 1, 2]), 2)
        XCTAssertEqual(numpyMedian([4, 1, 3, 2]), 2.5)
        XCTAssertEqual(numpyMedian([0.1, 0.7]), 0.39999999999999997)
    }

    func testSearchSortedLikeNumpy() {
        let times = [0, 0.1, 0.1, 0.2, 0.3]
        XCTAssertEqual(searchSorted(times, [0.1, 0.25]), [1, 4])
        XCTAssertEqual(searchSorted(times, [0.1], right: true), [3])
        XCTAssertEqual(searchSorted(times, [-1]), [0])
        XCTAssertEqual(searchSorted(times, [9], right: true), [5])
        XCTAssertEqual(searchSorted([], [1]), [0])
    }

    func testLeastSquaresMatchesNumpy() {
        // np.linalg.lstsq on a bounce hinge fit.
        let offsets = [-0.1, -0.0667, -0.0333, 0, 0.0333, 0.0667, 0.1]
        let values = [0.50, 0.53, 0.561, 0.592, 0.571, 0.552, 0.529]
        let hinge = offsets.map { [1, min($0, 0), max($0, 0)] }
        assertClose(LeastSquares.solve(hinge, values.map { [$0] }).map { $0[0] },
                    [0.5919877520631761, 0.923348344856094, -0.6212229773550765])
        // np.polynomial.polynomial.polyfit with two columns.
        let coefficients = LeastSquares.polyfit(
            [-0.05, -0.0333, -0.0167, 0, 0.0167],
            [[100, 200], [101.5, 199], [103.25, 198.5], [104, 198.25], [106.5, 197]], degree: 2)
        assertClose(coefficients[0], [104.52809572870234, 197.89295806336744])
        assertClose(coefficients[1], [101.46351260225659, -42.60172783757134])
        assertClose(coefficients[2], [254.74346570678472, -63.24336837482077])
    }

    func testRankDeficientSystemsGetTheMinimumNormSolution() {
        assertClose(LeastSquares.solve([[1, 1], [1, 1]], [[2], [4]]).map { $0[0] }, [1.5, 1.5])
        assertClose(LeastSquares.solve([[1, 2, 3]], [[6]]).map { $0[0] },
                    [0.42857142857142844, 0.8571428571428572, 1.2857142857142858])
        // Two samples at the same time: numpy's polyfit warns and returns [2, 0, 0].
        let repeated = LeastSquares.polyfit([0, 0, 0.1], [[1], [3], [2]], degree: 2).map { $0[0] }
        XCTAssertEqual(repeated[0], 2, accuracy: 1e-9)
        XCTAssertEqual(repeated[1], 0, accuracy: 1e-9)
        XCTAssertEqual(repeated[2], 0, accuracy: 1e-9)
    }

    func testSingularValues() {
        assertClose(LeastSquares.singularValues([[2, 0, 1], [0, 3, 0], [1, 0, 2]]).sorted(by: >), [3, 3, 1])
        assertClose(LeastSquares.singularValues([[0, 0], [0, 0]]), [0, 0])
    }

    private func assertClose(_ actual: [Double], _ expected: [Double], relative: Double = 1e-9,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        let scale = max(expected.map(abs).max() ?? 1, 1e-300)
        for (a, e) in zip(actual, expected) {
            XCTAssertEqual(a, e, accuracy: relative * scale, "\(actual) vs \(expected)", file: file, line: line)
        }
    }
}
