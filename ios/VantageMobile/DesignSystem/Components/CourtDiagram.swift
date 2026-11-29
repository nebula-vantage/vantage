import SwiftUI
import VantageKit

/// A top-down court drawn from its dimensions, near baseline at the bottom, with room around the
/// lines for marks that land out. `heat`, a density over the court, is drawn under the lines;
/// `overlay` gets a `CourtGeometry` to place marks by court position (landing dots).
struct CourtDiagram<Overlay: View>: View {
    let court: CourtDimensions
    var heat: CourtHeat? = nil
    /// Room drawn behind each baseline: more where people stand back there (Where players stood).
    var endMarginM = CourtGeometry.marginM
    @ViewBuilder var overlay: (CourtGeometry) -> Overlay

    var body: some View {
        GeometryReader { proxy in
            let geometry = CourtGeometry(court: court, size: proxy.size, endMarginM: endMarginM)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in Self.drawLines(geometry, heat: heat, in: &context) }
                overlay(geometry)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .aspectRatio(CourtGeometry.aspectRatio(of: court, endMarginM: endMarginM), contentMode: .fit)
        .background(Theme.Colors.courtSurround)
        .clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    private static func drawLines(_ geometry: CourtGeometry, heat: CourtHeat?, in context: inout GraphicsContext) {
        let court = geometry.court
        let line = Theme.Colors.courtLine
        let width = Theme.Size.courtLine
        context.fill(Path(geometry.courtRect), with: .color(Theme.Colors.courtSurface))
        if let heat {
            // Smoothly scaled up from its grid, so the density reads as a gradient, not cells.
            let topLeft = geometry.point(x: heat.area.minX, y: heat.area.maxY)
            let bottomRight = geometry.point(x: heat.area.maxX, y: heat.area.minY)
            context.draw(Image(decorative: heat.image, scale: 1).interpolation(.high),
                         in: CGRect(x: topLeft.x, y: topLeft.y,
                                    width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y))
        }
        context.stroke(Path(geometry.courtRect), with: .color(line), lineWidth: width)

        func segment(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, lineWidth: CGFloat) {
            var path = Path()
            path.move(to: geometry.point(x: x1, y: y1))
            path.addLine(to: geometry.point(x: x2, y: y2))
            context.stroke(path, with: .color(line), lineWidth: lineWidth)
        }
        let net = court.netPositionM
        let nearKitchen = net - court.kitchenDepthM
        let farKitchen = net + court.kitchenDepthM
        let centre = court.widthM / 2
        segment(0, nearKitchen, court.widthM, nearKitchen, lineWidth: width)
        segment(0, farKitchen, court.widthM, farKitchen, lineWidth: width)
        segment(centre, 0, centre, nearKitchen, lineWidth: width)
        segment(centre, farKitchen, centre, court.lengthM, lineWidth: width)
        // The net runs past the sidelines to the posts.
        let post = CourtGeometry.marginM / 3
        segment(-post, net, court.widthM + post, net, lineWidth: width * 2)
    }
}

extension CourtDiagram where Overlay == EmptyView {
    init(court: CourtDimensions, heat: CourtHeat? = nil, endMarginM: Double = CourtGeometry.marginM) {
        self.init(court: court, heat: heat, endMarginM: endMarginM) { _ in EmptyView() }
    }
}

/// A density over the court as a picture for `CourtDiagram`: one pixel a grid cell, in one hue
/// whose opacity rises with the density (a sequential ramp: more is stronger, in light and dark).
struct CourtHeat {
    let image: CGImage
    /// The court metres the picture covers, y from the near edge.
    let area: CGRect

    /// Nil when nobody was placed on the court.
    init?(grid: CourtPositions.Grid, color: (red: UInt8, green: UInt8, blue: UInt8) = Theme.Colors.accentRGB) {
        let density = grid.density()
        guard density.contains(where: { $0 > 0 }) else { return nil }
        var pixels = [UInt8](repeating: 0, count: grid.columns * grid.rows * 4)
        for row in 0..<grid.rows {
            // The picture's first row is the far edge.
            let imageRow = grid.rows - 1 - row
            for column in 0..<grid.columns {
                let value = density[row * grid.columns + column]
                // The curve lifts places stood in now and then so they're seen beside the busiest
                // spot; the faintest smoothing tails fade out rather than tinting the whole court.
                let fade = min(1, max(0, (value - 0.015) / 0.06))
                let alpha = min(1, pow(value, 0.6)) * 0.85 * fade * fade * (3 - 2 * fade)
                let index = (imageRow * grid.columns + column) * 4
                pixels[index] = UInt8((Double(color.red) * alpha).rounded())
                pixels[index + 1] = UInt8((Double(color.green) * alpha).rounded())
                pixels[index + 2] = UInt8((Double(color.blue) * alpha).rounded())
                pixels[index + 3] = UInt8((alpha * 255).rounded())
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: grid.columns, height: grid.rows, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: grid.columns * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        self.image = image
        area = CGRect(x: grid.originX, y: grid.originY,
                      width: Double(grid.columns) * grid.cellM, height: Double(grid.rows) * grid.cellM)
    }
}

/// Maps court positions in metres (origin near-left corner, y toward the far baseline) to points
/// in a `CourtDiagram`.
struct CourtGeometry {
    /// Room drawn around the lines, so marks that land out stay visible.
    static let marginM = 1.5

    let court: CourtDimensions
    let size: CGSize
    /// Room behind each baseline; `marginM` beside the sidelines.
    var endMarginM = marginM

    static func aspectRatio(of court: CourtDimensions, endMarginM: Double = marginM) -> CGFloat {
        CGFloat((court.widthM + 2 * marginM) / (court.lengthM + 2 * endMarginM))
    }

    private var scale: CGFloat { size.width / CGFloat(court.widthM + 2 * Self.marginM) }

    func point(_ position: CourtPoint) -> CGPoint { point(x: position.x, y: position.y) }

    func point(x: Double, y: Double) -> CGPoint {
        CGPoint(x: CGFloat(Self.marginM + x) * scale,
                y: CGFloat(endMarginM + court.lengthM - y) * scale)
    }

    var courtRect: CGRect {
        let farLeft = point(x: 0, y: court.lengthM)
        let nearRight = point(x: court.widthM, y: 0)
        return CGRect(x: farLeft.x, y: farLeft.y, width: nearRight.x - farLeft.x, height: nearRight.y - farLeft.y)
    }
}

#Preview {
    ScrollView {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            CourtDiagram(court: .pickleball)
            CourtDiagram(court: .pickleball) { geometry in
                ForEach(Array(GameStats.sample.inOutCalls.enumerated()), id: \.offset) { _, bounce in
                    Circle()
                        .fill(bounce.call == .inBounds ? Theme.Colors.accent : Theme.Colors.surface)
                        .stroke(Theme.Colors.accent, lineWidth: Theme.Size.markStroke)
                        .frame(width: Theme.Size.landingDot, height: Theme.Size.landingDot)
                        .position(geometry.point(bounce.court))
                }
            }
        }
        .padding(Theme.Spacing.l)
    }
    .background(Theme.Colors.background)
}
