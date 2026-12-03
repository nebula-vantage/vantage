import CoreGraphics

/// Maps the whole oriented frame, not a center crop, into an editor viewport. Pan is a fraction
/// of the available travel so it stays clamped when the phone rotates or the viewport shrinks.
public struct CourtFrameLayout {
    public let scale: CGFloat
    public let image: CGRect
    public let canvas: CGRect
    public let travel: CGSize
    private let pixels: CGSize
    private let margin: CGFloat

    public init(pixels: CGSize, viewport: CGSize, margin: CGFloat = 0, zoom: CGFloat = 1, pan: CGPoint = .zero) {
        self.pixels = pixels
        self.margin = margin
        let padded = CGSize(width: pixels.width + 2 * margin, height: pixels.height + 2 * margin)
        let fit = min(viewport.width / max(1, padded.width), viewport.height / max(1, padded.height))
        scale = max(0, fit * zoom)
        let size = CGSize(width: padded.width * scale, height: padded.height * scale)
        travel = CGSize(width: max(0, (size.width - viewport.width) / 2), height: max(0, (size.height - viewport.height) / 2))
        let origin = CGPoint(x: (viewport.width - size.width) / 2 + Self.clampPan(pan.x) * travel.width,
                             y: (viewport.height - size.height) / 2 + Self.clampPan(pan.y) * travel.height)
        canvas = CGRect(origin: origin, size: size)
        image = CGRect(x: origin.x + margin * scale, y: origin.y + margin * scale,
                       width: pixels.width * scale, height: pixels.height * scale)
    }

    public static func clampPan(_ value: CGFloat) -> CGFloat { min(max(value, -1), 1) }

    public func position(of point: PixelPoint) -> CGPoint {
        CGPoint(x: image.minX + point.x * scale, y: image.minY + point.y * scale)
    }

    /// Clamps drags to the legal source range. Initial touches should first hit the canvas.
    public func pixel(at point: CGPoint) -> PixelPoint {
        guard scale > 0 else { return PixelPoint(x: 0, y: 0) }
        return PixelPoint(x: min(max((point.x - image.minX) / scale, -margin), pixels.width + margin - 0.01),
                          y: min(max((point.y - image.minY) / scale, -margin), pixels.height + margin - 0.01))
    }
}
