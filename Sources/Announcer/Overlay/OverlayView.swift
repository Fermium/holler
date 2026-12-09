import AnnouncerCore
import SwiftUI

/// The overlay's palette: graphite, off-white type, and one signal amber that only ever means "look now".
enum OverlayStyle {
    static let scrim = Color(red: 0.047, green: 0.047, blue: 0.051)
    static let card = Color(red: 0.094, green: 0.098, blue: 0.106)
    static let hairline = Color.white.opacity(0.09)
    static let primary = Color(red: 0.957, green: 0.957, blue: 0.945)
    static let secondary = Color(red: 0.957, green: 0.957, blue: 0.945).opacity(0.64)
    static let muted = Color(red: 0.957, green: 0.957, blue: 0.945).opacity(0.42)
    static let signal = Color(red: 1.0, green: 0.69, blue: 0.13)
}

/// What one overlay shows. The controller updates it; every display's panel draws the same model.
@MainActor
final class OverlayModel: ObservableObject {
    @Published var title: String?
    @Published var text = ""
    @Published var waiting = 0
    /// When the timed close happens; nil for until clicked.
    @Published var closesAt: Date?
    @Published var startedAt = Date()
    @Published var flash = false
    @Published var visible = false
}

struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    let size: CGSize
    var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    var onClick: () -> Void = {}
    /// Draws the flash's amber frame without animating it, for offscreen snapshots.
    var stillFlash = false

    @State private var pulse = false
    @State private var flashDone = false

    private var cardWidth: CGFloat { TypeScale.cardWidth(screenWidth: size.width) }
    private var inner: CGFloat { cardWidth - 2 * padding }
    private var padding: CGFloat { (56 * min(1, max(0.6, size.width / 1440))).rounded() }
    private var signalOn: Bool { stillFlash || (model.flash && !flashDone && (pulse || reduceMotion)) }

    var body: some View {
        ZStack {
            OverlayStyle.scrim.opacity(0.58)
            if stillFlash || (model.flash && !flashDone && !reduceMotion) {
                OverlayStyle.signal.opacity(pulse || stillFlash ? 0.16 : 0).allowsHitTesting(false)
            }
            card
                .scaleEffect(model.visible ? 1 : 0.985)
        }
        .opacity(model.visible ? 1 : 0)
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onTapGesture(perform: onClick)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Click to dismiss")
        .task(id: model.startedAt) { await runFlash() }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.title != nil || model.waiting > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 24) {
                    if let title = model.title {
                        Text(title)
                            .font(.system(size: TypeScale.title(width: cardWidth), weight: .medium))
                            .foregroundStyle(OverlayStyle.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    if model.waiting > 0 {
                        Text("\(model.waiting) more")
                            .font(.system(size: TypeScale.title(width: cardWidth) * 0.72, weight: .regular).monospacedDigit())
                            .foregroundStyle(OverlayStyle.muted)
                            .fixedSize()
                    }
                }
                .padding(.bottom, (TypeScale.title(width: cardWidth) * 0.8).rounded())
            }
            Text(model.text)
                .font(.system(size: messageSize, weight: .semibold))
                .tracking(-messageSize * 0.018)
                .lineSpacing(messageSize * 0.06)
                .foregroundStyle(OverlayStyle.primary)
                .minimumScaleFactor(0.5)
                .lineLimit(model.text.count < 60 ? 3 : 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            footer
                .padding(.top, (padding * 0.85).rounded())
        }
        .padding([.horizontal, .top], padding)
        .padding(.bottom, (padding * 0.85).rounded())
        .frame(width: cardWidth, alignment: .leading)
        .background(OverlayStyle.card, in: shape)
        .overlay {
            shape.strokeBorder(signalOn ? OverlayStyle.signal : OverlayStyle.hairline, lineWidth: signalOn ? 4 : 1)
        }
        .clipShape(shape)
        .shadow(color: .black.opacity(0.45), radius: 48, x: 0, y: 24)
        .frame(maxHeight: size.height * 0.86)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 28, style: .continuous) }

    private var messageSize: CGFloat { TypeScale.message(characters: model.text.count, width: cardWidth) }

    @ViewBuilder private var footer: some View {
        if let closesAt = model.closesAt {
            Countdown(start: model.startedAt, end: closesAt)
                .frame(height: 3)
        } else {
            Text("Click to dismiss")
                .font(.system(size: TypeScale.title(width: cardWidth) * 0.62, weight: .regular))
                .foregroundStyle(OverlayStyle.muted)
        }
    }

    /// Three pulses at 2 per second, under the three-flashes-a-second line, then the border settles back.
    /// With Reduce Motion the border stays amber for the same time without blinking.
    private func runFlash() async {
        flashDone = false
        pulse = false
        guard model.flash else { return }
        if reduceMotion {
            try? await Task.sleep(for: .seconds(1.5))
        } else {
            for _ in 0..<3 {
                withAnimation(.easeOut(duration: 0.08)) { pulse = true }
                try? await Task.sleep(for: .milliseconds(250))
                withAnimation(.easeOut(duration: 0.2)) { pulse = false }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        withAnimation(.easeOut(duration: 0.4)) { flashDone = true }
    }
}

/// A hairline that empties as the message's time runs out.
struct Countdown: View {
    let start: Date
    let end: Date

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let total = max(0.001, end.timeIntervalSince(start))
            let left = min(1, max(0, end.timeIntervalSince(context.date) / total))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule().fill(OverlayStyle.secondary).frame(width: g.size.width * left)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
