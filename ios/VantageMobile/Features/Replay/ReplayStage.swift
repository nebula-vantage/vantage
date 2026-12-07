import SceneKit
import UIKit
import VantageKit

/// The 3D replay's scene: the court and net, the players, the ball with its trail and a shadow
/// straight below it (so its height reads from any angle), and where it landed. `show(time:playing:)`
/// moves everything to a moment; the camera moves between the views or orbits freely.
@MainActor
final class ReplayStage {
    let scene = SCNScene()
    let timeline: ReplayTimeline
    let space: CourtSpace
    let cameraNode = SCNNode()
    private(set) weak var view: SCNView?

    private let court: ReplayCourtNode
    private let figures: [ReplayFigure]
    private let ball = SCNNode()
    private let ballMaterial = SCNMaterial()
    private let halo = SCNNode()
    private let haloMaterial = SCNMaterial()
    private let drop = SCNNode()
    private let dropMaterial = SCNMaterial()
    private let trail = SCNNode()
    private let trailMaterial = SCNMaterial()
    private let marks: [ReplayMark]
    private let ambient = SCNLight()
    private let sun = SCNLight()
    private var palette: ReplayPalette?
    private var lastShown: CFTimeInterval?

    /// Seconds of flight the trail shows behind the ball.
    static let trailSeconds = 2.0
    /// How long a landing mark stays (replay.js keeps them six seconds).
    static let markSeconds = 6.0
    /// How long a hitter's band flashes.
    static let hitSeconds = 0.6
    /// A pickleball is 74 mm across; drawn at 2.2 times that, it stays visible from the far views.
    static let ballRadius = 0.082

    var showsBallPath = true
    var showsPlayers = true {
        didSet { figures.forEach { $0.node.isHidden = !showsPlayers } }
    }
    /// The orbit the camera was last sent to; nil once the player has turned it themselves.
    private(set) var orbit: ReplayOrbit?
    private var aspect: Double = 0.85

    init(timeline: ReplayTimeline) {
        self.timeline = timeline
        let replay = timeline.replay
        space = CourtSpace(court: replay.court)
        court = ReplayCourtNode(court: replay.court, space: space)
        figures = replay.players.map(ReplayFigure.init)
        marks = (0..<14).map { _ in ReplayMark() }

        scene.rootNode.addChildNode(court.node)
        figures.forEach { scene.rootNode.addChildNode($0.node) }
        marks.forEach { scene.rootNode.addChildNode($0.node) }
        buildBall()
        trailMaterial.lightingModel = .constant
        trailMaterial.writesToDepthBuffer = false
        trailMaterial.blendMode = .alpha
        // Below 1, so SceneKit draws the trail blended and its vertices' alpha fades it.
        trailMaterial.transparency = 0.999
        trail.renderingOrder = 20
        trail.castsShadow = false
        scene.rootNode.addChildNode(trail)
        buildLights()

        let camera = SCNCamera()
        camera.zNear = 0.1
        camera.zFar = 400
        cameraNode.camera = camera
        cameraNode.name = "replay camera"
        scene.rootNode.addChildNode(cameraNode)
        scene.fogStartDistance = 38
        scene.fogEndDistance = 95
        scene.fogDensityExponent = 1.4
    }

    /// Shows the scene in `view`, from `start`.
    func attach(to view: SCNView, start: ReplayView3D) {
        self.view = view
        view.scene = scene
        view.pointOfView = cameraNode
        let controller = view.defaultCameraController
        controller.interactionMode = .orbitTurntable
        controller.worldUp = SCNVector3(0, 1, 0)
        controller.minimumVerticalAngle = 2
        controller.maximumVerticalAngle = 89
        controller.inertiaEnabled = true
        go(to: start, animated: false)
    }

