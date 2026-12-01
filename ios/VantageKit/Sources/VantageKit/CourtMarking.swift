import Foundation

/// The rules for marking the court's four outer corners, shared by the iPhone's court marking and
/// its tests. The order is the desktop's: near-left, near-right, far-right, far-left, where "near"
/// is the end closest to the camera. These catch the mistakes a person makes while marking (two
/// marks on one spot, or the far corners swapped so the outline crosses itself) with the web's
/// wording; `CourtHomography` then checks the rest (inside the frame or just outside it, a big
/// enough area).
public enum CourtMarking {
    /// The corners in marking order, for instructions and the step indicator.
    public static let cornerNames = ["near-left", "near-right", "far-right", "far-left"]

    /// Marks closer than this, in source pixels, count as the same spot (the web's 10 px).
    public static let minimumSeparation = 10.0

    /// Why four marked corners can't be the court, or nil when they can. Fewer than four: nil.
    public static func issue(in corners: [PixelPoint]) -> String? {
        guard corners.count == 4 else { return nil }
        for i in 0..<4 {
            for j in (i + 1)..<4 where hypot(corners[i].x - corners[j].x, corners[i].y - corners[j].y) < minimumSeparation {
                return "Two corners sit on the same spot. Place each mark on a different outer corner."
            }
        }
        if segmentsCross(corners[0], corners[1], corners[2], corners[3])
            || segmentsCross(corners[1], corners[2], corners[3], corners[0]) {
            return "The outline crosses itself. Drag the corners so it traces the outer court: "
                + "1 near-left, 2 near-right, 3 far-right, 4 far-left."
        }
        return nil
    }

    /// Whether segment ab properly crosses segment cd (touching at an end doesn't count).
    static func segmentsCross(_ a: PixelPoint, _ b: PixelPoint, _ c: PixelPoint, _ d: PixelPoint) -> Bool {
        func cross(_ p: PixelPoint, _ q: PixelPoint, _ r: PixelPoint) -> Double {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        let d1 = cross(a, b, c), d2 = cross(a, b, d), d3 = cross(c, d, a), d4 = cross(c, d, b)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }
}
