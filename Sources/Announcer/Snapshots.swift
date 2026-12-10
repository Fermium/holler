import AnnouncerCore
import AppKit
import FermiumUI
import SwiftUI

/// `--snapshots <dir>`: renders the overlay and every Settings pane offscreen, light and dark, then quits.
/// Nothing appears on screen: the overlay draws through ImageRenderer, and the Settings windows sit far off any display.
@MainActor
enum Snapshots {
    /// True while rendering snapshots.
    static var active = false

    static func run(args: [String]) -> Bool {
        guard let index = args.firstIndex(of: "--snapshots") else { return false }
        active = true
        // Settings as a new install has them, without touching the saved ones: these sit in the
        // volatile argument domain, which is read first and never written.
        let fresh: [String: Any] = ["volume": 70, "showSeconds": 10.0, "flash": true, "speak": true, "pauseMedia": true,
                                    "screens": "all", "chimeSound": "soft", "voice": "kokoro:af_heart"]
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments.merge(fresh) { current, _ in current }
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        let dir = URL(fileURLWithPath: index + 1 < args.count ? args[index + 1] : "snapshots", isDirectory: true)
        KokoroVoice.shared.load()
        let until = Date().addingTimeInterval(60)
        while KokoroVoice.shared.previews.count < KokoroVoice.shared.voices.count, Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        let surfaces = Services.panes.enumerated().map { i, pane in
            Snapshotter.Surface(name: "settings-\(pane.title.lowercased())") { settingsWindow(selecting: i) }
        }
        _ = Snapshotter.run(args: args, surfaces: surfaces)
        let size = CGSize(width: 1512, height: 982)
        overlay(dir, "overlay", size: size, title: "Build 412", text: "All tests passed, ready to ship", waiting: 2, elapsed: 0.4)
        overlay(dir, "overlay-flash", size: size, title: "Claude Code", text: "I need your answer before I can carry on",
                waiting: 0, elapsed: 0.05, flash: true)
        overlay(dir, "overlay-until-clicked", size: size, title: nil, text: "Deploy failed on step 3", waiting: 0, elapsed: nil)
        overlay(dir, "overlay-long", size: size, title: "Nightly import",
                text: "The import stopped at row 18,204 because the supplier file changed its date format. The other 41 files went through, and the report is in the shared folder",
                waiting: 1, elapsed: 0.2)
        overlay(dir, "overlay-small-display", size: CGSize(width: 1024, height: 640), title: "Build 412",
                text: "All tests passed, ready to ship", waiting: 0, elapsed: 0.7)
        print("overlay snapshots in \(dir.path)")
        return true
    }

    /// The Settings window as people see it, with toolbar tabs, on the given pane.
    static func settingsWindow(selecting index: Int) -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        for pane in Services.panes {
            let host = NSHostingController(rootView: pane.view())
            host.sizingOptions = .preferredContentSize
            host.title = pane.title
            let item = NSTabViewItem(viewController: host)
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
            tabs.addTabViewItem(item)
        }
        tabs.selectedTabViewItemIndex = index
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        // Keep text fields from taking focus: on a window that only pretends to be key, AutoFill trips over itself.
        let sink = FocusSink(frame: .zero)
        window.contentView?.addSubview(sink)
        window.initialFirstResponder = sink
        return window
    }

    static func overlay(_ dir: URL, _ name: String, size: CGSize, title: String?, text: String, waiting: Int, elapsed: Double?,
                        flash: Bool = false) {
        let model = OverlayModel()
        model.title = title
        model.text = text
        model.waiting = waiting
        model.visible = true
        model.flash = flash
        let now = Date()
        if let elapsed {
            model.startedAt = now.addingTimeInterval(-10 * elapsed)
            model.closesAt = model.startedAt.addingTimeInterval(10)
        } else {
            model.startedAt = now
            model.closesAt = nil
        }
        let view = ZStack {
            MockDesktop()
            OverlayView(model: model, size: size, reduceMotion: true, stillFlash: flash)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
    }
}

/// A desktop behind the overlay: a wallpaper and two app windows, so the scrim reads as it would.
private struct MockDesktop: View {
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Color(red: 0.42, green: 0.47, blue: 0.50)
                window(width: g.size.width * 0.52, height: g.size.height * 0.62)
                    .offset(x: g.size.width * 0.06, y: g.size.height * 0.1)
                window(width: g.size.width * 0.44, height: g.size.height * 0.56)
                    .offset(x: g.size.width * 0.46, y: g.size.height * 0.3)
                Rectangle().fill(Color(white: 0.96, opacity: 0.85)).frame(height: 32)
            }
        }
    }

    private func window(width: CGFloat, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(Color(white: 0.8)).frame(width: 12, height: 12) }
            }
            .padding(.bottom, 10)
            ForEach(0..<9, id: \.self) { i in
                RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.86)).frame(width: width * [0.7, 0.55, 0.8, 0.4, 0.65, 0.75, 0.5, 0.6, 0.3][i], height: 12)
            }
            Spacer()
        }
        .padding(20)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
    }
}

private final class FocusSink: NSView {
    override var acceptsFirstResponder: Bool { true }
}
