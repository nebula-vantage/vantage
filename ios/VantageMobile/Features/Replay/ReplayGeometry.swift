import SceneKit
import UIKit
import VantageKit

/// The replay's fixed scenery: the court, its lines, the kitchen and the net, built once from the
/// replay's court and coloured by `paint(_:)`.
@MainActor
final class ReplayCourtNode {
    let node = SCNNode()
    private let floor = SCNMaterial()
    private let surface = SCNMaterial()
    private let kitchen = SCNMaterial()
    private let line = SCNMaterial()
    private let mesh = SCNMaterial()
    private let tape = SCNMaterial()
    private let post = SCNMaterial()

    /// Lines are two inches wide.
    private static let lineWidth = 0.0508
    /// The posts stand a foot outside each sideline.
    static let postOutside = 0.3048

    init(court: MatchReplay.Court, space: CourtSpace) {
        for material in [floor, surface, kitchen, line] {
            material.lightingModel = .lambert
            material.isDoubleSided = false
        }
        let ground = SCNFloor()
        ground.reflectivity = 0
        ground.firstMaterial = floor
        node.addChildNode(SCNNode(geometry: ground))

        let w = court.widthM, l = court.lengthM, net = court.netYM, k = court.kitchenDepthM
        node.addChildNode(Self.flat(width: w, depth: l, center: space.point(x: w / 2, y: l / 2, height: 0.002),
                                    material: surface))
        node.addChildNode(Self.flat(width: w, depth: 2 * k, center: space.point(x: w / 2, y: net, height: 0.004),
                                    material: kitchen))
        let half = Self.lineWidth / 2
        let segments: [(CourtPoint, CourtPoint)] = [
            (CourtPoint(x: -half, y: 0), CourtPoint(x: w + half, y: 0)),
            (CourtPoint(x: -half, y: l), CourtPoint(x: w + half, y: l)),
            (CourtPoint(x: 0, y: 0), CourtPoint(x: 0, y: l)),
            (CourtPoint(x: w, y: 0), CourtPoint(x: w, y: l)),
            (CourtPoint(x: 0, y: net - k), CourtPoint(x: w, y: net - k)),
            (CourtPoint(x: 0, y: net + k), CourtPoint(x: w, y: net + k)),
            (CourtPoint(x: w / 2, y: 0), CourtPoint(x: w / 2, y: net - k)),
            (CourtPoint(x: w / 2, y: net + k), CourtPoint(x: w / 2, y: l)),
        ]
        for (a, b) in segments {
            let horizontal = a.y == b.y
            let width = horizontal ? abs(b.x - a.x) : Self.lineWidth
            let depth = horizontal ? Self.lineWidth : abs(b.y - a.y)
            node.addChildNode(Self.flat(width: width, depth: depth,
                                        center: space.point(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, height: 0.006),
                                        material: line))
        }
        node.addChildNode(netNode(court: court, space: space))
        node.childNodes.forEach { $0.castsShadow = false }
    }

    func paint(_ palette: ReplayPalette) {
        floor.diffuse.contents = palette.floor
        surface.diffuse.contents = palette.court
        kitchen.diffuse.contents = palette.kitchen
        line.diffuse.contents = palette.line
        mesh.diffuse.contents = Self.meshImage(color: palette.netMesh)
        tape.diffuse.contents = palette.netTape
        post.diffuse.contents = palette.post
    }

    /// A horizontal rectangle `width` across (x) and `depth` along the court, centred at `center`.
    private static func flat(width: Double, depth: Double, center: SCNVector3, material: SCNMaterial) -> SCNNode {
        let plane = SCNPlane(width: CGFloat(width), height: CGFloat(depth))
        plane.firstMaterial = material
        let node = SCNNode(geometry: plane)
        node.eulerAngles.x = -.pi / 2
        node.position = center
        return node
    }

    /// The net between its posts: a see-through mesh sagging from the posts to the centre, its
    /// white tape along the top and the posts.
    private func netNode(court: MatchReplay.Court, space: CourtSpace) -> SCNNode {
        let net = SCNNode()
        let left = -Self.postOutside, right = court.widthM + Self.postOutside
        let columns = 24
        let xs = (0...columns).map { left + (right - left) * Double($0) / Double(columns) }
        var vertices: [SCNVector3] = [], uvs: [CGPoint] = []
        for x in xs {
            let top = court.netTop(atX: x)
            vertices.append(space.point(x: x, y: court.netYM, height: 0.04))
            vertices.append(space.point(x: x, y: court.netYM, height: top))
            // A mesh cell every 8 cm.
            uvs.append(CGPoint(x: (x - left) / 0.08, y: 0.04 / 0.08))
            uvs.append(CGPoint(x: (x - left) / 0.08, y: top / 0.08))
        }
        var indices: [Int32] = []
        for column in 0..<columns {
            let a = Int32(column * 2)
            indices += [a, a + 2, a + 1, a + 1, a + 2, a + 3]
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices),
                                             SCNGeometrySource(textureCoordinates: uvs)],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        mesh.lightingModel = .constant
        mesh.isDoubleSided = true
        mesh.writesToDepthBuffer = false
        mesh.diffuse.wrapS = .repeat
        mesh.diffuse.wrapT = .repeat
        mesh.diffuse.mipFilter = .linear
        geometry.firstMaterial = mesh
        let meshNode = SCNNode(geometry: geometry)
        meshNode.renderingOrder = 10
        net.addChildNode(meshNode)

