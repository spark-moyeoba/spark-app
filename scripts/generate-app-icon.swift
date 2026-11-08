// Run from the repository root: swift scripts/generate-app-icon.swift
import CoreGraphics
import ImageIO
import Foundation
import UniformTypeIdentifiers

let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.setFillColor(CGColor(red: 0.10, green: 0.31, blue: 0.67, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
func person(_ x: CGFloat, _ y: CGFloat, _ scale: CGFloat, _ alpha: CGFloat) {
  context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: alpha))
  context.fillEllipse(in: CGRect(x: x - 65 * scale, y: y + 100 * scale, width: 130 * scale, height: 130 * scale))
  context.addPath(CGPath(roundedRect: CGRect(x: x - 105 * scale, y: y - 120 * scale, width: 210 * scale, height: 195 * scale),
    cornerWidth: 75 * scale, cornerHeight: 75 * scale, transform: nil))
  context.fillPath()
}
person(280, 450, 1, 0.8); person(744, 450, 1, 0.8); person(512, 430, 1.3, 1)
let destination = URL(fileURLWithPath: "Moyeoba/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let writer = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(writer, context.makeImage()!, nil)
precondition(CGImageDestinationFinalize(writer))
