import CoreGraphics
import XCTest
@testable import VantageKit

final class CourtFrameLayoutTests: XCTestCase {
    func testAspectFitKeepsBothEdgesOfWideAndTallVideosEditable() {
        for pixels in [CGSize(width: 1920, height: 1080), CGSize(width: 1080, height: 1920)] {
            for viewport in [CGSize(width: 375, height: 520), CGSize(width: 615, height: 240)] {
                let layout = CourtFrameLayout(pixels: pixels, viewport: viewport)
                XCTAssertLessThanOrEqual(layout.image.width, viewport.width + 0.001)
                XCTAssertLessThanOrEqual(layout.image.height, viewport.height + 0.001)
                XCTAssertEqual(layout.image.midX, viewport.width / 2, accuracy: 0.001)
                XCTAssertEqual(layout.image.midY, viewport.height / 2, accuracy: 0.001)
                for corner in [PixelPoint(x: 0, y: 0), PixelPoint(x: pixels.width - 1, y: pixels.height - 1)] {
                    let mapped = layout.pixel(at: layout.position(of: corner))
                    XCTAssertEqual(mapped.x, corner.x, accuracy: 0.001)
                    XCTAssertEqual(mapped.y, corner.y, accuracy: 0.001)
                }
            }
        }
    }

    func testPanKeepsImageCoveringViewportAndPreservesPinCoordinates() {
        let pixels = CGSize(width: 1920, height: 1080)
        let corner = PixelPoint(x: 27, y: 1055)
        for viewport in [CGSize(width: 375, height: 480), CGSize(width: 615, height: 240)] {
            let layout = CourtFrameLayout(pixels: pixels, viewport: viewport, zoom: 4, pan: CGPoint(x: 4, y: -4))
            XCTAssertEqual(layout.canvas.minX, 0, accuracy: 0.001)
            XCTAssertEqual(layout.canvas.maxY, viewport.height, accuracy: 0.001)
            let pin = layout.position(of: corner)
            XCTAssertTrue(CGRect(origin: .zero, size: viewport).contains(pin))
            let result = layout.pixel(at: pin)
            XCTAssertEqual(result.x, corner.x, accuracy: 0.001)
            XCTAssertEqual(result.y, corner.y, accuracy: 0.001)
        }
    }

    func testOffFrameAreaIsOptionalAndDragClampsToLegalRange() {
        let pixels = CGSize(width: 1920, height: 1080), viewport = CGSize(width: 375, height: 480)
        let outside = PixelPoint(x: -60, y: 1150)
        let fit = CourtFrameLayout(pixels: pixels, viewport: viewport)
        XCTAssertFalse(fit.canvas.contains(fit.position(of: outside)))
        let padded = CourtFrameLayout(pixels: pixels, viewport: viewport, margin: 100)
        XCTAssertTrue(padded.canvas.contains(padded.position(of: outside)))
        let mapped = padded.pixel(at: padded.position(of: outside))
        XCTAssertEqual(mapped.x, outside.x, accuracy: 0.001)
        XCTAssertEqual(mapped.y, outside.y, accuracy: 0.001)
        let clamped = padded.pixel(at: CGPoint(x: padded.canvas.minX - 42, y: padded.canvas.maxY + 42))
        XCTAssertEqual(clamped.x, -100, accuracy: 0.001)
        XCTAssertLessThan(clamped.y, 1180)
        XCTAssertGreaterThan(clamped.y, 1179)
    }

    func testFrameTimestampRoundTripsAndOlderCalibrationsStillDecode() throws {
        let original = Data("""
            {"width":1920,"height":1080,"corners":[[40,800],[900,800],[700,200],[275,200]]}
            """.utf8)
        let legacy = try JSONDecoder().decode(CourtCalibration.self, from: original)
        XCTAssertNil(legacy.frameTime)
        var saved = legacy
        saved.frameTime = 23.625
        let reopened = try JSONDecoder().decode(CourtCalibration.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(reopened, saved)
        XCTAssertEqual(reopened.corners, legacy.corners)
    }
}