    func paint(_ palette: ReplayPalette) {
        guard palette != self.palette else { return }
        self.palette = palette
        scene.background.contents = palette.background
        scene.fogColor = palette.background
        view?.backgroundColor = palette.background
        court.paint(palette)
        figures.forEach { $0.paint(palette) }
        marks.forEach { $0.paint(palette) }
        ballMaterial.diffuse.contents = palette.ball
        ballMaterial.emission.contents = palette.ball.withAlphaComponent(palette.dark ? 0.55 : 0.3)
        haloMaterial.diffuse.contents = Self.radialImage(palette.ball, alpha: palette.dark ? 0.55 : 0.4)
        dropMaterial.diffuse.contents = Self.radialImage(.black, alpha: palette.dark ? 0.75 : 0.42)
        // Ambient and sunlight add up to about the theme's own colours on the court (1000 is full
        // strength), so the court looks like the diagrams; shadows darken it from there.
        ambient.intensity = palette.dark ? 640 : 600
        sun.intensity = palette.dark ? 520 : 480
        sun.shadowColor = UIColor.black.withAlphaComponent(palette.dark ? 0.45 : 0.2)
    }

    // MARK: - A moment

    /// Everything as it was at `time`. Playing, players turn smoothly; otherwise they face at once.
    func show(time: Double, playing: Bool) {
        let now = CACurrentMediaTime()
        let elapsed = min(max(0, now - (lastShown ?? now)), 0.1)
        lastShown = now
        let state = timeline.ball(at: time)
        placeBall(state)
        placeTrail(time: time, visible: state != nil || playing)
        placeFigures(time: time, ball: state?.position, smoothing: playing ? elapsed : nil)
        placeMarks(time: time)
    }

    private func placeBall(_ state: ReplayTimeline.BallState?) {
        guard let state else {
            [ball, halo, drop].forEach { $0.isHidden = true }
            return
        }
        let position = space.point(state.position)
        let lifted = SCNVector3(position.x, max(position.y, Float(Self.ballRadius)), position.z)
        ball.isHidden = false
        halo.isHidden = false
        ball.position = lifted
        halo.position = lifted
        ball.opacity = state.quality.isEstimated ? 0.7 : 1
        // The shadow straight below fades and spreads as the ball rises.
        let height = max(0, state.position.z)
        drop.isHidden = false
        drop.position = SCNVector3(position.x, 0.012, position.z)
        drop.opacity = CGFloat(max(0.18, 1 - height / 3.5))
        drop.scale = SCNVector3(repeating: Float(1 + min(height, 4) * 0.22))
    }

    private func placeTrail(time: Double, visible: Bool) {
        guard showsBallPath, visible, let palette else {
            trail.geometry = nil
            return
        }
        let runs = timeline.trail(endingAt: time, length: Self.trailSeconds, step: 1.0 / 60)
        trail.geometry = ReplayTrail.geometry(runs: runs, space: space, color: palette.ball,
                                              length: Self.trailSeconds, material: trailMaterial)
    }

    private func placeFigures(time: Double, ball: CourtVector?, smoothing elapsed: Double?) {
        let hit = timeline.latest(.hit, before: time, within: Self.hitSeconds)
        for figure in figures {
            guard let spot = timeline.position(of: figure.player, at: time) else {
                figure.node.isHidden = true
                continue
            }
            figure.node.isHidden = !showsPlayers
            figure.node.position = space.point(x: spot.x, y: spot.y)
            // Toward the ball while it's near; otherwise toward the net (replay.js `facingFor`).
            let toward: Float
            if let ball, hypot(ball.x - spot.x, ball.y - spot.y) < 7 {
                toward = space.yaw(dx: ball.x - spot.x, dy: ball.y - spot.y)
            } else {
                toward = space.yaw(dx: 0, dy: figure.player.side == .near ? 1 : -1)
            }
            if let current = figure.facing, let elapsed {
                // replay.js eases 18% of the way each frame at 60 fps.
                let step = Float(1 - pow(1 - 0.18, elapsed * 60))
                figure.facing = current + Self.angleDelta(from: current, to: toward) * step
            } else {
                figure.facing = toward
            }
            figure.node.eulerAngles.y = figure.facing ?? toward
            let flash = hit.flatMap { $0.player == figure.player.id ? 1 - (time - $0.timeS) / Self.hitSeconds : nil }
            figure.highlight(flash ?? 0)
        }
    }

