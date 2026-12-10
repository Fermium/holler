import AppKit

/// The app icon, drawn in code: the graphite plate with a white megaphone like the menu bar's.
/// Self-contained so the build script can compile it alone with scripts/icon/main.swift.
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

        // A megaphone like the menu bar's, drawn here rather than taken from SF Symbols, whose licence keeps
        // them out of app icons. White on graphite; no amber, which means "look now" and lives on the overlay.
        NSColor(srgbRed: 0.957, green: 0.957, blue: 0.945, alpha: 1).setFill()
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
        // Mouthpiece.
        NSBezierPath(roundedRect: CGRect(x: 250 * s, y: 404 * s, width: 142 * s, height: 200 * s), xRadius: 44 * s, yRadius: 44 * s).fill()
        // Horn, flaring to the right with slightly bowed sides.
        let horn = NSBezierPath()
        horn.move(to: p(414, 404))
        horn.curve(to: p(652, 300), controlPoint1: p(510, 396), controlPoint2: p(590, 350))
        horn.line(to: p(652, 708))
        horn.curve(to: p(414, 604), controlPoint1: p(590, 658), controlPoint2: p(510, 612))
        horn.close()
        horn.fill()
        // Rim.
        NSBezierPath(roundedRect: CGRect(x: 676 * s, y: 262 * s, width: 72 * s, height: 484 * s), xRadius: 36 * s, yRadius: 36 * s).fill()
        // Grip, angled down and back.
        let grip = NSBezierPath()
        grip.move(to: p(338, 616))
        grip.line(to: p(458, 640))
        grip.line(to: p(470, 712))
        grip.curve(to: p(410, 760), controlPoint1: p(474, 746), controlPoint2: p(444, 768))
        grip.curve(to: p(372, 732), controlPoint1: p(392, 756), controlPoint2: p(380, 748))
        grip.close()
        grip.lineJoinStyle = .round
        grip.fill()
    }
}
