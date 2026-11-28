import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// sRGB components, each 0...1.
struct RGB: Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    /// WCAG relative luminance.
    var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG contrast ratio, 1...21.
    func contrast(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// The same hue and saturation at another lightness (HSL), 0...1.
    func withLightness(_ lightness: Double) -> RGB {
        let high = max(red, green, blue), low = min(red, green, blue)
        let current = (high + low) / 2
        let delta = high - low
        guard delta > 0.0001 else { return RGB(red: lightness, green: lightness, blue: lightness) }
        let saturation = delta / (1 - abs(2 * current - 1))
        var hue: Double
        if high == red {
            hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
        } else if high == green {
            hue = (blue - red) / delta + 2
        } else {
            hue = (red - green) / delta + 4
        }
        if hue < 0 { hue += 6 }
        let chroma = (1 - abs(2 * lightness - 1)) * saturation
        let x = chroma * (1 - abs(hue.truncatingRemainder(dividingBy: 2) - 1))
        let m = lightness - chroma / 2
        let (r, g, b): (Double, Double, Double)
        switch Int(hue) {
        case 0: (r, g, b) = (chroma, x, 0)
        case 1: (r, g, b) = (x, chroma, 0)
        case 2: (r, g, b) = (0, chroma, x)
        case 3: (r, g, b) = (0, x, chroma)
        case 4: (r, g, b) = (x, 0, chroma)
        default: (r, g, b) = (chroma, 0, x)
        }
        return RGB(red: r + m, green: g + m, blue: b + m)
    }

    var lightness: Double { (max(red, green, blue) + min(red, green, blue)) / 2 }
}

/// Keeps the theme colour readable on ShipKit's own screens, which follow the system appearance.
/// A fixed brand colour picked for a light screen (a dark green, a navy) would otherwise disappear
/// on a dark one, and a very pale one on a light one.
enum TintContrast {
    /// What the colour is used for.
    enum Role: Sendable {
        /// Text, icons and the tint of controls.
        case foreground
        /// A solid shape with white text on it.
        case fill
    }

    /// The row background of a grouped list, the surface most tinted elements sit on.
    static let darkSurface = RGB(red: 0.11, green: 0.11, blue: 0.118)
    static let lightSurface = RGB(red: 1, green: 1, blue: 1)

    /// `color` when it can be seen on the surface of that appearance, otherwise the same hue made
    /// lighter (dark appearance) or darker (light appearance) until it can.
    ///
    /// Every system colour passes untouched. On a light surface only colours paler than system
    /// yellow are changed, so ordinary accent colours keep their look.
    static func readable(_ color: RGB, dark: Bool, role: Role) -> RGB {
        let surface = dark ? darkSurface : lightSurface
        let (minimum, target): (Double, Double)
        switch (dark, role) {
        case (true, .foreground): (minimum, target) = (3, 4.5)
        // Lifted only far enough to stand out: white text on it stays above 4.5:1.
        case (true, .fill): (minimum, target) = (1.5, 3)
        case (false, _): (minimum, target) = (1.4, 4.5)
        }
        guard color.contrast(with: surface) < minimum else { return color }
        // Luminance grows with lightness for a fixed hue and saturation, so a binary search finds
        // the smallest change that reaches the target.
        var near = color.lightness
        var far: Double = dark ? 1 : 0
        for _ in 0..<24 {
            let middle = (near + far) / 2
            if color.withLightness(middle).contrast(with: surface) >= target { far = middle } else { near = middle }
        }
        return color.withLightness(far)
    }
}

@MainActor
enum ShipKitThemeTint {
    /// The theme colour for text, icons and control tint.
    static var color: Color { adapted(.foreground) }
    /// The theme colour for solid shapes with white text on them.
    static var fill: Color { adapted(.fill) }

    private static var cache: [TintContrast.Role: (source: Color, result: Color)] = [:]

    private static func adapted(_ role: TintContrast.Role) -> Color {
        let source = ShipKit.theme.primaryColor
        // The app's accent colour is left alone: it follows the tint of the surrounding views, and
        // an asset with a dark variant already adapts.
        guard ShipKit.theme.adjustsPrimaryColorForContrast, source != .accentColor else { return source }
        if let hit = cache[role], hit.source == source { return hit.result }
        let result = dynamicColor(source, role: role)
        cache[role] = (source, result)
        return result
    }

    #if canImport(UIKit)
    nonisolated static func dynamicColor(_ source: Color, role: TintContrast.Role) -> Color {
        let base = UIColor(source)
        return Color(uiColor: UIColor { traits in
            let resolved = base.resolvedColor(with: traits)
            guard let rgb = resolved.rgb else { return resolved }
            let fixed = TintContrast.readable(rgb, dark: traits.userInterfaceStyle == .dark, role: role)
            return fixed == rgb ? resolved : UIColor(red: fixed.red, green: fixed.green, blue: fixed.blue, alpha: resolved.cgColor.alpha)
        })
    }
    #elseif canImport(AppKit)
    nonisolated static func dynamicColor(_ source: Color, role: TintContrast.Role) -> Color {
        let base = NSColor(source)
        return Color(nsColor: NSColor(name: nil) { appearance in
            var resolved = base
            appearance.performAsCurrentDrawingAppearance { resolved = base.usingColorSpace(.sRGB) ?? base }
            guard let rgb = resolved.rgb else { return resolved }
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let fixed = TintContrast.readable(rgb, dark: dark, role: role)
            return fixed == rgb ? resolved : NSColor(srgbRed: fixed.red, green: fixed.green, blue: fixed.blue, alpha: resolved.alphaComponent)
        })
    }
    #endif
}

#if canImport(UIKit)
extension UIColor {
    /// sRGB components, clamped; nil for a colour that has none (a pattern).
    var rgb: RGB? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        let clamp = { (v: CGFloat) in Double(min(max(v, 0), 1)) }
        return RGB(red: clamp(r), green: clamp(g), blue: clamp(b))
    }
}
#elseif canImport(AppKit)
extension NSColor {
    /// sRGB components, clamped; nil for a colour that has none (a pattern).
    var rgb: RGB? {
        guard let c = usingColorSpace(.sRGB) else { return nil }
        let clamp = { (v: CGFloat) in Double(min(max(v, 0), 1)) }
        return RGB(red: clamp(c.redComponent), green: clamp(c.greenComponent), blue: clamp(c.blueComponent))
    }
}
#endif

extension View {
    /// Tints the controls of a ShipKit screen with the theme colour.
    @ViewBuilder
    func shipKitTint() -> some View {
        tint(ShipKitThemeTint.color)
    }
}