    private func placeMarks(time: Double) {
        let recent = Array(timeline.bounces(before: time, within: Self.markSeconds).suffix(marks.count))
        for (index, mark) in marks.enumerated() {
            guard index < recent.count, let spot = recent[index].courtM else {
                mark.node.isHidden = true
                continue
            }
            let event = recent[index]
            mark.node.isHidden = false
            mark.node.position = space.point(x: spot.x, y: spot.y, height: 0.014)
            mark.show(call: event.call ?? .inBounds, close: event.nearLine == true, age: time - event.timeS,
                      lifetime: Self.markSeconds)
        }
    }

    private static func angleDelta(from: Float, to: Float) -> Float { atan2(sin(to - from), cos(to - from)) }

    // MARK: - Camera

    /// Moves the camera to `target`'s framing for the stage's shape.
    func go(to target: ReplayView3D, animated: Bool) {
        cameraNode.removeAllActions()
        let orbit = target.orbit(for: timeline.replay)
        self.orbit = orbit
        // The camera controller may have swapped in a copy of the camera while it was turned: carry
        // on from where that copy is.
        if let view, let current = view.pointOfView, current !== cameraNode {
            cameraNode.simdWorldTransform = current.presentation.simdWorldTransform
            if let lens = current.camera, let camera = cameraNode.camera {
                camera.fieldOfView = lens.fieldOfView
                camera.projectionDirection = lens.projectionDirection
            }
            view.pointOfView = cameraNode
        }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.75 : 0
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        cameraNode.position = space.point(orbit.eye)
        cameraNode.look(at: space.point(orbit.target), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
        applyLens()
        SCNTransaction.commit()
        view?.defaultCameraController.target = space.point(orbit.target)
    }

    /// The player turned or zoomed the camera: no view is selected any more.
    func freeOrbit() { orbit = nil }

    /// Turns the camera `degrees` around the court over `duration` seconds, as a slow drag would,
    /// from the view it's in. Nothing is selected after.
    func turn(by degrees: Double, duration: Double) {
        guard let start = orbit else { return }
        orbit = nil
        let space = space
        let turning = SCNAction.customAction(duration: duration) { node, elapsed in
            let progress = Double(elapsed) / duration
            var step = start
            step.azimuth += degrees * progress * progress * (3 - 2 * progress)
            node.position = space.point(step.eye)
            node.look(at: space.point(step.target), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
        }
        cameraNode.runAction(turning)
    }

    /// The stage's shape changed: keep the current view framed.
    func resize(aspect: Double) {
        guard aspect.isFinite, aspect > 0, abs(aspect - self.aspect) > 0.001 else { return }
        self.aspect = aspect
        if orbit != nil { applyLens() }
    }

    private func applyLens() {
        guard let orbit, let camera = cameraNode.camera else { return }
        let lens = orbit.fieldOfView(forAspect: aspect)
        camera.projectionDirection = lens.direction
        camera.fieldOfView = CGFloat(lens.degrees)
    }

    // MARK: - Building

    private func buildBall() {
        let sphere = SCNSphere(radius: CGFloat(Self.ballRadius))
        sphere.segmentCount = 32
        ballMaterial.lightingModel = .blinn
        ballMaterial.specular.contents = UIColor(white: 1, alpha: 0.6)
        ballMaterial.shininess = 0.6
        sphere.firstMaterial = ballMaterial
        ball.geometry = sphere
        ball.castsShadow = false
        ball.renderingOrder = 30

        let glow = SCNPlane(width: 0.62, height: 0.62)
        haloMaterial.lightingModel = .constant
        haloMaterial.writesToDepthBuffer = false
        haloMaterial.blendMode = .alpha
        glow.firstMaterial = haloMaterial
        halo.geometry = glow
        halo.constraints = [SCNBillboardConstraint()]
        halo.castsShadow = false
        halo.renderingOrder = 25

        let shadow = SCNPlane(width: 0.36, height: 0.36)
        dropMaterial.lightingModel = .constant
        dropMaterial.writesToDepthBuffer = false
        dropMaterial.blendMode = .alpha
        shadow.firstMaterial = dropMaterial
        drop.geometry = shadow
        drop.eulerAngles.x = -.pi / 2
        drop.castsShadow = false
        drop.renderingOrder = 5

        [drop, halo, ball].forEach { scene.rootNode.addChildNode($0) }
    }

    private func buildLights() {
        ambient.type = .ambient
        ambient.color = UIColor.white
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        sun.type = .directional
        sun.color = UIColor.white
        sun.castsShadow = true
        sun.shadowMode = .forward
        sun.shadowSampleCount = 12
        sun.shadowRadius = 5
        sun.shadowMapSize = CGSize(width: 2048, height: 2048)
        sun.automaticallyAdjustsShadowProjection = true
        sun.maximumShadowDistance = 45
        let sunNode = SCNNode()
        sunNode.light = sun
        sunNode.eulerAngles = SCNVector3(-1.0, 0.55, 0)
        scene.rootNode.addChildNode(sunNode)
    }

    /// A soft round spot of `color`, clear at its edge.
    static func radialImage(_ color: UIColor, alpha: CGFloat) -> UIImage {
        let size = CGSize(width: 64, height: 64)
        return UIGraphicsImageRenderer(size: size).image { context in
            let colors = [color.withAlphaComponent(alpha).cgColor, color.withAlphaComponent(alpha * 0.35).cgColor,
                          color.withAlphaComponent(0).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                            locations: [0, 0.45, 1]) else { return }
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            context.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                                 endRadius: size.width / 2, options: [])
        }
    }
}

/// One landing mark: a dot when the ball landed in, a ring when out, paler for a close call (as
/// Landing spots draws them), with a ripple as it lands, fading over its lifetime.
@MainActor
final class ReplayMark {
    let node = SCNNode()
    private let fill = SCNMaterial()
    private let edge = SCNMaterial()
    private let wave = SCNMaterial()
    private let dot: SCNNode
    private let ring: SCNNode
    private let ripple: SCNNode

