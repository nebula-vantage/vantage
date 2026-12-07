import SwiftUI
import UIKit
import VantageKit

/// The replay's colours for one appearance, from the app's theme so the 3D court reads as the
/// court diagrams do: the court on its surround, white (light) or slate (dark) lines, the near team
/// in ink and the far team in the opponent blue, and the ball and its landing marks in the accent,
/// a mark filled when in and a ring when out, as Landing spots draws them.
struct ReplayPalette: Equatable {
    let background: UIColor
    let floor: UIColor
    let court: UIColor
    let kitchen: UIColor
    let line: UIColor
    let netMesh: UIColor
    let netTape: UIColor
    let post: UIColor
    let near: UIColor
    let far: UIColor
    let paddle: UIColor
    let ball: UIColor
    let markOutFill: UIColor
    let dark: Bool

    func team(_ side: MatchReplay.Player.Side) -> UIColor { side == .far ? far : near }

    init(_ scheme: ColorScheme) {
        let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        func resolve(_ color: Color) -> UIColor { UIColor(color).resolvedColor(with: traits) }
        dark = scheme == .dark
        background = resolve(Theme.Colors.surface)
        floor = resolve(Theme.Colors.courtSurround)
        // Lit from above, the light court needs a step down from the diagrams' surface for its
        // white lines to show; dark mode's slate lines already do.
        court = dark ? resolve(Theme.Colors.courtSurface)
            : Self.mix(resolve(Theme.Colors.courtSurface), resolve(Theme.Colors.courtSurround), 0.3)
        // The non-volley zone a step toward the surround, so the kitchen line reads at a glance.
        kitchen = Self.mix(court, resolve(Theme.Colors.courtSurround), dark ? 0.45 : 0.6)
        line = resolve(Theme.Colors.courtLine)
        netMesh = resolve(Theme.Colors.inkSecondary)
        netTape = dark ? resolve(Theme.Colors.ink) : resolve(Theme.Colors.surface)
        post = resolve(Theme.Colors.inkSecondary)
        near = resolve(Theme.Colors.ink)
        far = resolve(Theme.Colors.opponent)
        paddle = resolve(Theme.Colors.inkTertiary)
        ball = resolve(Theme.Colors.accent)
        markOutFill = resolve(Theme.Colors.surface)
    }

    /// `from` moved `amount` of the way to `to`, in sRGB.
    static func mix(_ from: UIColor, _ to: UIColor, _ amount: CGFloat) -> UIColor {
        var start: (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) = (0, 0, 0, 0)
        var end: (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) = (0, 0, 0, 0)
        from.getRed(&start.red, green: &start.green, blue: &start.blue, alpha: &start.alpha)
        to.getRed(&end.red, green: &end.green, blue: &end.blue, alpha: &end.alpha)
        func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * amount }
        return UIColor(red: between(start.red, end.red), green: between(start.green, end.green),
                       blue: between(start.blue, end.blue), alpha: between(start.alpha, end.alpha))
    }
}
