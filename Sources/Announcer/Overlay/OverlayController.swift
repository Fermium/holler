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
    /// One panel per covered screen, by display id.
    private var panels: [UInt32: (panel: OverlayPanel, screen: ScreenInfo)] = [:]
    private var choice: ScreenChoice = .all
    private var screenObserver: NSObjectProtocol?
    private var flashTask: Task<Void, Never>?
    /// A message is up, even if every screen it was on has gone; a screen that comes back gets it again.
    private var active = false
    var onClick: (() -> Void)?

    static func info(_ screen: NSScreen) -> ScreenInfo {
        ScreenInfo(id: screen.displayID, frame: screen.frame, scale: screen.backingScaleFactor)
    }

    static func nsScreen(_ id: UInt32) -> NSScreen? { NSScreen.screens.first { $0.displayID == id } }

    func show(_ a: Announcement.Resolved, waiting: Int, closesAt: Date?) {
        closePanels()
        choice = a.screens
        model.title = a.title
        model.text = a.text
        model.waiting = waiting
        model.flash = a.flash
        model.startedAt = Date()
        model.closesAt = closesAt
        model.visible = false
        active = true
        let targets = ScreenPicker.select(choice, screens: NSScreen.screens.map(Self.info), pointer: NSEvent.mouseLocation)
        for t in targets { addPanel(t) }
        watchScreens()
        withAnimation(.easeOut(duration: 0.18)) { model.visible = true }
        runFlash()
        Log.info(.overlay, "showing \(a.id) on \(targets.count) screen\(targets.count == 1 ? "" : "s") (\(choice.rawValue))")
    }

    private func addPanel(_ info: ScreenInfo) {
        guard let screen = Self.nsScreen(info.id) else { return }
        let panel = OverlayPanel(screen: screen)
        let view = OverlayView(model: model, size: screen.frame.size) { [weak self] in self?.onClick?() }
        panel.contentView = ClickThroughHost(rootView: view)
        panel.orderFrontRegardless()
        panels[info.id] = (panel, info)
    }

    /// Screens plugged in, unplugged or rearranged while a message shows: panels follow, the message stays.
    private func watchScreens() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { OverlayController.shared.screensChanged() }
        }
    }

    func screensChanged() {
        guard active else { return }
        let now = NSScreen.screens.map(Self.info)
        let change = ScreenPicker.update(choice, showing: panels.values.map(\.screen).sorted { $0.id < $1.id }, screens: now,
                                         pointer: NSEvent.mouseLocation)
        for id in change.remove {
            panels[id]?.panel.orderOut(nil)
            panels[id]?.panel.close()
            panels[id] = nil
        }
        for info in change.move {
            // A new size or scale: a fresh panel draws at the right size and sharpness.
            panels[info.id]?.panel.orderOut(nil)
            panels[info.id]?.panel.close()
            panels[info.id] = nil
            addPanel(info)
        }
        for info in change.add { addPanel(info) }
        Log.info(.overlay, "screens changed: \(change.remove.count) gone, \(change.add.count) new, \(change.move.count) resized")
    }

    /// Three pulses at 2 per second, under the three-flashes-a-second line, then the border settles back.
    /// One clock drives every screen, so they flash together. With Reduce Motion the border stays amber
    /// for the same time without blinking.
    private func runFlash() {
        flashTask?.cancel()
        model.pulse = false
        model.flashDone = false
        guard model.flash else { return }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        flashTask = Task { @MainActor [model] in
            if reduce {
                try? await Task.sleep(for: .seconds(1.5))
            } else {
                for _ in 0..<3 {
                    withAnimation(.easeOut(duration: 0.08)) { model.pulse = true }
                    try? await Task.sleep(for: .milliseconds(250))
                    withAnimation(.easeOut(duration: 0.2)) { model.pulse = false }
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.4)) { model.flashDone = true }
        }
    }

    func update(waiting: Int) { model.waiting = waiting }

    func update(closesAt: Date?) { model.closesAt = closesAt }

    func hide() async {
        guard active else { return }
        withAnimation(.easeIn(duration: 0.14)) { model.visible = false }
        try? await Task.sleep(for: .milliseconds(160))
        closePanels()
    }

    private func closePanels() {
        flashTask?.cancel()
        active = false
        for (_, p) in panels { p.panel.orderOut(nil); p.panel.close() }
        panels = [:]
    }
}

extension NSScreen {
    var displayID: UInt32 {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
