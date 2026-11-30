import CoreML
import XCTest
@testable import VantageKit

/// `Detector.forEachRow` reads the model's [1, N, 6] output straight from memory; these check it
/// gives exactly what `MLMultiArray`'s subscript gives, whatever the array's layout and type.
final class DetectorOutputTests: XCTestCase {
    /// Rows the way the subscript reads them, the reference.
    private func subscripted(_ array: MLMultiArray) -> [[Double]] {
        (0..<array.shape[1].intValue).map { row in
            (0..<6).map { array[[0, NSNumber(value: row), NSNumber(value: $0)]].doubleValue }
        }
    }

    private func rows(_ array: MLMultiArray) -> [[Double]] {
        var rows: [[Double]] = []
        Detector.forEachRow(of: array) { rows.append($0) }
        return rows
    }

    /// Values that only survive as themselves if read with the right type and stride: fractions,
    /// negatives, a class index, and float32 values a Double rounding would change.
    private func value(_ row: Int, _ column: Int) -> Double {
        Double(Float(Double(row) * 37.25 + Double(column) * 0.1 - 3.3))
    }

    func testContiguousFloat32MatchesSubscript() throws {
        let array = try MLMultiArray(shape: [1, 5, 6], dataType: .float32)
        for row in 0..<5 { for column in 0..<6 { array[[0, row, column] as [NSNumber]] = NSNumber(value: Float(value(row, column))) } }
        XCTAssertEqual(rows(array), subscripted(array))
        XCTAssertEqual(rows(array)[3][1], value(3, 1))
    }

    func testPaddedStridesAreFollowed() throws {
        // Rows padded to 8 values, as the Neural Engine can lay them out; the padding holds junk.
        let rowCount = 4, rowStride = 8
        let storage = UnsafeMutablePointer<Float>.allocate(capacity: rowCount * rowStride)
        storage.initialize(repeating: -999, count: rowCount * rowStride)
        for row in 0..<rowCount { for column in 0..<6 { storage[row * rowStride + column] = Float(value(row, column)) } }
        let array = try MLMultiArray(dataPointer: storage, shape: [1, NSNumber(value: rowCount), 6], dataType: .float32,
                                     strides: [NSNumber(value: rowCount * rowStride), NSNumber(value: rowStride), 1]) { $0.deallocate() }
        XCTAssertEqual(rows(array), subscripted(array))
        XCTAssertFalse(rows(array).joined().contains(-999))
    }

    #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
    func testPaddedFloat16IsReadDirectly() throws {
        // Half-precision rows padded to 8, values a Float16 holds exactly only as itself.
        let rowCount = 3, rowStride = 8
        let storage = UnsafeMutablePointer<Float16>.allocate(capacity: rowCount * rowStride)
        storage.initialize(repeating: -999, count: rowCount * rowStride)
        for row in 0..<rowCount { for column in 0..<6 { storage[row * rowStride + column] = Float16(value(row, column)) } }
        let array = try MLMultiArray(dataPointer: storage, shape: [1, NSNumber(value: rowCount), 6], dataType: .float16,
                                     strides: [NSNumber(value: rowCount * rowStride), NSNumber(value: rowStride), 1]) { $0.deallocate() }
        XCTAssertEqual(rows(array), subscripted(array))
        XCTAssertEqual(rows(array)[2][4], Double(Float16(value(2, 4))))
        XCTAssertFalse(rows(array).joined().contains(-999))
    }
    #endif

    func testDoubleAndOtherTypesMatchSubscript() throws {
        for type in [MLMultiArrayDataType.double, .float16, .int32] {
            let array = try MLMultiArray(shape: [1, 3, 6], dataType: type)
            for row in 0..<3 { for column in 0..<6 { array[[0, row, column] as [NSNumber]] = NSNumber(value: row * 6 + column) } }
            XCTAssertEqual(rows(array), subscripted(array), "\(type.rawValue)")
            XCTAssertEqual(rows(array).count, 3)
        }
    }

    func testNoRows() throws {
        XCTAssertEqual(rows(try MLMultiArray(shape: [1, 0, 6], dataType: .float32)), [])
    }
}
