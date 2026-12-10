import AnnouncerCore
import AppKit
import AVFoundation
import FermiumCore
import FermiumUI
import SwiftUI

/// A small borderless button with an SF Symbol, its name as tooltip and for VoiceOver.
struct IconButton: View {
    let symbol: String
    let label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .regular))
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct Footnote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.callout).foregroundStyle(.secondary) }
}

// MARK: General

struct GeneralPane: View {
    @ObservedObject private var prefs = Preferences.shared
    private let loginItem = Services.loginItem
    @State private var login = Services.loginItem.isOn

    static let durations: [(String, Double)] = [("5 seconds", 5), ("10 seconds", 10), ("20 seconds", 20), ("30 seconds", 30),
                                                ("1 minute", 60), ("Until clicked", 0)]

    var body: some View {
        Form {
            Section {
                Picker("Show on", selection: $prefs.screens) {
                    Text("All screens").tag(ScreenChoice.all)
                    Text("Screen with the pointer").tag(ScreenChoice.pointer)
                    Text("Main screen").tag(ScreenChoice.main)
                }
                Picker("Show for", selection: $prefs.showSeconds) {
                    ForEach(durationOptions, id: \.1) { Text($0.0).tag($0.1) }
                }
                Toggle("Flash to get attention", isOn: $prefs.flash)
            } header: {
                Text("Overlay")
            } footer: {
                Footnote("A click on any screen dismisses a message\nAgents can set their own time, flash and screens")
            }
            Section {
                Toggle("Start at login", isOn: Binding(get: { login }, set: { on in
                    loginItem.set(on)
                    login = loginItem.isOn
                    Log.info(.app, "start at login \(loginItem.isOn ? "on" : "off")")
                }))
                if let error = loginItem.lastError {
                    Footnote("macOS refused: \(Copy.lines(error))")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The usual times, plus the current one if it's another.
    private var durationOptions: [(String, Double)] {
        var all = Self.durations
        if !all.contains(where: { $0.1 == prefs.showSeconds }) { all.append(("\(Int(prefs.showSeconds)) seconds", prefs.showSeconds)) }
        return all
    }
}

// MARK: Sound

struct SoundPane: View {
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        Form {
            Section {
                LabeledContent("Volume") {
                    HStack(spacing: 12) {
                        Slider(value: Binding(get: { Double(prefs.volume) }, set: { prefs.volume = Int(($0 / 5).rounded()) * 5 }), in: 0...100)
                            .frame(width: 200)
                            .accessibilityValue("\(prefs.volume) percent")
                        Text("\(prefs.volume)%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                }
                Toggle("Pause music and videos", isOn: $prefs.pauseMedia)
            } footer: {
                Footnote("The volume goes up to this while a message plays, then comes back")
            }
            Section {
                ChimeList(selection: $prefs.chimeSound)
            } header: {
                Text("Chime")
            }
            Section {
                LabeledContent("Send a test message") {
                    IconButton(symbol: "play.fill", label: "Send a test message") { Announcer.shared.test() }
                }
            } footer: {
                Footnote("It pauses music and raises the volume like a real one")
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The chimes: None, ours, then the macOS alert sounds, each with a preview button. A click on a row picks it;
/// the button plays it without picking it, with no music pause, volume change or overlay.
struct ChimeList: View {
    @Binding var selection: String
    @State private var chimes = Chime.all()
    @State private var playing: String?

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(chimes, id: \.id) { c in
                        row(c)
                        if c.id == ChimeCatalog.none.id || c.id == ChimeCatalog.originals.last?.id {
                            Divider().padding(.vertical, 4)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(height: 252)
            .onAppear { scroller.scrollTo(selection, anchor: .center) }
        }
        .onDisappear { if playing != nil { Chime.stop() } }
    }

    private func row(_ c: ChimeInfo) -> some View {
        let selected = c.id == selection
        let isPlaying = playing == c.id
        return HStack(spacing: 8) {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .opacity(selected ? 1 : 0)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(c.displayName).lineLimit(1)
            Spacer(minLength: 8)
            if c.source != .none {
                IconButton(symbol: isPlaying ? "stop.fill" : "play.fill", label: isPlaying ? "Stop" : "Preview") { toggle(c) }
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 28)
        .contentShape(Rectangle())
        .onTapGesture { selection = c.id }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .id(c.id)
    }

    private func toggle(_ c: ChimeInfo) {
        if playing == c.id {
            Chime.stop()
            playing = nil
            return
        }
        guard Announcer.shared.queue.current == nil else { return }
        playing = c.id
        Task {
            await Chime.play(c.id)
            if playing == c.id { playing = nil }
        }
    }
}

// MARK: Voice

struct VoicePane: View {
    @ObservedObject private var prefs = Preferences.shared
    @State private var voices = VoicePane.load()

    private var best: VoiceInfo? { VoicePicker.best(voices, language: Speaker.language) }
    private var hasGoodVoice: Bool { VoicePicker.hasGoodVoice(voices, language: Speaker.language) }

    static func load() -> [VoiceInfo] { Speaker.installedVoices().filter { !$0.novelty && !$0.personal } }

    var body: some View {
        Form {
            Section {
                Toggle("Read messages aloud", isOn: $prefs.speak)
            }
            Section {
                VoiceList(voices: VoiceLabels.sorted(voices.filter(\.isKokoro)), apple: appleVoices, best: best, selection: $prefs.voice)
                    .disabled(!prefs.speak)
                if !hasGoodVoice {
                    LabeledContent {
                        IconButton(symbol: "arrow.up.forward.app", label: "Open Spoken Content settings") { Self.openVoiceSettings() }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("No premium voice installed")
                            Text("Download one in Spoken Content, under System Voice, Manage Voices")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Footnote("Agents can pick another voice for a message")
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)) { _ in
            voices = Self.load()
        }
    }

    /// Apple voices in the Mac's language, by region, then name.
    private var appleVoices: [VoiceInfo] {
        let base = String(Speaker.language.prefix(2)).lowercased()
        return VoiceLabels.sorted(voices.filter { !$0.isKokoro && $0.language.lowercased().hasPrefix(base) })
    }

    static func openVoiceSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent")!)
    }
}

/// The voices, Kokoro first, then Apple, each with a preview button. A click on a row picks the voice;
/// the button says a short line in it without picking it.
struct VoiceList: View {
    let voices: [VoiceInfo]
    let apple: [VoiceInfo]
    let best: VoiceInfo?
    @Binding var selection: String?
    @ObservedObject private var kokoro = KokoroVoice.shared
    @State private var playing: String?

    private var chosen: String? { selection ?? best?.id }
    private var labels: [String: String] { VoiceLabels.labels(voices + apple) }

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(voices, id: \.id) { row($0) }
                    if !voices.isEmpty && !apple.isEmpty { Divider().padding(.vertical, 4) }
                    ForEach(apple, id: \.id) { row($0) }
                }
                .padding(.vertical, 4)
            }
            .frame(height: 392)
            .onAppear { if let chosen { scroller.scrollTo(chosen, anchor: .center) } }
        }
        .onDisappear { if playing != nil { Speaker.shared.stop() } }
    }

    private func row(_ v: VoiceInfo) -> some View {
        let selected = v.id == chosen
        let isPlaying = playing == v.id
        return HStack(spacing: 8) {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .opacity(selected ? 1 : 0)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(labels[v.id] ?? v.name)
                .lineLimit(1)
            Spacer(minLength: 8)
            IconButton(symbol: isPlaying ? "stop.fill" : "play.fill", label: isPlaying ? "Stop" : "Preview") { toggle(v) }
                .disabled(v.isKokoro && !kokoro.hasPreview(String(v.id.dropFirst(VoiceInfo.kokoroPrefix.count))))
        }
        .padding(.horizontal, 6)
        .frame(height: 28)
        .contentShape(Rectangle())
        .onTapGesture { selection = v.id }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .id(v.id)
    }

    private func toggle(_ v: VoiceInfo) {
        if playing == v.id {
            Speaker.shared.stop()
            playing = nil
            return
        }
        playing = v.id
        Task {
            await Speaker.shared.preview(v)
            if playing == v.id { playing = nil }
        }
    }
}

// MARK: API

struct APIPane: View {
    @State private var http = APIController.shared.httpEnabled
    @State private var mcp = APIController.shared.mcpEnabled
    @State private var port = String(APIController.shared.port)
    @State private var token = APIController.shared.token
    @State private var revealed = false
    @State private var status = APIPane.statusText()

    var body: some View {
        Form {
            Section {
                Toggle("HTTP API", isOn: $http).onChange(of: http) { _, on in APIController.shared.httpEnabled = on; refresh() }
                Toggle("MCP server", isOn: $mcp).onChange(of: mcp) { _, on in APIController.shared.mcpEnabled = on; refresh() }
                LabeledContent("Port") {
                    TextField("Port", text: $port)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .onSubmit(applyPort)
                }
                LabeledContent("Status") {
                    HStack(spacing: 8) {
                        Text(status).foregroundStyle(.secondary)
                        IconButton(symbol: "book", label: "Open API docs") {
                            NSWorkspace.shared.open(URL(string: "http://127.0.0.1:\(APIController.shared.port)/")!)
                        }
                        .disabled(!http)
                    }
                }
            } footer: {
                Footnote("\(Brand.name) listens on 127.0.0.1 only")
            }
            Section {
                LabeledContent("Token") {
                    HStack(spacing: 4) {
                        Text(revealed ? token : String(repeating: "•", count: 16))
                            .font(.callout.monospaced()).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth: 220, alignment: .trailing)
                        IconButton(symbol: revealed ? "eye.slash" : "eye", label: revealed ? "Hide token" : "Show token") { revealed.toggle() }
                        IconButton(symbol: "doc.on.doc", label: "Copy token") { copy(token) }
                        IconButton(symbol: "arrow.triangle.2.circlepath", label: "New token") {
                            APIController.shared.regenerateToken()
                            token = APIController.shared.token
                        }
                    }
                }
                LabeledContent("Claude Code") {
                    IconButton(symbol: "terminal", label: "Copy MCP command") { copy(APIController.mcpCommand) }
                }
            } footer: {
                Footnote("Clients send the token as Authorization: Bearer\nIt’s also in \(Brand.tokenPath)")
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func applyPort() {
        guard let p = Int(port.trimmingCharacters(in: .whitespaces)), APIController.validPorts.contains(p) else {
            NSSound.beep()
            port = String(APIController.shared.port)
            return
        }
        APIController.shared.port = p
        refresh()
    }

    private func refresh() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { status = Self.statusText() }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @MainActor static func statusText() -> String {
        // Snapshots never start the server, but show the pane as people see it while it runs.
        if Snapshots.active { return "Listening on 127.0.0.1:\(APIController.shared.port)" }
        return switch APIController.shared.status {
        case .off: "Off"
        case .starting: "Starting…"
        case .running(let port): "Listening on 127.0.0.1:\(port)"
        case .failed(let text): text
        }
    }
}

// MARK: About

struct AboutPane: View {
    var body: some View {
        AboutView(identity: AppIdentity.kit, icon: Image(nsImage: AppIcon.image(size: 128)), updates: Services.updater, licence: Self.licence) {
            Text("Loud messages from your agents").foregroundStyle(.secondary).padding(.top, 12)
        }
    }

    private static var licence: Licence {
        let sparkle = Bundle.main.url(forResource: "Sparkle-LICENSE.txt", withExtension: nil)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        return .bundled(thirdParty: [
            .init(name: "Sparkle", licence: "MIT", url: URL(string: "https://sparkle-project.org"), text: sparkle),
            .init(name: "Hummingbird", licence: "Apache 2.0", url: URL(string: "https://hummingbird.codes")),
            .init(name: "MCP Swift SDK", licence: "MIT", url: URL(string: "https://github.com/modelcontextprotocol/swift-sdk")),
            .init(name: "Kokoro-82M", licence: "Apache 2.0", url: URL(string: "https://huggingface.co/hexgrad/Kokoro-82M")),
            .init(name: "kokoro-coreml", licence: "Apache 2.0", url: URL(string: "https://github.com/Jud/kokoro-coreml")),
            .init(name: "swift-bart-g2p", licence: "Apache 2.0", url: URL(string: "https://github.com/Jud/swift-bart-g2p")),
            .init(name: "MisakiSwift", licence: "Apache 2.0", url: URL(string: "https://github.com/mlalma/MisakiSwift")),
        ])
    }
}