    init() {
        for material in [fill, edge, wave] {
            material.lightingModel = .constant
            material.writesToDepthBuffer = false
        }
        let disc = SCNCylinder(radius: 0.12, height: 0.002)
        disc.radialSegmentCount = 36
        disc.firstMaterial = fill
        dot = SCNNode(geometry: disc)
        let band = SCNTube(innerRadius: 0.095, outerRadius: 0.135, height: 0.002)
        band.radialSegmentCount = 36
        band.firstMaterial = edge
        ring = SCNNode(geometry: band)
        ring.position.y = 0.001
        let pulse = SCNTube(innerRadius: 0.2, outerRadius: 0.23, height: 0.002)
        pulse.radialSegmentCount = 48
        pulse.firstMaterial = wave
        ripple = SCNNode(geometry: pulse)
        for child in [dot, ring, ripple] {
            child.castsShadow = false
            node.addChildNode(child)
        }
        node.renderingOrder = 6
        node.isHidden = true
    }

    private var ballColor = UIColor.orange
    private var outFill = UIColor.white

    func paint(_ palette: ReplayPalette) {
        edge.diffuse.contents = palette.ball
        wave.diffuse.contents = palette.ball
        ballColor = palette.ball
        outFill = palette.markOutFill
    }

    func show(call: Bounce.Call, close: Bool, age: Double, lifetime: Double) {
        fill.diffuse.contents = call == .inBounds ? ballColor : outFill
        ring.isHidden = call == .inBounds
        node.opacity = CGFloat(max(0, 1 - age / lifetime) * (close ? 0.55 : 1))
        let rippling = age < 0.9
        ripple.isHidden = !rippling
        if rippling {
            ripple.opacity = CGFloat(1 - age / 0.9)
            ripple.scale = SCNVector3(repeating: Float(1 + age * 2.4))
        }
    }
}
