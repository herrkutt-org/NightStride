import NightStrideKit
import SwiftUI
import UIKit

/// Nocturne design tokens ("The Clinical Ledger"), converted from OKLCH to sRGB.
/// Views reference these tokens, never literal colours.
enum Theme {
    // MARK: Surfaces and text

    static let background = dynamic(
        dark: .oklch(0.13, 0.028, 261.7),
        light: .white)
    static let card = dynamic(
        dark: .oklch(0.21, 0.034, 264.7),
        light: .white)
    static let muted = dynamic(
        dark: .oklch(0.278, 0.033, 256.8),
        light: .oklch(0.967, 0.003, 264.5))
    static let foreground = dynamic(
        dark: .oklch(0.985, 0.002, 247.8),
        light: .oklch(0.13, 0.028, 261.7))
    /// The spec gives only the dark value; the light value is a darker slate
    /// (Tailwind gray-500) so the label keeps readable contrast on white.
    static let mutedForeground = dynamic(
        dark: .oklch(0.707, 0.022, 261.3),
        light: .oklch(0.551, 0.027, 264.4))
    static let border = dynamic(
        dark: UIColor(white: 1, alpha: 0.10),
        light: .oklch(0.928, 0.006, 264.5))
    static let primary = dynamic(
        dark: .oklch(0.928, 0.006, 264.5),
        light: .oklch(0.21, 0.034, 264.7))
    static let primaryForeground = dynamic(
        dark: .oklch(0.21, 0.034, 264.7),
        light: .oklch(0.985, 0.002, 247.8))

    // MARK: Outcomes

    static let success = dynamic(
        dark: .oklch(0.792, 0.209, 151.7),
        light: .oklch(0.47, 0.13, 149.2))
    static let warning = dynamic(
        dark: .oklch(0.828, 0.189, 84.4),
        light: .oklch(0.49, 0.117, 58.3))
    static let destructive = dynamic(
        dark: .oklch(0.704, 0.191, 22.2),
        light: .oklch(0.577, 0.245, 27.3))
    static let info = dynamic(
        dark: .oklch(0.707, 0.165, 254.6),
        light: .oklch(0.546, 0.245, 262.9))

    // MARK: Brand and data

    /// Wordmark and connect screen only.
    static let brand = fixed(.oklch(0.6, 0.118, 184.7))
    /// Heart-rate figures and sparklines only.
    static let heartRate = fixed(.oklch(0.6, 0.2, 25))
    /// Step figures and sparklines only.
    static let steps = fixed(.oklch(0.6, 0.15, 300))

    // MARK: Shapes

    static let cardRadius: CGFloat = 14
    static let controlRadius: CGFloat = 8
    static let badgeRadius: CGFloat = 8
    static let controlHeight: CGFloat = 44

    // MARK: Helpers

    private static func dynamic(dark: UIColor, light: UIColor) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    private static func fixed(_ color: UIColor) -> Color {
        Color(color)
    }
}

private extension UIColor {
    static func oklch(_ l: Double, _ c: Double, _ h: Double) -> UIColor {
        let rgb = OKLCH.toSRGB(l: l, c: c, h: h)
        return UIColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
    }
}

/// Cabin for UI text and Montserrat for eyebrow labels. Falls back to the
/// system font (same size and weight) when the bundled files are missing.
enum ThemeFont {
    static func cabin(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        custom("Cabin", size: size, weight: weight)
    }

    /// Small uppercase label. Apply `.textCase(.uppercase)` and
    /// `.tracking(0.14 * 12)` at the call site.
    static func eyebrow() -> Font {
        custom("Montserrat", size: 12, weight: .bold)
    }

    /// Scales with Dynamic Type in both branches. Bundled variable fonts report their
    /// default face as the first name for the family.
    private static func custom(_ name: String, size: CGFloat, weight: Font.Weight) -> Font {
        if let face = UIFont.fontNames(forFamilyName: name).first {
            return .custom(face, size: size, relativeTo: .body).weight(weight)
        }
        return .system(size: UIFontMetrics.default.scaledValue(for: size), weight: weight)
    }
}
