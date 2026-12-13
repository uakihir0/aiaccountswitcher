// Generates the macOS app icon set from vector drawing code.
// Usage: swift scripts/generate-app-icon.swift [output.appiconset]
import AppKit
import CoreGraphics

let output = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "CodexProviderSwitcher/Resources/Assets.xcassets/AppIcon.appiconset"

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// Draws the icon in a 1024×1024 coordinate space (origin bottom-left).
func drawIcon(_ ctx: CGContext) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!

    // Body: Apple's macOS grid (824pt body, ~185pt corner radius) with a soft drop shadow.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    ctx.addPath(bodyPath)
    ctx.setFillColor(color(0x2A2F3A))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    let bg = CGGradient(colorsSpace: space, colors: [color(0x434A59), color(0x1F232B)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()

    // Hairline highlight along the edge.
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 2, dy: 2), cornerWidth: 183, cornerHeight: 183, transform: nil))
    ctx.setStrokeColor(color(0xFFFFFF, 0.10))
    ctx.setLineWidth(4)
    ctx.strokePath()
    ctx.restoreGState()

    // Toggle track: ChatGPT green → Bedrock amber, muted.
    let track = CGRect(x: 512 - 290, y: 512 - 140, width: 580, height: 280)
    let trackPath = CGPath(roundedRect: track, cornerWidth: 140, cornerHeight: 140, transform: nil)
    ctx.saveGState()
    ctx.addPath(trackPath)
    ctx.clip()
    let tg = CGGradient(colorsSpace: space, colors: [color(0x2F9E86), color(0xD9923A)] as CFArray, locations: [0.15, 0.85])!
    ctx.drawLinearGradient(tg, start: CGPoint(x: track.minX, y: 512), end: CGPoint(x: track.maxX, y: 512), options: [])
    // Inner shade for depth.
    let shade = CGGradient(colorsSpace: space, colors: [color(0x000000, 0.0), color(0x000000, 0.18)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(shade, start: CGPoint(x: 512, y: track.maxY), end: CGPoint(x: 512, y: track.minY), options: [])
    ctx.restoreGState()

    // Knob.
    let knobRadius: CGFloat = 112
    let knobCenter = CGPoint(x: track.maxX - 140, y: 512)
    let knob = CGRect(x: knobCenter.x - knobRadius, y: knobCenter.y - knobRadius, width: knobRadius * 2, height: knobRadius * 2)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.35))
    ctx.setFillColor(color(0xF7F7F5))
    ctx.fillEllipse(in: knob)
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addEllipse(in: knob)
    ctx.clip()
    let kg = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF), color(0xE4E4E0)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(kg, start: CGPoint(x: 512, y: knob.maxY), end: CGPoint(x: 512, y: knob.minY), options: [])
    ctx.restoreGState()

    // Hollow marker on the "off" side (the other provider).
    let marker = CGPoint(x: track.minX + 140, y: 512)
    ctx.setStrokeColor(color(0xFFFFFF, 0.85))
    ctx.setLineWidth(18)
    ctx.strokeEllipse(in: CGRect(x: marker.x - 46, y: marker.y - 46, width: 92, height: 92))
}

func render(pixels: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    drawIcon(ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let entries: [(points: Int, scale: Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]
let fm = FileManager.default
try fm.createDirectory(atPath: output, withIntermediateDirectories: true)
var images: [[String: String]] = []
for entry in entries {
    let pixels = entry.points * entry.scale
    let name = "icon_\(entry.points)x\(entry.points)\(entry.scale == 2 ? "@2x" : "").png"
    try render(pixels: pixels).write(to: URL(fileURLWithPath: output).appendingPathComponent(name))
    images.append(["idiom": "mac", "size": "\(entry.points)x\(entry.points)", "scale": "\(entry.scale)x", "filename": name])
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: URL(fileURLWithPath: output).appendingPathComponent("Contents.json"))

let catalog = URL(fileURLWithPath: output).deletingLastPathComponent().appendingPathComponent("Contents.json")
if !fm.fileExists(atPath: catalog.path) {
    try #"{ "info" : { "author" : "xcode", "version" : 1 } }"#.write(to: catalog, atomically: true, encoding: .utf8)
}
print("→ \(output)")
