import AVFoundation
import XCTest
@testable import VantageMobile

final class CameraPreviewTests: XCTestCase {
    @MainActor
    func testDismantleReturnsWhileTheCaptureQueueIsDisconnecting() async {
        let layer = GatedPreviewLayer()
        let camera = CameraSession()
        let surface = PreviewSurface(camera: camera, preview: layer)
        let mounted = expectation(for: NSPredicate { _, _ in layer.superlayer != nil }, evaluatedWith: nil)
        await fulfillment(of: [mounted], timeout: 5)

        // Exercise the same SwiftUI teardown callback as closing Camera or showing a saved take.
        CameraPreview.dismantleUIView(surface, coordinator: .init())
        XCTAssertNil(layer.superlayer)
        await fulfillment(of: [layer.disconnecting], timeout: 5)
        layer.allowDisconnect.signal()
        await fulfillment(of: [layer.disconnected], timeout: 5)
    }

    @MainActor
    func testLeavingDuringConnectionCannotMountTheDismissedPreview() async {
        let camera = CameraSession()
        let layer = GatedPreviewLayer()
        layer.pauseConnection = true
        let surface = PreviewSurface(camera: camera, preview: layer)
        await fulfillment(of: [layer.connecting], timeout: 5)

        // onDisappear can precede dismantleUIView and the main-queue attachment callback.
        camera.leave()
        layer.allowConnect.signal()
        await fulfillment(of: [layer.disconnecting], timeout: 5)
        layer.allowDisconnect.signal()
        await fulfillment(of: [layer.disconnected], timeout: 5)
        XCTAssertNil(layer.superlayer)
        CameraPreview.dismantleUIView(surface, coordinator: .init())
    }
}

/// Keep the test independent of camera hardware and AVFoundation teardown speed.
private final class GatedPreviewLayer: AVCaptureVideoPreviewLayer {
    var pauseConnection = false
    let connecting = XCTestExpectation(description: "Capture queue entered preview connect")
    let allowConnect = DispatchSemaphore(value: 0)
    let disconnecting = XCTestExpectation(description: "Capture queue entered preview disconnect")
    let allowDisconnect = DispatchSemaphore(value: 0)
    let disconnected = XCTestExpectation(description: "Capture session detached")

    override var session: AVCaptureSession? {
        get { super.session }
        set {
            if newValue != nil, pauseConnection {
                connecting.fulfill()
                XCTAssertFalse(Thread.isMainThread)
                XCTAssertEqual(allowConnect.wait(timeout: .now() + 5), .success)
            }
            guard newValue == nil, super.session != nil else {
                super.session = newValue
                return
            }
            disconnecting.fulfill()
            if Thread.isMainThread {
                XCTFail("Preview disconnect blocks the main thread during dismissal")
            } else {
                XCTAssertEqual(allowDisconnect.wait(timeout: .now() + 5), .success)
            }
            super.session = nil
            disconnected.fulfill()
        }
    }
}
