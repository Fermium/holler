import AnnouncerCore
import AppKit

/// The menu bar item: status, test, stop, the API switches, Settings.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let announcer = Announcer.shared
    private let api = APIController.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info(.app, "\(Brand.name) \(AppIdentity.version) started (pid \(ProcessInfo.processInfo.processIdentifier))")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        updateIcon()
        announcer.onChange = { [weak self] in self?.updateIcon() }
        api.apply()
        KokoroVoice.shared.load()
        _ = Services.updater
    }

    func applicationWillTerminate(_ notification: Notification) {
        _ = announcer.clear()
        api.stop()
        Log.info(.app, "quit")
    }

    /// The megaphone fills while a message plays.
    private func updateIcon() {
        let busy = announcer.queue.current != nil
        let image = NSImage(systemSymbolName: busy ? "megaphone.fill" : "megaphone", accessibilityDescription: Brand.name)
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let q = announcer.queue
        let waiting = q.waiting.count
        let line = switch (q.current != nil, waiting) {
        case (false, _): "Quiet"
        case (true, 0): "Playing a message"
        case (true, let n): "Playing a message · \(n) waiting"
        }
        menu.addItem(info(line))
        menu.addItem(.separator())
        menu.addItem(item("Send Test Message", #selector(test)))
        let dismiss = item("Dismiss Message", #selector(dismiss))
        dismiss.isEnabled = q.current != nil
        menu.addItem(dismiss)
        let clear = item("Clear Queue", #selector(clearQueue))
        clear.isEnabled = q.current != nil || waiting > 0
        menu.addItem(clear)

        menu.addItem(.separator())
        let http = item("HTTP API", #selector(toggleHTTP))
        http.state = api.httpEnabled ? .on : .off
        menu.addItem(http)
        let mcp = item("MCP Server", #selector(toggleMCP))
        mcp.state = api.mcpEnabled ? .on : .off
        menu.addItem(mcp)
        menu.addItem(info(serverLine))
        menu.addItem(item("Copy Token", #selector(copyToken)))
        menu.addItem(item("Copy MCP Command", #selector(copyMCPCommand)))

        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        menu.addItem(item("Quit \(Brand.name)", #selector(quit), key: "q"))
    }

    private var serverLine: String {
        switch api.status {
        case .off: "Server off"
        case .starting: "Starting…"
        case .running(let port): "Listening on 127.0.0.1:\(port)"
        case .failed(let text): text
        }
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func info(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    // MARK: Actions

    @objc private func test() { announcer.test() }
    @objc private func dismiss() { _ = announcer.dismissCurrent() }
    @objc private func clearQueue() { _ = announcer.clear() }
    @objc private func toggleHTTP() { api.httpEnabled.toggle() }
    @objc private func toggleMCP() { api.mcpEnabled.toggle() }

    @objc private func copyToken() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(api.token, forType: .string)
    }

    @objc private func copyMCPCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(APIController.mcpCommand, forType: .string)
    }

    @objc private func openSettings() { Services.settings.show() }
    @objc private func quit() { NSApp.terminate(nil) }
}
