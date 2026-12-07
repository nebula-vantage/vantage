import Foundation
import SceneKit
import VantageKit

/// The replay's camera views, as the web's (replay.js `VIEWS`): an orbit around a point on the
/// court. Azimuth 0 looks from behind the near baseline, 90° from the right sideline; elevation is
/// above the court. Each is framed for a stage of `designAspect`: on a narrower one the camera
/// keeps that framing's width, so the court isn't cut off at the sides; on a wider one, its height.
enum ReplayView3D: String, CaseIterable, Identifiable, Hashable {
    case angled, overhead, sideline, original

    var id: Self { self }

    var title: String {
        switch self {
        case .angled: "Angled"
        case .overhead: "Overhead"
        case .sideline: "Sideline"
        case .original: "Camera"
        }
    }

    /// What VoiceOver says for the view's button.
    var spokenTitle: String {
        switch self {
        case .angled: "Angled view"
        case .overhead: "Overhead view"
        case .sideline: "Sideline view"
        case .original: "The recording camera's angle"
        }
    }

    /// The orbit this view starts from. `original` comes from the recording's own camera.
    func orbit(for replay: MatchReplay) -> ReplayOrbit {
        let court = replay.court
        let middle = CourtVector(x: court.widthM / 2, y: court.netYM, z: 0)
        switch self {
        case .angled:
            // From behind the near baseline's left, high enough to see over the net.
            return ReplayOrbit(target: CourtVector(x: middle.x + 0.3, y: court.netYM - 0.6, z: 0), azimuth: -10,
                               elevation: 35, distance: 20, verticalFOV: 38, designAspect: 0.8)
        case .overhead:
            // Near baseline at the bottom, as the court diagrams draw it; not quite straight down,
            // which would leave "up" on screen undefined.
            return ReplayOrbit(target: middle, azimuth: 0, elevation: 88, distance: 24.5, verticalFOV: 40,
                               designAspect: 0.78)
        case .sideline:
            // From beside the right sideline, turned a little toward the near baseline.
            return ReplayOrbit(target: CourtVector(x: middle.x, y: court.netYM, z: 0.5), azimuth: 72,
                               elevation: 24, distance: 17.5, verticalFOV: 38, designAspect: 0.85)
        case .original:
            // The recording camera's angle on the court, framed like the other views: the phone is
            // held upright and there's no footage under the court to line up with, so the court
            // fills the stage rather than sitting small in the middle of a landscape frame.
            let recorded = ReplayOrbit(recorded: replay.camera)
            return ReplayOrbit(target: CourtVector(x: middle.x, y: court.netYM - 0.5, z: 0),
                               azimuth: recorded.azimuth, elevation: min(max(recorded.elevation, 6), 80),
                               distance: 20, verticalFOV: 38, designAspect: 0.8)
        }
    }
}

/// A camera orbiting `target` (court metres), as replay.js's orbit state.
struct ReplayOrbit: Equatable {
    var target: CourtVector
    /// Degrees: 0 looks from behind the near baseline toward the far one, 90 from the right sideline.
    var azimuth: Double
    /// Degrees above the court.
    var elevation: Double
    var distance: Double
    /// Degrees, for a stage of `designAspect`.
    var verticalFOV: Double
    var designAspect: Double

    init(target: CourtVector, azimuth: Double, elevation: Double, distance: Double, verticalFOV: Double,
         designAspect: Double) {
        self.target = target; self.azimuth = azimuth; self.elevation = elevation; self.distance = distance
        self.verticalFOV = verticalFOV; self.designAspect = designAspect
    }

    /// The recorded viewpoint, as an orbit around the point where it looks at the court
    /// (replay.js `recordedOrbit`), framed for the recorded picture's shape.
    init(recorded camera: MatchReplay.Camera) {
        let eye = camera.positionM
        let length = max(camera.forward.length, 1e-9)
        let forward = camera.forward * (1 / length)
        let reach = forward.z < -0.05 ? -eye.z / forward.z : 20
        let target = eye + forward * reach
        let offset = eye - target
        let distance = max(offset.length, 0.5)
        self.init(target: target, azimuth: atan2(offset.x, -offset.y) * 180 / .pi,
                  elevation: asin(min(1, max(-1, offset.z / distance))) * 180 / .pi, distance: distance,
                  verticalFOV: camera.verticalFovDeg, designAspect: max(camera.aspect, 0.1))
    }

    /// Where the camera stands, in court metres.
    var eye: CourtVector {
        let az = azimuth * .pi / 180, el = elevation * .pi / 180
        return CourtVector(x: target.x + distance * sin(az) * cos(el), y: target.y - distance * cos(az) * cos(el),
                           z: target.z + distance * sin(el))
    }

    /// The field of view for a stage of `aspect` (width over height), and the axis it spans.
    func fieldOfView(forAspect aspect: Double) -> (degrees: Double, direction: SCNCameraProjectionDirection) {
        guard aspect.isFinite, aspect > 0, aspect < designAspect else { return (verticalFOV, .vertical) }
        // Narrower than designed: keep the designed width.
        let half = verticalFOV * .pi / 360
        return (2 * atan(tan(half) * designAspect) * 180 / .pi, .horizontal)
    }
}

/// Court metres to SceneKit's space: y up, the court centred on the origin, the near baseline
/// toward +z (in front of a camera behind it looking down -z) and its left sideline toward -x.
struct CourtSpace {
    let court: MatchReplay.Court

    func point(_ p: CourtVector) -> SCNVector3 {
        SCNVector3(Float(p.x - court.widthM / 2), Float(p.z), Float(court.lengthM / 2 - p.y))
    }

    func point(x: Double, y: Double, height: Double = 0) -> SCNVector3 {
        point(CourtVector(x: x, y: y, z: height))
    }

    /// The angle about SceneKit's y axis that turns a node's -z (its front) toward court direction
    /// (dx, dy).
    func yaw(dx: Double, dy: Double) -> Float {
        // Court +x is SceneKit +x and court +y is SceneKit -z; a yaw of θ turns -z toward (-sin θ, -cos θ).
        Float(atan2(-dx, dy))
    }
}
