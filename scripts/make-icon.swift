#!/usr/bin/env swift
// Renders Scanbox's app icon and writes every size into AppIcon.appiconset.
// Usage: swift scripts/make-icon.swift Scanbox/Resources/Assets.xcassets/AppIcon.appiconset
import AppKit

let outputDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func render(size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: s / 1024, y: s / 1024)

    // Apple icon grid: 824pt body centered in 1024 canvas.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let path = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // Drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(path)
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Background gradient
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let colors = [NSColor(red: 0.05, green: 0.10, blue: 0.24, alpha: 1).cgColor,
                  NSColor(red: 0.06, green: 0.27, blue: 0.62, alpha: 1).cgColor] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 200, y: 100), end: CGPoint(x: 824, y: 924), options: [])

    // Radar rings around a center slightly below middle
    let center = CGPoint(x: 512, y: 470)
    ctx.setLineWidth(14)
    for (i, radius) in [130.0, 235.0, 340.0].enumerated() {
        ctx.setStrokeColor(NSColor(red: 0.45, green: 0.85, blue: 1, alpha: 0.42 - Double(i) * 0.1).cgColor)
        ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        ctx.strokePath()
    }

    // Sweep wedge
    let sweep = CGMutablePath()
    sweep.move(to: center)
    sweep.addArc(center: center, radius: 360, startAngle: .pi * 0.18, endAngle: .pi * 0.52, clockwise: false)
    sweep.closeSubpath()
    ctx.saveGState()
    ctx.addPath(sweep)
    ctx.clip()
    let sweepColors = [NSColor(red: 0.35, green: 0.92, blue: 1, alpha: 0.55).cgColor,
                       NSColor(red: 0.35, green: 0.92, blue: 1, alpha: 0.0).cgColor] as CFArray
    let sweepGradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sweepColors, locations: [0, 1])!
    ctx.drawRadialGradient(sweepGradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: 360, options: [])
    ctx.restoreGState()

    // Discovered devices (glowing dots)
    func dot(_ p: CGPoint, _ r: CGFloat, _ color: NSColor) {
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: r * 2.2, color: color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        ctx.restoreGState()
    }
    let cyan = NSColor(red: 0.40, green: 0.95, blue: 1, alpha: 1)
    let green = NSColor(red: 0.35, green: 0.98, blue: 0.60, alpha: 1)
    dot(CGPoint(x: 640, y: 690), 30, cyan)
    dot(CGPoint(x: 330, y: 610), 24, green)
    dot(CGPoint(x: 735, y: 360), 22, cyan)
    dot(CGPoint(x: 410, y: 250), 18, green)

    // Center node
    dot(center, 46, .white)
    ctx.setFillColor(NSColor(red: 0.10, green: 0.45, blue: 1, alpha: 1).cgColor)
    ctx.fillEllipse(in: CGRect(x: center.x - 22, y: center.y - 22, width: 44, height: 44))

    // Top gloss
    let gloss = [NSColor.white.withAlphaComponent(0.16).cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray
    let glossGradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: gloss, locations: [0, 1])!
    ctx.drawLinearGradient(glossGradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 600), options: [])
    ctx.restoreGState()

    // Hairline border
    ctx.addPath(path)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.12).cgColor)
    ctx.setLineWidth(4)
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = base * scale
        let name = "icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
        try! render(size: pixels).write(to: outputDir.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(base)x\(base)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try! json.write(to: outputDir.appendingPathComponent("Contents.json"))
print("Icon written to \(outputDir.path)")
