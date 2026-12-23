#!/usr/bin/env swift
// Draws the CCUsageWidget app icon and writes a full iconset + a 512px preview.
// Design language: Apple squircle canvas, system indigo→purple diagonal
// gradient with a soft top-left glass highlight, white capsule "usage bars"
// glyph (ascending cost/usage motif, matches the widget's stats identity).
import AppKit
import CoreGraphics
import Foundation

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
let previewPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "/tmp/ccusage-icon-preview.png"

let fm = FileManager.default
try? fm.removeItem(atPath: outDir)
try! fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

func drawIcon(size s: CGFloat, into ctx: CGContext) {
    // Squircle canvas (transparent corners), full-bleed like macOS app icons.
    let inset: CGFloat = s * 0.005
    let radius = s * 0.2237
    let squircle = CGPath(roundedRect: CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2),
                          cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // Diagonal gradient: deep indigo -> vivid purple (top-left to bottom-right).
    let gradColors = [color(0x4740D6), color(0x7A49EE), color(0x9E4BF0)] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: gradColors, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])

    // Soft glass highlight from the top-left corner.
    let hlColors = [color(0xFFFFFF, 0.14), color(0xFFFFFF, 0.0)] as CFArray
    let hl = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: hlColors, locations: [0, 1])!
    ctx.drawRadialGradient(hl, startCenter: CGPoint(x: s * 0.28, y: s * 0.82), startRadius: 0,
                           endCenter: CGPoint(x: s * 0.28, y: s * 0.82), endRadius: s * 0.80, options: [])

    // Glyph: three ascending white capsule bars (usage / cost trend).
    let bw = s * 0.155
    let gap = s * 0.08
    let heights: [CGFloat] = [0.28, 0.42, 0.58]
    let totalW = bw * 3 + gap * 2
    let x0 = (s - totalW) / 2
    let y0 = (s - 0.58 * s) / 2
    ctx.setFillColor(color(0xFFFFFF, 1.0))
    for (i, h) in heights.enumerated() {
        let rect = CGRect(x: x0 + CGFloat(i) * (bw + gap), y: y0, width: bw, height: s * h)
        let path = CGPath(roundedRect: rect, cornerWidth: bw / 2, cornerHeight: bw / 2, transform: nil)
        ctx.addPath(path)
        ctx.fillPath()
    }

    // Glassy inner rim: faint white stroke just inside the squircle edge.
    ctx.addPath(squircle)
    ctx.setStrokeColor(color(0xFFFFFF, 0.10))
    ctx.setLineWidth(s * 0.014)
    ctx.strokePath()
    ctx.restoreGState()
}

func pngData(_ s: Int) -> Data {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: 0,
                        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    drawIcon(size: CGFloat(s), into: ctx)
    let image = ctx.makeImage()!
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
}

let entries: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in entries {
    try! pngData(px).write(to: URL(fileURLWithPath: "\(outDir)/\(name).png"))
}
try! pngData(512).write(to: URL(fileURLWithPath: previewPath))
print("wrote \(outDir) + \(previewPath)")
