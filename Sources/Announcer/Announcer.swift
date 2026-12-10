import AnnouncerCore
import AppKit
import Foundation

/// Runs the queue: for each message, chime, voice and overlay, one after another and never overlapping.
/// Music pauses and the volume goes up once for a run of messages, and both come back after the last one.
@MainActor
final class Announcer {
    static let shared = Announcer()

    private(set) var queue = AnnouncementQueue()
    private var running: Task<Void, Never>?
    private var closeReason: AnnouncementQueue.ClosedBy?
    private let pauser = MediaPauser()
    private let overlay = OverlayController.shared
    private var currentResolved: Announcement.Resolved?
    private var currentClosesAt: Date?
    /// Tells the menu and Settings something changed.
    var onChange: (() -> Void)?

    private init() {
        overlay.onClick = { [weak self] in self?.close(.clicked) }
    }

    // MARK: Requests

    @discardableResult
    func announce(_ a: Announcement) throws(AnnounceError) -> (Announcement, position: Int) {
        if let chime = a.chimeSound, Chime.find(chime) == nil {
            throw .bad("unknown_chime", "No chime called \(chime); GET /v1/chimes lists them")
        }
        if let voice = a.voice, VoicePicker.match(voice, in: Speaker.installedVoices()) == nil {
            throw .bad("unknown_voice", "No voice called \(voice) is installed; GET /v1/voices lists them")
        }
        let result = try queue.enqueue(a)
        Log.info(.queue, "queued \(result.0.id), \(result.position) ahead")
        overlay.update(waiting: queue.waiting.count)
        start()
        onChange?()
        return result
    }

    /// Closes the message showing. Returns its id, or nil when nothing shows.
    func dismissCurrent() -> String? {
        guard let id = queue.current?.id else { return nil }
        close(.dismissed)
        return id
    }

    /// Closes the message showing and drops the waiting ones. Returns the ids that went.
    func clear() -> [String] {
        let ids = ([queue.current] + queue.waiting.map(Optional.some)).compactMap { $0?.id }
        let showing = queue.current != nil
        queue.clear()
        if showing { closeReason = .cleared; stopSound() }
        overlay.update(waiting: 0)
        Log.info(.queue, "cleared \(ids.count)")
        onChange?()
        return ids
    }

    func remove(_ id: String) throws(AnnounceError) -> String {
        if queue.current?.id == id { close(.dismissed); return id }
        guard queue.remove(id) != nil else { throw AnnounceError(404, "no_message", "No waiting or showing message has id \(id)") }
        overlay.update(waiting: queue.waiting.count)
        onChange?()
        return id
    }

    func test() {
        _ = try? announce(Announcement(text: "This is how messages from your agents look and sound", title: "Test"))
    }

    private func close(_ how: AnnouncementQueue.ClosedBy) {
        guard queue.current != nil, closeReason == nil else { return }
        closeReason = how
        stopSound()
    }

    private func stopSound() {
        Speaker.shared.stop()
        Chime.stop()
    }

    // MARK: The run

    private func start() {
        guard running == nil else { return }
        running = Task { await run() }
    }

