import Foundation

// Arithmetic the desktop statistics get from CPython and numpy, reproduced operation for
// operation so the phone's results match the desktop's bit for bit where the inputs do.
// Swift doesn't fuse `a * b + c` into one rounding, and neither do Python or numpy's elementwise
// operations, so plain expressions in the same order give the same doubles.

/// `math.hypot(x, y)` as CPython 3.13 computes it (vector_norm: power-of-two scaling, exact
/// squares, compensated sums and a differential correction of the square root). Darwin's
/// `hypot` differs from it in the last bit for about one input in eight.
func pythonHypot(_ x: Double, _ y: Double) -> Double {
    let a = abs(x), b = abs(y)
    var largest = 0.0
    for value in [a, b] where value > largest { largest = value }
    if largest.isInfinite { return largest }
    if a.isNaN || b.isNaN { return .nan }
    if largest == 0 { return 0 }
    return vectorNorm(a, b, largest: largest)
}

/// `math.dist(a, b)` for two points.
func pythonDist(_ a: PixelPoint, _ b: PixelPoint) -> Double { pythonHypot(a.x - b.x, a.y - b.y) }
func pythonDist(_ a: CourtPoint, _ b: CourtPoint) -> Double { pythonHypot(a.x - b.x, a.y - b.y) }

private func vectorNorm(_ a: Double, _ b: Double, largest: Double) -> Double {
    let exponent = frexp(largest).1
    if exponent < -1023 {
        // 2^-exponent would overflow: make subnormals normal first.
        let tiny = Double.leastNormalMagnitude
        return tiny * vectorNorm(a / tiny, b / tiny, largest: largest / tiny)
    }
    let scale = scalbn(1.0, -exponent)
    var sum = 1.0, fraction1 = 0.0, fraction2 = 0.0
    for value in [a, b] {
        let x = value * scale
        let square = exactProduct(x, x)
        let total = fastTwoSum(sum, square.high)
        sum = total.high
        fraction1 += square.low
        fraction2 += total.low
    }
    var h = (sum - 1.0 + (fraction1 + fraction2)).squareRoot()
    let square = exactProduct(-h, h)
    let total = fastTwoSum(sum, square.high)
    sum = total.high
    fraction1 += square.low
    fraction2 += total.low
    let x = sum - 1.0 + (fraction1 + fraction2)
    h += x / (2.0 * h)
    return h / scale
}

private func exactProduct(_ x: Double, _ y: Double) -> (high: Double, low: Double) {
    let product = x * y
    return (product, (-product).addingProduct(x, y))
}

private func fastTwoSum(_ a: Double, _ b: Double) -> (high: Double, low: Double) {
    let sum = a + b
    return (sum, (a - sum) + b)
}

/// Python's built-in `sum` of floats: since 3.12 a Neumaier-compensated sum, starting from the
/// integer 0 (so an empty sum is 0).
func pythonSum<S: Sequence>(_ values: S) -> Double where S.Element == Double {
    var iterator = values.makeIterator()
    guard let first = iterator.next() else { return 0 }
    var total = 0 + first
    var compensation = 0.0
    while let x = iterator.next() {
        let sum = total + x
        compensation += abs(total) >= abs(x) ? (total - sum) + x : (x - sum) + total
        total = sum
    }
    if compensation != 0 && compensation.isFinite { total += compensation }
    return total
}

/// numpy's float64 `sum` (`np.add.reduce`): pairwise summation in blocks of eight accumulators,
/// added to the reduction's initial 0.
func numpySum(_ values: [Double]) -> Double { 0.0 + pairwiseSum(values[...]) }

/// `np.mean` of a float64 array.
func numpyMean(_ values: [Double]) -> Double { numpySum(values) / Double(values.count) }

private func pairwiseSum(_ values: ArraySlice<Double>) -> Double {
    let n = values.count, start = values.startIndex
    if n < 8 {
        var sum = -0.0
        for value in values { sum += value }
        return sum
    }
    if n <= 128 {
        var r = Array(values[start..<start + 8])
        var i = 8
        while i < n - n % 8 {
            for k in 0..<8 { r[k] += values[start + i + k] }
            i += 8
        }
        var sum = ((r[0] + r[1]) + (r[2] + r[3])) + ((r[4] + r[5]) + (r[6] + r[7]))
        while i < n {
            sum += values[start + i]
            i += 1
        }
        return sum
    }
    var half = n / 2
    half -= half % 8
    return pairwiseSum(values[start..<start + half]) + pairwiseSum(values[(start + half)...])
}

/// `np.median` of finite values: the middle value, or the mean of the middle two.
func numpyMedian(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    let middle = sorted.count / 2
    return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
}

/// `np.searchsorted(array, keys, side=...)` with numpy's binary search, which starts each key
/// from the previous key's bound when the keys ascend.
func searchSorted(_ array: [Double], _ keys: [Double], right: Bool = false) -> [Int] {
    // numpy orders NaN last; side="right" compares with <=, side="left" with <.
    func less(_ a: Double, _ b: Double) -> Bool { a < b || (b.isNaN && !a.isNaN) }
    func compare(_ a: Double, _ b: Double) -> Bool { right ? !less(b, a) : less(a, b) }
    var results: [Int] = []
    guard var lastKey = keys.first else { return results }
    var low = 0, high = array.count
    for key in keys {
        if compare(lastKey, key) {
            high = array.count
        } else {
            low = 0
            high = high < array.count ? high + 1 : array.count
        }
        lastKey = key
        while low < high {
            let middle = low + (high - low) >> 1
            if compare(array[middle], key) { low = middle + 1 } else { high = middle }
        }
        results.append(low)
    }
    return results
}
