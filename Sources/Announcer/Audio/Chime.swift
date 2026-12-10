import AnnouncerCore
import AVFoundation
import Foundation

/// Plays chimes: ours, rendered once from ChimeSynth and kept as WAV bytes in memory, or a macOS alert sound,
/// read from /System/Library/Sounds when it plays and never copied into the app.
@MainActor
enum Chime {
    static let systemFolder = URL(fileURLWithPath: "/System/Library/Sounds", isDirectory: true)

    /// Every chime on this Mac: None, ours, then the macOS alert sounds.
    static func all() -> [ChimeInfo] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: systemFolder.path)) ?? []
        return ChimeCatalog.all(systemFiles: files)
    }

    static func find(_ query: String) -> ChimeInfo? { ChimeCatalog.match(query, in: all()) }

    private static var rendered: [String: Data] = [:]

    private static func data(_ chime: ChimeInfo) -> Data? {
        switch chime.source {
        case .none:
            return nil
        case .original:
            if let d = rendered[chime.id] { return d }
            guard let samples = ChimeSynth.render(chime.id) else { return nil }
            let d = ChimeSynth.wav(samples)
            rendered[chime.id] = d
            return d
        case .macos:
            let files = (try? FileManager.default.contentsOfDirectory(atPath: systemFolder.path)) ?? []
            guard let file = files.first(where: { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent == chime.name }) else { return nil }
            return try? Data(contentsOf: systemFolder.appendingPathComponent(file))
        }
    }

    private static var player: AVAudioPlayer?

    /// Plays a chime by id or name and returns once it has finished, or at once if it can't play.
    /// An unknown one plays the default, so a removed macOS sound never leaves a message silent.
    static func play(_ id: String = ChimeCatalog.defaultID) async {
        let chime = find(id) ?? find(ChimeCatalog.defaultID)!
        stop()
        guard let d = data(chime), let p = try? AVAudioPlayer(data: d) else { return }
        player = p
        p.prepareToPlay()
        guard p.play() else { return }
        try? await Task.sleep(for: .seconds(p.duration))
        if player === p { player = nil }
    }

    static var isPlaying: Bool { player?.isPlaying ?? false }

    static func stop() {
        player?.stop()
        player = nil
    }

    static func json(_ c: ChimeInfo) -> [String: Any] {
        ["id": c.id, "name": c.name, "display_name": c.displayName, "source": c.source.rawValue]
    }
}
