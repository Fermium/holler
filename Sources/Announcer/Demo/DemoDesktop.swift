import AppKit
import SwiftUI

/// The mock Mac behind the demo clips: the wallpaper, menu bar and windows from the State of the Notch renderer,
/// plus a terminal where an agent works and a small music player. Nothing here is a real app or a real screen.
@MainActor
enum DemoDesktop {
    static let terminalRect = CGRect(x: 120, y: 112, width: 700, height: 420)
    static let playerRect = CGRect(x: 850, y: 540, width: 360, height: 136)

    /// A soft abstract wallpaper in blues with a warm glow, drawn for the part of the screen a camera shows.
    static func wallpaper(screen: CGSize, camera: CGRect, output: CGSize) -> CGImage? {
        let w = Int(output.width), h = Int(output.height)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
        }
        // Screen points (origin bottom left, as CG draws) into the camera's pixels.
        let s = output.width / camera.width
        ctx.scaleBy(x: s, y: s)
        ctx.translateBy(x: -camera.minX, y: -(screen.height - camera.maxY))
        let W = screen.width, H = screen.height
        let base = CGGradient(colorsSpace: space, colors: [c(0x6F8FC9), c(0x4A5FA6), c(0x262B63)] as CFArray, locations: [0, 0.5, 1])!
        ctx.drawLinearGradient(base, start: CGPoint(x: 0, y: H), end: CGPoint(x: 0, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        for (x, y, r, colour, alpha) in [(0.82, 0.12, 0.75, UInt32(0xF4A981), 0.75), (0.1, 0.22, 0.6, 0x45B6C4, 0.55),
                                          (0.5, 0.62, 0.55, 0x9A7BE0, 0.35), (0.25, 0.95, 0.5, 0x8FB2E8, 0.35)] {
            let g = CGGradient(colorsSpace: space, colors: [c(colour, alpha), c(colour, 0)] as CFArray, locations: [0, 1])!
            let centre = CGPoint(x: W * x, y: H * y)
            ctx.drawRadialGradient(g, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: W * r, options: [])
        }
        return ctx.makeImage()
    }

    /// A macOS 26 menu bar: transparent, white type, the front app's menus on the left and status items on the right,
    /// the app's megaphone among them, filled while a message plays.
    struct MenuBar: View {
        var busy = false
        var body: some View {
            HStack(spacing: 0) {
                Image(systemName: "apple.logo").font(.system(size: 15, weight: .medium)).padding(.leading, 22).padding(.trailing, 20)
                Text("Terminal").font(.system(size: 13, weight: .bold)).padding(.trailing, 20)
                ForEach(["Shell", "Edit", "View", "Window", "Help"], id: \.self) { Text($0).font(.system(size: 13)).padding(.trailing, 19) }
                Spacer()
                HStack(spacing: 19) {
                    Image(systemName: busy ? "megaphone.fill" : "megaphone").font(.system(size: 13.5, weight: .medium))
                    Image(systemName: "battery.75percent").font(.system(size: 15))
                    Image(systemName: "wifi").font(.system(size: 13.5, weight: .medium))
                    Image(systemName: "magnifyingglass").font(.system(size: 13.5, weight: .medium))
                    Image(systemName: "switch.2").font(.system(size: 13.5, weight: .medium))
                    Text("Thu 10 Dec  9:41").font(.system(size: 13))
                }
                .padding(.trailing, 18)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.25), radius: 2, y: 0.5)
        }
    }

    /// A terminal where an agent works: plain log lines, nothing branded.
    struct Terminal: View {
        var title: String
        var lines: [Line]
        var size: CGSize

        struct Line {
            var text: String
            var tone: Tone = .plain
            enum Tone { case plain, dim, good, bad, prompt }
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    HStack(spacing: 8) {
                        Circle().fill(Color(red: 1, green: 0.37, blue: 0.34))
                        Circle().fill(Color(red: 1, green: 0.74, blue: 0.18))
                        Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25))
                        Spacer()
                    }
                    .frame(height: 12)
                    Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white.opacity(0.62))
                }
                .padding(.horizontal, 16)
                .frame(height: 38)
                .background(Color(white: 0.16))
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line.text)
                            .font(.system(size: 13.5, weight: line.tone == .prompt ? .semibold : .regular, design: .monospaced))
                            .foregroundStyle(colour(line.tone))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(white: 0.09))
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
        }

        private func colour(_ tone: Line.Tone) -> Color {
            switch tone {
            case .plain: Color(white: 0.86)
            case .dim: Color(white: 0.55)
            case .good: Color(red: 0.45, green: 0.82, blue: 0.52)
            case .bad: Color(red: 1, green: 0.47, blue: 0.42)
            case .prompt: Color(red: 0.55, green: 0.72, blue: 1)
            }
        }
    }

    /// A small music player window: artwork, the track, a progress bar and the transport. Not any real player.
    struct Player: View {
        var playing: Bool
        /// Seconds into the track.
        var position: Double
        /// The clip's clock, for the level bars.
        var time: Double
        var size: CGSize
        static let length = 223.0

        var body: some View {
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.98, green: 0.62, blue: 0.42), Color(red: 0.56, green: 0.28, blue: 0.62),
                                                  Color(red: 0.2, green: 0.2, blue: 0.48)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1.5).frame(width: 54, height: 54).offset(x: 14, y: -10))
                    .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Late Bloom").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
                            Text("Orchard Hum").font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                        levels
                    }
                    Spacer(minLength: 8)
                    progress
                    Spacer(minLength: 8)
                    HStack(spacing: 30) {
                        Image(systemName: "backward.fill").font(.system(size: 15))
                        Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 22)).frame(width: 24)
                        Image(systemName: "forward.fill").font(.system(size: 15))
                    }
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(maxWidth: .infinity)
                }
                .padding(.vertical, 2)
            }
            .padding(20)
            .frame(width: size.width, height: size.height)
            .background(Color(white: 0.13))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
        }

        /// Four bars that move while it plays and rest when it doesn't.
        private var levels: some View {
            HStack(alignment: .bottom, spacing: 2.5) {
                ForEach(0..<4, id: \.self) { i in
                    let phase = time * [7.1, 9.3, 6.2, 8.4][i] + Double(i) * 1.7
                    let h = playing ? 4 + 10 * (0.5 + 0.5 * sin(phase)) * (0.6 + 0.4 * sin(phase * 0.37 + 1)) : 3
                    Capsule().fill(Color(red: 1.0, green: 0.69, blue: 0.13).opacity(playing ? 0.95 : 0.4)).frame(width: 3, height: h)
                }
            }
            .frame(height: 14, alignment: .bottom)
        }

        private var progress: some View {
            VStack(spacing: 4) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.16))
                        Capsule().fill(Color.white.opacity(0.75)).frame(width: g.size.width * position / Self.length)
                    }
                }
                .frame(height: 4)
                HStack {
                    Text(Self.clock(position))
                    Spacer()
                    Text("-" + Self.clock(Self.length - position))
                }
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(.white.opacity(0.5))
            }
        }

        static func clock(_ s: Double) -> String {
            let whole = Int(s)
            return String(format: "%d:%02d", whole / 60, whole % 60)
        }
    }
}