        tape.lightingModel = .lambert
        let tops = xs.map { space.point(x: $0, y: court.netYM, height: court.netTop(atX: $0) + 0.012) }
        for (a, b) in zip(tops, tops.dropFirst()) {
            net.addChildNode(Self.rod(from: a, to: b, radius: 0.022, material: tape))
        }
        post.lightingModel = .blinn
        for x in [left, right] {
            net.addChildNode(Self.rod(from: space.point(x: x, y: court.netYM, height: 0),
                                      to: space.point(x: x, y: court.netYM, height: court.netPostHeightM + 0.03),
                                      radius: 0.035, material: post))
        }
        return net
    }

    /// A cylinder from `a` to `b`.
    static func rod(from a: SCNVector3, to b: SCNVector3, radius: Double, material: SCNMaterial) -> SCNNode {
        let dx = b.x - a.x, dy = b.y - a.y, dz = b.z - a.z
        let length = (dx * dx + dy * dy + dz * dz).squareRoot()
        let cylinder = SCNCylinder(radius: CGFloat(radius), height: CGFloat(length))
        cylinder.radialSegmentCount = 12
        cylinder.firstMaterial = material
        let node = SCNNode(geometry: cylinder)
        node.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
        node.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0),
                                          to: simd_normalize(SIMD3<Float>(dx, dy, dz)))
        return node
    }

    /// One cell of the net's mesh, tiled: thin lines on clear.
    private static func meshImage(color: UIColor) -> UIImage {
        let size = CGSize(width: 32, height: 32)
        return UIGraphicsImageRenderer(size: size).image { context in
            color.withAlphaComponent(0.55).setFill()
            context.fill(CGRect(x: 0, y: 0, width: size.width, height: 2))
            context.fill(CGRect(x: 0, y: 0, width: 2, height: size.height))
            color.withAlphaComponent(0.08).setFill()
            context.fill(CGRect(x: 2, y: 2, width: size.width - 2, height: size.height - 2))
        }
    }
}

/// One player: a stylised figure of the player's height (body, head, a forehand arm and paddle)
/// over a ring at their feet in the team's colour, turning toward the ball when it's near.
@MainActor
final class ReplayFigure {
    let player: MatchReplay.Player
    let node = SCNNode()
    private let body = SCNMaterial()
    private let paddle = SCNMaterial()
    private let ring = SCNMaterial()
    private let flash = SCNMaterial()
    private let flashNode: SCNNode
    /// Smoothed facing, radians about SceneKit's y; nil until first placed.
    var facing: Float?

    init(player: MatchReplay.Player) {
        self.player = player
        let h = player.heightM
        body.lightingModel = .blinn
        body.specular.contents = UIColor(white: 1, alpha: 0.18)
        body.shininess = 0.35
        paddle.lightingModel = .blinn
        paddle.specular.contents = UIColor(white: 1, alpha: 0.3)
        ring.lightingModel = .constant
        ring.writesToDepthBuffer = false
        flash.lightingModel = .constant
        flash.writesToDepthBuffer = false
        // Body: feet to neck; the head above it.
        let torso = SCNCapsule(capRadius: 0.17, height: CGFloat(h - 0.3))
        torso.firstMaterial = body
        let torsoNode = SCNNode(geometry: torso)
        torsoNode.position.y = Float(h - 0.3) / 2
        let head = SCNSphere(radius: 0.115)
        head.segmentCount = 24
        head.firstMaterial = body
        let headNode = SCNNode(geometry: head)
        headNode.position.y = Float(h - 0.125)
        // The forehand: shoulder to a hand held out in front, the paddle face beyond it.
        let shoulder = SCNVector3(0.2, Float(h - 0.42), -0.02)
        let hand = SCNVector3(0.34, Float(h * 0.5), -0.3)
        let arm = ReplayCourtNode.rod(from: shoulder, to: hand, radius: 0.045, material: body)
        let face = SCNBox(width: 0.21, height: 0.3, length: 0.024, chamferRadius: 0.012)
        face.firstMaterial = paddle
        let faceNode = SCNNode(geometry: face)
        faceNode.position = SCNVector3(0.38, Float(h * 0.5) + 0.17, -0.36)
        faceNode.eulerAngles = SCNVector3(-0.25, 0.35, 0)
        let disc = SCNCylinder(radius: 0.36, height: 0.002)
        disc.radialSegmentCount = 48
        disc.firstMaterial = ring
        let ringNode = SCNNode(geometry: disc)
        ringNode.position.y = 0.008
        let band = SCNTube(innerRadius: 0.36, outerRadius: 0.43, height: 0.002)
        band.radialSegmentCount = 48
        band.firstMaterial = flash
        flashNode = SCNNode(geometry: band)
        flashNode.position.y = 0.01
        flashNode.opacity = 0
        for child in [ringNode, flashNode] { child.castsShadow = false }
        for child in [ringNode, flashNode, torsoNode, headNode, arm, faceNode] { node.addChildNode(child) }
    }

    func paint(_ palette: ReplayPalette) {
        let color = palette.team(player.side)
        body.diffuse.contents = color
        paddle.diffuse.contents = palette.paddle
        ring.diffuse.contents = color.withAlphaComponent(palette.dark ? 0.22 : 0.16)
        flash.diffuse.contents = color
    }

    /// A band around the player's feet that flashes and widens as it fades, after a hit:
    /// `strength` 1 at the hit, 0 once it's gone.
    func highlight(_ strength: Double) {
        let strength = min(1, max(0, strength))
        flashNode.opacity = CGFloat(strength * 0.9)
        flashNode.scale = SCNVector3(repeating: Float(1 + 0.45 * (1 - strength)))
    }
}

extension SCNVector3 {
    init(repeating value: Float) { self.init(value, value, value) }
}