    private func run() async {
        var paused: MediaPauser.Paused?
        var savedVolume: SystemVolume.Saved?
        let prefs = Preferences.shared
        while let next = queue.startNext() {
            let a = next.resolved(prefs.announcementDefaults)
            closeReason = nil
            let audible = a.chime || a.speak
            if audible, paused == nil, prefs.pauseMedia {
                let p = await pauser.pause()
                paused = p
                if !p.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
            }
            if audible {
                if let raised = SystemVolume.raise(to: a.volume), savedVolume == nil { savedVolume = raised }
            }
            let started = Date()
            let closesAt: Date? = if case .seconds(let s) = a.showFor { started.addingTimeInterval(s) } else { nil }
            currentResolved = a
            currentClosesAt = closesAt
            overlay.show(a, waiting: queue.waiting.count, closesAt: closesAt)
            onChange?()

            let progress = SoundProgress()
            let sound = Task { @MainActor in
                if a.chime { await Chime.play(a.chimeSound) }
                if a.speak, self.closeReason == nil { await Speaker.shared.speak(a.text, voice: a.voice) }
                progress.done = true
            }
            while closeReason == nil {
                // The overlay stays at least until the voice has finished.
                if let closesAt, Date() >= closesAt, !audible || progress.done { closeReason = .finished; break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            sound.cancel()
            stopSound()
            let how = closeReason ?? .finished
            await overlay.hide()
            queue.finishCurrent(how, id: a.id)
            Log.info(.queue, "\(a.id) closed: \(how.rawValue)")
            currentResolved = nil
            currentClosesAt = nil
            closeReason = nil
            onChange?()
            if !queue.waiting.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
        }
        if let savedVolume { SystemVolume.restore(savedVolume) }
        if let paused, !paused.isEmpty {
            try? await Task.sleep(for: .milliseconds(200))
            await pauser.resume(paused)
        }
        running = nil
        // A message that came while resuming starts a new run.
        if !queue.waiting.isEmpty { start() }
        onChange?()
    }

    // MARK: Status

    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    func json(_ a: Announcement, state: String) -> [String: Any] {
        var o: [String: Any] = ["id": a.id, "text": a.text, "state": state, "created_at": Self.iso.string(from: a.createdAt)]
        o["title"] = a.title ?? NSNull()
        if let v = a.voice { o["voice"] = v }
        if let v = a.volume { o["volume"] = v }
        if let d = a.showFor { o["duration"] = d.json }
        if let v = a.flash { o["flash"] = v }
        if let v = a.chimeSound { o["chime"] = v } else if let v = a.chime { o["chime"] = v }
        if let v = a.speak { o["speak"] = v }
        if let v = a.screens { o["screens"] = v.rawValue }
        if state == "showing", let started = queue.currentStartedAt {
            o["started_at"] = Self.iso.string(from: started)
            if let end = currentClosesAt { o["closes_in"] = max(0, Int(end.timeIntervalSinceNow.rounded(.up))) }
        }
        return o
    }

    func status() -> [String: Any] {
        let prefs = Preferences.shared
        let voice = Speaker.resolve(prefs.voice)
        var o: [String: Any] = [
            "state": queue.current == nil ? "idle" : "showing",
            "current": queue.current.map { json($0, state: "showing") } ?? NSNull(),
            "waiting": queue.waiting.map { json($0, state: "waiting") },
            "recent": queue.recent.map { closed -> [String: Any] in
                var j = json(closed.announcement, state: closed.closedBy.rawValue)
                j["closed_at"] = Self.iso.string(from: closed.closedAt)
                return j
            },
            "defaults": [
                "volume": prefs.volume, "duration": prefs.showFor.json, "flash": prefs.flash, "chime": prefs.chimeSound, "speak": prefs.speak,
                "screens": prefs.screens.rawValue, "pause_media": prefs.pauseMedia,
            ] as [String: Any],
            "version": AppIdentity.version,
        ]
        o["voice"] = voice.map { Self.voiceJSON($0, label: VoiceLabels.label($0, among: Self.listedVoices())) } ?? NSNull()
        return o
    }

    static func voiceJSON(_ v: VoiceInfo, label: String) -> [String: Any] {
        ["name": v.name, "display_name": label, "id": v.id, "language": v.language, "quality": v.quality.word, "engine": v.engine]
    }

    /// Every voice: Kokoro first, then Apple voices in the Mac's language, then the rest; each by region, then name.
    static func listedVoices() -> [VoiceInfo] {
        let all = Speaker.installedVoices().filter { !$0.novelty && !$0.personal }
        let base = String(Speaker.language.prefix(2)).lowercased()
        let mine = all.filter { $0.isKokoro || $0.language.lowercased().hasPrefix(base) }
        let rest = all.filter { !$0.isKokoro && !$0.language.lowercased().hasPrefix(base) }
            .sorted { ($0.language, VoiceLabels.baseName($0)) < ($1.language, VoiceLabels.baseName($1)) }
        return VoiceLabels.sorted(mine) + rest
    }

    static func chimesJSON() -> [String: Any] {
        let all = Chime.all()
        let current = Chime.find(Preferences.shared.chimeSound) ?? ChimeCatalog.none
        return ["default": current.id, "chimes": all.map(Chime.json)]
    }

    static func voicesJSON() -> [String: Any] {
        let all = listedVoices()
        let labels = VoiceLabels.labels(all)
        let best = VoicePicker.best(all, language: Speaker.language)
        return [
            "language": Speaker.language,
            "best": best.map { labels[$0.id] ?? $0.name } ?? NSNull(),
            "voices": all.map { voiceJSON($0, label: labels[$0.id] ?? $0.name) },
        ]
    }
}

@MainActor
private final class SoundProgress {
    var done = false
}
