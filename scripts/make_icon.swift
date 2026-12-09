// Generates the NightStride app icon: a 1024x1024 RGB PNG (no alpha channel).
// Usage: swift scripts/make_icon.swift <output.png>
//
// Colours are hard-coded sRGB, converted from Nocturne's OKLCH tokens with the
// same maths as NightStrideKit's OKLCH.toSRGB:
//   background  oklch(0.13 0.028 261.7) -> (0.0116, 0.0276, 0.0719)
//   brand       oklch(0.6  0.118 184.7) -> (0.0,    0.5893, 0.5373)

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make_icon.swift <output.png>\n".utf8))
    exit(2)
}
let outURL = URL(fileURLWithPath: CommandLine.arguments[1])

let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
else { fatalError("could not create context") }

ctx.setFillColor(CGColor(colorSpace: space, components: [0.0116, 0.0276, 0.0719, 1])!)
ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

// Stride/pulse polyline: flat lead-in, a spike (heartbeat), then a stepping tail.
let brand = CGColor(colorSpace: space, components: [0.0, 0.5893, 0.5373, 1])!
let points: [(Double, Double)] = [
    (130, 512), (320, 512), (392, 650), (472, 300), (560, 740),
    (632, 460), (700, 512), (780, 512), (780, 600), (894, 600),
]
ctx.setStrokeColor(brand)
ctx.setLineWidth(56)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.beginPath()
ctx.move(to: CGPoint(x: points[0].0, y: points[0].1))
for p in points.dropFirst() { ctx.addLine(to: CGPoint(x: p.0, y: p.1)) }
ctx.strokePath()

guard let image = ctx.makeImage(),
    let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil)
else { fatalError("could not create image destination") }
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else { fatalError("could not write PNG") }
