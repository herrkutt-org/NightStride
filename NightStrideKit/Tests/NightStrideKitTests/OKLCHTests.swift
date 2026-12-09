import Testing
@testable import NightStrideKit

private func expectClose(_ c: SRGB, hex: UInt32) {
    let want = [Double((hex >> 16) & 0xFF), Double((hex >> 8) & 0xFF), Double(hex & 0xFF)]
    let got = [c.r, c.g, c.b].map { $0 * 255 }
    for (g, w) in zip(got, want) {
        #expect(abs(g - w) <= 1, "channel \(g) vs \(w)")
    }
}

@Test func knownTailwindValues() {
    expectClose(OKLCH.toSRGB(l: 0.13, c: 0.028, h: 261.692), hex: 0x030712)
    expectClose(OKLCH.toSRGB(l: 0.6, c: 0.118, h: 184.704), hex: 0x009689)
}

@Test func clampsOutOfGamutAndExtremes() {
    let white = OKLCH.toSRGB(l: 1, c: 0, h: 0)
    #expect(abs(white.r - 1) < 0.001 && abs(white.g - 1) < 0.001 && abs(white.b - 1) < 0.001)
    let black = OKLCH.toSRGB(l: 0, c: 0, h: 0)
    #expect(black == SRGB(r: 0, g: 0, b: 0))
    let vivid = OKLCH.toSRGB(l: 0.7, c: 0.4, h: 150)
    for v in [vivid.r, vivid.g, vivid.b] { #expect(v >= 0 && v <= 1) }
}
