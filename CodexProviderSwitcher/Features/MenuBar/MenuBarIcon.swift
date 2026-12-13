import AppKit

/// Hand-drawn template icon for the menu bar: a toggle switch whose knob
/// position shows the active provider.
///
/// - ChatGPT: knob on the left (solid)
/// - Bedrock Runtime: knob on the right (solid)
/// - Bedrock Mantle: knob on the right (ring)
/// - Switching: knob in the middle
/// - Unknown provider: knob in the middle (ring)
/// - Problem: exclamation mark instead of the knob
/// - Restart pending: small badge at the top right
enum MenuBarIcon {
    enum Kind: Hashable {
        case chatGPT, bedrockRuntime, bedrockMantle, switching, unknown, problem
    }

    static let size = NSSize(width: 22, height: 16)

    @MainActor private static var cache: [String: NSImage] = [:]

    @MainActor
    static func image(_ kind: Kind, badge: Bool = false) -> NSImage {
        let key = "\(kind)-\(badge)"
        if let cached = cache[key] { return cached }
        let image = NSImage(size: size, flipped: true) { _ in
            draw(kind, badge: badge)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = description(kind)
        cache[key] = image
        return image
    }

    static func description(_ kind: Kind) -> String {
        switch kind {
        case .chatGPT: return "Codex provider: ChatGPT"
        case .bedrockRuntime: return "Codex provider: Bedrock Runtime"
        case .bedrockMantle: return "Codex provider: Bedrock Mantle"
        case .switching: return "Switching Codex provider"
        case .unknown: return "Codex provider: unknown"
        case .problem: return "Codex provider: needs attention"
        }
    }

    // Geometry (points, flipped: origin top-left).
    private static let track = NSRect(x: 1.75, y: 3.25, width: 18.5, height: 9.5)
    private static var radius: CGFloat { track.height / 2 }
    private static let knobRadius: CGFloat = 2.5

    private static func draw(_ kind: Kind, badge: Bool) {
        NSColor.black.setStroke()
        NSColor.black.setFill()

        let trackPath = NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius)
        trackPath.lineWidth = 1.5
        trackPath.stroke()

        let left = track.minX + radius
        let right = track.maxX - radius
        let mid = track.midX
        let y = track.midY

        switch kind {
        case .chatGPT:
            knob(at: NSPoint(x: left, y: y), solid: true)
        case .bedrockRuntime:
            knob(at: NSPoint(x: right, y: y), solid: true)
        case .bedrockMantle:
            knob(at: NSPoint(x: right, y: y), solid: false)
        case .switching:
            knob(at: NSPoint(x: mid, y: y), solid: true)
        case .unknown:
            knob(at: NSPoint(x: mid, y: y), solid: false)
        case .problem:
            let bar = NSBezierPath(roundedRect: NSRect(x: mid - 0.8, y: track.minY + 2.0, width: 1.6, height: 3.6), xRadius: 0.8, yRadius: 0.8)
            bar.fill()
            NSBezierPath(ovalIn: NSRect(x: mid - 0.9, y: track.maxY - 3.6, width: 1.8, height: 1.8)).fill()
        }

        if badge {
            let center = NSPoint(x: track.maxX - 1.5, y: track.minY + 0.6)
            // Cut a gap around the badge so it reads clearly against the track.
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: NSRect(x: center.x - 3.3, y: center.y - 3.3, width: 6.6, height: 6.6)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSBezierPath(ovalIn: NSRect(x: center.x - 2.2, y: center.y - 2.2, width: 4.4, height: 4.4)).fill()
        }
    }

    private static func knob(at center: NSPoint, solid: Bool) {
        if solid {
            NSBezierPath(ovalIn: NSRect(x: center.x - knobRadius, y: center.y - knobRadius, width: knobRadius * 2, height: knobRadius * 2)).fill()
        } else {
            let r = knobRadius - 0.5
            let ring = NSBezierPath(ovalIn: NSRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            ring.lineWidth = 1.1
            ring.stroke()
        }
    }
}
