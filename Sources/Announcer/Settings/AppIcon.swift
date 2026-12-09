import AppKit

/// The app icon, drawn in code: a graphite plate holding the overlay card itself, two lines of big type
/// and the countdown hairline, with the signal amber border it flashes. Self-contained so the build
/// script can compile it alone with scripts/icon/main.swift.
enum AppIcon {
    static func image(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            draw(in: rect)
            return true
        }
    }

    static func draw(in rect: CGRect) {
        let s = rect.width / 1024
        // macOS icon grid: the plate is 824 of 1024, centred, with a soft shadow.
        let plate = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
        let radius = 185 * s
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.35)
        shadow.shadowBlurRadius = 24 * s
        shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
        shadow.set()
        let platePath = NSBezierPath(roundedRect: plate, xRadius: radius, yRadius: radius)
        NSGradient(starting: NSColor(srgbRed: 0.20, green: 0.204, blue: 0.216, alpha: 1),
                   ending: NSColor(srgbRed: 0.13, green: 0.134, blue: 0.144, alpha: 1))?.draw(in: platePath, angle: 90)
        NSGraphicsContext.restoreGraphicsState()
        NSColor(white: 1, alpha: 0.08).setStroke()
        let rim = NSBezierPath(roundedRect: plate.insetBy(dx: 1.5 * s, dy: 1.5 * s), xRadius: radius - 1.5 * s, yRadius: radius - 1.5 * s)
        rim.lineWidth = 3 * s
        rim.stroke()

        // The card, with the amber border it flashes.
        let card = CGRect(x: 196 * s, y: 300 * s, width: 632 * s, height: 424 * s)
        let cardRadius = 64 * s
        let cardPath = NSBezierPath(roundedRect: card, xRadius: cardRadius, yRadius: cardRadius)
        NSColor(srgbRed: 0.094, green: 0.098, blue: 0.106, alpha: 1).setFill()
        cardPath.fill()
        NSColor(srgbRed: 1.0, green: 0.69, blue: 0.13, alpha: 1).setStroke()
        let border = NSBezierPath(roundedRect: card.insetBy(dx: 9 * s, dy: 9 * s), xRadius: cardRadius - 9 * s, yRadius: cardRadius - 9 * s)
        border.lineWidth = 18 * s
        border.stroke()

        // Two lines of big type, then the countdown.
        let ink = NSColor(srgbRed: 0.957, green: 0.957, blue: 0.945, alpha: 1)
        let x = card.minX + 76 * s
        ink.setFill()
        NSBezierPath(roundedRect: CGRect(x: x, y: card.minY + 92 * s, width: 440 * s, height: 64 * s), xRadius: 18 * s, yRadius: 18 * s).fill()
        NSBezierPath(roundedRect: CGRect(x: x, y: card.minY + 188 * s, width: 300 * s, height: 64 * s), xRadius: 18 * s, yRadius: 18 * s).fill()
        NSColor(white: 1, alpha: 0.14).setFill()
        let track = CGRect(x: x, y: card.maxY - 104 * s, width: card.width - 152 * s, height: 14 * s)
        NSBezierPath(roundedRect: track, xRadius: 7 * s, yRadius: 7 * s).fill()
        ink.withAlphaComponent(0.64).setFill()
        NSBezierPath(roundedRect: CGRect(x: x, y: track.minY, width: track.width * 0.62, height: track.height), xRadius: 7 * s, yRadius: 7 * s).fill()
    }
}
