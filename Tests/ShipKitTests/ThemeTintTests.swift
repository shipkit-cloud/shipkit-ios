import SwiftUI
import XCTest
@testable import ShipKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

final class ThemeTintTests: XCTestCase {
    private func rgb(_ hex: UInt32) -> RGB {
        RGB(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    private let darkGreen: UInt32 = 0x0E2B23
    // System colours as shipped on iOS, light and dark.
    private let systemLight: [UInt32] = [0x007AFF, 0x34C759, 0x5856D6, 0xFF9500, 0xFF2D55, 0xAF52DE, 0xFF3B30, 0x30B0C7, 0xFFCC00, 0x00C7BE, 0x32ADE6]
    private let systemDark: [UInt32] = [0x0A84FF, 0x30D158, 0x5E5CE6, 0xFF9F0A, 0xFF375F, 0xBF5AF2, 0xFF453A, 0x40C8E0, 0xFFD60A, 0x63E6E2, 0x64D2FF]

    func testContrastMath() {
        XCTAssertEqual(rgb(0x000000).contrast(with: rgb(0xFFFFFF)), 21, accuracy: 0.01)
        XCTAssertEqual(rgb(0x777777).contrast(with: rgb(0xFFFFFF)), 4.48, accuracy: 0.01)
        XCTAssertEqual(rgb(0x123456).contrast(with: rgb(0x123456)), 1, accuracy: 0.0001)
    }

    func testLightnessKeepsTheHue() {
        let base = rgb(darkGreen)
        XCTAssertEqual(base.withLightness(base.lightness).red, base.red, accuracy: 0.001)
        XCTAssertEqual(base.withLightness(base.lightness).green, base.green, accuracy: 0.001)
        XCTAssertEqual(base.withLightness(base.lightness).blue, base.blue, accuracy: 0.001)
        let lighter = base.withLightness(0.5)
        XCTAssertGreaterThan(lighter.green, lighter.blue, "still a green")
        XCTAssertGreaterThan(lighter.blue, lighter.red)
        XCTAssertEqual(rgb(0x404040).withLightness(0.8), RGB(red: 0.8, green: 0.8, blue: 0.8), "grey stays grey")
    }

    func testDarkBrandColourIsLiftedInDarkModeOnly() {
        let base = rgb(darkGreen)
        XCTAssertEqual(TintContrast.readable(base, dark: false, role: .foreground), base, "fine on a light screen")
        XCTAssertEqual(TintContrast.readable(base, dark: false, role: .fill), base)

        let text = TintContrast.readable(base, dark: true, role: .foreground)
        XCTAssertNotEqual(text, base)
        XCTAssertGreaterThanOrEqual(text.contrast(with: TintContrast.darkSurface), 4.5)
        XCTAssertLessThan(text.contrast(with: TintContrast.darkSurface), 4.7, "no lighter than needed")
        XCTAssertGreaterThan(text.green, text.red, "still a green")

        let fill = TintContrast.readable(base, dark: true, role: .fill)
        XCTAssertGreaterThanOrEqual(fill.contrast(with: TintContrast.darkSurface), 3)
        XCTAssertGreaterThanOrEqual(fill.contrast(with: rgb(0xFFFFFF)), 4.5, "white text on the fill stays readable")
    }

    func testPaleColourIsDarkenedInLightModeOnly() {
        let pale = rgb(0xF3EDE0)
        XCTAssertEqual(TintContrast.readable(pale, dark: true, role: .foreground), pale)
        let text = TintContrast.readable(pale, dark: false, role: .foreground)
        XCTAssertGreaterThanOrEqual(text.contrast(with: TintContrast.lightSurface), 4.5)
    }

    func testSystemColoursAreNeverChanged() {
        for hex in systemLight {
            XCTAssertEqual(TintContrast.readable(rgb(hex), dark: false, role: .foreground), rgb(hex), String(hex, radix: 16))
            XCTAssertEqual(TintContrast.readable(rgb(hex), dark: false, role: .fill), rgb(hex), String(hex, radix: 16))
        }
        for hex in systemDark {
            XCTAssertEqual(TintContrast.readable(rgb(hex), dark: true, role: .foreground), rgb(hex), String(hex, radix: 16))
            XCTAssertEqual(TintContrast.readable(rgb(hex), dark: true, role: .fill), rgb(hex), String(hex, radix: 16))
        }
    }

    /// The colour views get, resolved for one appearance.
    private func resolved(_ color: Color, dark: Bool) -> RGB? {
        #if canImport(UIKit)
        return UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light)).rgb
        #else
        var out: RGB?
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance { out = NSColor(color).rgb }
        return out
        #endif
    }

    @MainActor
    func testThemeTintFollowsTheAppearance() throws {
        let saved = ShipKit.theme
        defer { ShipKit.theme = saved }
        let brand = Color(.sRGB, red: 14 / 255, green: 43 / 255, blue: 35 / 255, opacity: 1)
        ShipKit.theme.primaryColor = brand

        let light = try XCTUnwrap(resolved(ShipKitThemeTint.color, dark: false))
        XCTAssertEqual(light.red, 14 / 255, accuracy: 0.01)
        XCTAssertEqual(light.green, 43 / 255, accuracy: 0.01)
        let dark = try XCTUnwrap(resolved(ShipKitThemeTint.color, dark: true))
        XCTAssertGreaterThanOrEqual(dark.contrast(with: TintContrast.darkSurface), 4.4)
        let fill = try XCTUnwrap(resolved(ShipKitThemeTint.fill, dark: true))
        XCTAssertLessThan(fill.luminance, dark.luminance, "a fill is lifted less than text")

        ShipKit.theme.adjustsPrimaryColorForContrast = false
        XCTAssertEqual(ShipKitThemeTint.color, brand, "opted out: exactly as given")
        ShipKit.theme.adjustsPrimaryColorForContrast = true
        ShipKit.theme.primaryColor = .accentColor
        XCTAssertEqual(ShipKitThemeTint.color, .accentColor, "the app's accent colour is left alone")
    }
}
