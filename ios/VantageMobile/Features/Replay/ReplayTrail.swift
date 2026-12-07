import SceneKit
import UIKit
import VantageKit

/// The ball's trail: a thin tube along its last moments of flight, narrowing and fading with age as
/// replay.js's trail does, fainter where the flight was estimated rather than fitted. Round, it
/// looks the same from any angle, so it needn't change while the camera turns.
enum ReplayTrail {
    /// Sides of the tube.
    private static let sides = 6

    static func geometry(runs: [[ReplayTimeline.TrailPoint]], space: CourtSpace, color: UIColor, length: Double,
                         material: SCNMaterial) -> SCNGeometry? {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        var vertices: [SCNVector3] = []
        var colors: [SIMD4<Float>] = []
        var indices: [Int32] = []
        for run in runs where run.count > 1 {
            let points = run.map { point -> SIMD3<Float> in
                let p = space.point(point.position)
                return SIMD3(p.x, p.y, p.z)
            }
            let base = Int32(vertices.count)
            for (i, p) in points.enumerated() {
                let along = points[min(points.count - 1, i + 1)] - points[max(0, i - 1)]
                let tangent = simd_length(along) > 1e-6 ? simd_normalize(along) : SIMD3<Float>(0, 0, 1)
                // Any direction across the path: up, unless the ball is going straight up or down.
                let reference: SIMD3<Float> = abs(tangent.y) > 0.95 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
                let across = simd_normalize(simd_cross(tangent, reference))
                let other = simd_cross(tangent, across)
                let fresh = Float(max(0, 1 - run[i].age / length))
                let radius = 0.009 + 0.02 * fresh
                for side in 0..<sides {
                    let angle = Float(side) / Float(sides) * 2 * .pi
                    vertices.append(SCNVector3(p + (across * cos(angle) + other * sin(angle)) * radius))
                }
                let opacity = pow(fresh, 1.3) * (run[i].estimated ? 0.45 : 0.9)
                colors += Array(repeating: SIMD4<Float>(Float(red), Float(green), Float(blue), opacity), count: sides)
            }
            for i in 0..<Int32(points.count - 1) {
                for side in 0..<Int32(sides) {
                    let next = (side + 1) % Int32(sides)
                    let a = base + i * Int32(sides), b = a + Int32(sides)
                    indices += [a + side, b + side, a + next, a + next, b + side, b + next]
                }
            }
        }
        guard !indices.isEmpty else { return nil }
        let stride = MemoryLayout<SIMD4<Float>>.stride
        let colorSource = colors.withUnsafeBufferPointer { buffer in
            SCNGeometrySource(data: Data(buffer: buffer), semantic: .color, vectorCount: colors.count,
                              usesFloatComponents: true, componentsPerVector: 4,
                              bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0, dataStride: stride)
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), colorSource],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        geometry.firstMaterial = material
        return geometry
    }
}
