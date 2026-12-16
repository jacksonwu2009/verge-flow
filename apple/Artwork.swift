// SPDX-License-Identifier: GPL-3.0-only
// Run from apple/ with 'swift Artwork.swift' to regenerate the original icon.
import CoreGraphics
import ImageIO
import Foundation
import UniformTypeIdentifiers

let space = CGColorSpaceCreateDeviceRGB()
let g = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// Use the same linear gradient with deterministic 8-bit rounding. The default
// Core Graphics dithering increases the size of the compiled catalog.
let pixels = g.data!.assumingMemoryBound(to: UInt8.self)
func components(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> [Double] {
    CGColor(red:r, green:g, blue:b, alpha:1).converted(to:space, intent:.defaultIntent, options:nil)!.components!.map { Double($0) }
}
let start = components(0.19, 0.24, 0.73), end = components(0.32, 0.47, 0.99)
for y in 0..<1024 {
    for x in 0..<1024 {
        let along = (Double(x) + 0.5 - 60) * 900 + (Double(y) + 0.5 - 84) * 860
        let fraction = min(1, max(0, along / (900 * 900 + 860 * 860)))
        let index = y * g.bytesPerRow + x * 4
        for channel in 0..<3 {
            let value = start[channel] + (end[channel] - start[channel]) * fraction
            pixels[index + channel] = UInt8((value * 255).rounded())
        }
        pixels[index + 3] = 255
    }
}
g.translateBy(x: 512,y: 512); g.scaleBy(x: 11.0,y: -11.0); g.translateBy(x: -54,y: -54)
g.setFillColor(CGColor(gray: 1, alpha: 1))
g.move(to: CGPoint(x: 22,y: 31)); g.addLine(to: CGPoint(x: 34,y: 31))
g.addQuadCurve(to: CGPoint(x: 43,y: 37), control: CGPoint(x: 40,y: 31))
g.addLine(to: CGPoint(x: 52,y: 55)); g.addLine(to: CGPoint(x: 44,y: 71)); g.closePath(); g.fillPath()
g.setFillColor(CGColor(red: 0.48, green: 1, blue: 0.88, alpha: 1))
g.move(to: CGPoint(x: 46,y: 78)); g.addLine(to: CGPoint(x: 66.5,y: 36))
g.addQuadCurve(to: CGPoint(x: 74.5,y: 31), control: CGPoint(x: 69,y: 31))
g.addLine(to: CGPoint(x: 86,y: 31)); g.addLine(to: CGPoint(x: 65.5,y: 73))
g.addQuadCurve(to: CGPoint(x: 57,y: 78), control: CGPoint(x: 63,y: 78))
g.closePath(); g.fillPath()
let dest = URL(fileURLWithPath: "Assets.xcassets/AppIcon.appiconset/Flow-1024.png")
let out = CGImageDestinationCreateWithURL(dest as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(out, g.makeImage()!, nil)
precondition(CGImageDestinationFinalize(out))
