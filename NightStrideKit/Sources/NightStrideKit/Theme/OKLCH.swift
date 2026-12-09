import Foundation

/// A non-linear sRGB colour, each channel in 0...1.
public struct SRGB: Equatable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }
}

/// OKLCH to sRGB conversion (Björn Ottosson's OKLab), used to turn Nocturne's
/// OKLCH design tokens into colours.
public enum OKLCH {
    public static func toSRGB(l: Double, c: Double, h: Double) -> SRGB {
        let a = c * cos(h * .pi / 180)
        let b = c * sin(h * .pi / 180)

        let l_ = l + 0.3963377774 * a + 0.2158037573 * b
        let m_ = l - 0.1055613458 * a - 0.0638541728 * b
        let s_ = l - 0.0894841775 * a - 1.2914855480 * b

        let lc = l_ * l_ * l_
        let mc = m_ * m_ * m_
        let sc = s_ * s_ * s_

        let rl = 4.0767416621 * lc - 3.3077115913 * mc + 0.2309699292 * sc
        let gl = -1.2684380046 * lc + 2.6097574011 * mc - 0.3413193965 * sc
        let bl = -0.0041960863 * lc - 0.7034186147 * mc + 1.7076147010 * sc

        return SRGB(r: encode(rl), g: encode(gl), b: encode(bl))
    }

    private static func encode(_ x: Double) -> Double {
        let v = x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
        return min(1, max(0, v))
    }
}
