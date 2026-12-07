import SceneKit
import SwiftUI
import VantageKit

/// The replay's stage in SwiftUI: an SCNView showing `stage`, which turns with one finger, zooms
/// with a pinch and moves with two fingers (SceneKit's own camera control, orbiting the court's
/// middle). `onTurn` hears the first touch of any of those, so the view picker can let go of its
/// choice.
struct ReplaySceneView: UIViewRepresentable {
    let stage: ReplayStage
    let start: ReplayView3D
    let onTurn: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onTurn: onTurn) }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        // SceneKit draws when the scene or the camera changes: every frame while the replay plays
        // or the camera moves, and not at all while both are still.
        view.rendersContinuously = false
        view.allowsCameraControl = true
        view.isAccessibilityElement = false
        stage.paint(ReplayPalette(context.environment.colorScheme))
        stage.attach(to: view, start: start)
        for recognizer in [UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.touched(_:))),
                           UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.touched(_:)))] {
            recognizer.delegate = context.coordinator
            recognizer.cancelsTouchesInView = false
            view.addGestureRecognizer(recognizer)
        }
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.onTurn = onTurn
        stage.paint(ReplayPalette(context.environment.colorScheme))
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onTurn: () -> Void

        init(onTurn: @escaping () -> Void) { self.onTurn = onTurn }

        @objc func touched(_ recognizer: UIGestureRecognizer) {
            if recognizer.state == .began { onTurn() }
        }

        // Alongside SceneKit's own camera gestures, never instead of them.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
