import AnnouncerCore
import AppKit
import SwiftUI

/// A borderless panel over a whole display, above full-screen apps, that never takes focus.
final class OverlayPanel: NSPanel {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Takes the first click even though the app isn't active.
final class ClickThroughHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class OverlayController {
    static let shared = OverlayController()

    let model = OverlayModel()
    private var panels: [OverlayPanel] = []
    var onClick: (() -> Void)?

    /// The display with the pointer on it: where people are looking.
    static func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    func show(_ a: Announcement.Resolved, waiting: Int, closesAt: Date?, allDisplays: Bool) {
        let screens = allDisplays ? NSScreen.screens : [Self.activeScreen()].compactMap { $0 }
        closePanels()
        model.title = a.title
        model.text = a.text
        model.waiting = waiting
        model.flash = a.flash
        model.startedAt = Date()
        model.closesAt = closesAt
        model.visible = false
        for screen in screens {
            let panel = OverlayPanel(screen: screen)
            let view = OverlayView(model: model, size: screen.frame.size) { [weak self] in self?.onClick?() }
            panel.contentView = ClickThroughHost(rootView: view)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        withAnimation(.easeOut(duration: 0.18)) { model.visible = true }
        Log.info(.overlay, "showing \(a.id) on \(screens.count) display\(screens.count == 1 ? "" : "s")")
    }

    func update(waiting: Int) { model.waiting = waiting }

    func update(closesAt: Date?) { model.closesAt = closesAt }

    func hide() async {
        guard !panels.isEmpty else { return }
        withAnimation(.easeIn(duration: 0.14)) { model.visible = false }
        try? await Task.sleep(for: .milliseconds(160))
        closePanels()
    }

    private func closePanels() {
        for p in panels { p.orderOut(nil); p.close() }
        panels = []
    }
}
