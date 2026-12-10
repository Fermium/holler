import AnnouncerCore
import AVFoundation
import Foundation
import KokoroCoreML

/// Kokoro-82M, a neural voice that runs on this Mac through Core ML. The models ship in the app's
/// Resources/Kokoro, so it works from first launch with no download. It loads in the background at launch.
@MainActor
final class KokoroVoice {
    static let shared = KokoroVoice()

    private(set) var engine: KokoroEngine?
    private let audio = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var pending = 0
    private var stopped = false
    private var generation = 0

    static var modelDirectory: URL? { Bundle.main.resourceURL?.appendingPathComponent("Kokoro", isDirectory: true) }

    private init() {
        audio.attach(player)
        audio.connect(player, to: audio.mainMixerNode, format: KokoroEngine.audioFormat)
    }

    /// Starts loading the models. Returns at once; the first message waits for loading if it comes early.
    func load() {
        guard engine == nil, let dir = Self.modelDirectory, KokoroEngine.isDownloaded(at: dir) else {
            if engine == nil { Log.warning(.audio, "Kokoro models aren't in the app; Apple voices only") }
            return
        }
        do {
            engine = try KokoroEngine(modelDirectory: dir)
            Log.info(.audio, "Kokoro loading, \(engine?.availableVoices.count ?? 0) voices")
        } catch {
            Log.error(.audio, "Kokoro didn't load: \(error)")
        }
    }

    /// The English voices: the phonemizer only speaks English.
    var voices: [VoiceInfo] {
        (engine?.availableVoices ?? []).sorted().compactMap(VoiceInfo.kokoro)
    }

    /// Speaks and returns when the last sound has played, or at once when stopped.
    func speak(_ text: String, voice: String) async throws {
        guard let engine else { throw KokoroError.modelsNotAvailable(Self.modelDirectory ?? URL(fileURLWithPath: "/")) }
        stop()
        generation += 1
        let mine = generation
        stopped = false
        pending = 0
        let stream = try engine.speak(text, voice: voice)
        if !audio.isRunning { try audio.start() }
        var started = false
        for await event in stream {
            if stopped || generation != mine { break }
            switch event {
            case .audio(let buffer):
                pending += 1
                player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    Task { @MainActor in if self?.generation == mine { self?.pending -= 1 } }
                }
                if !started { player.play(); started = true }
            case .chunkFailed(let error):
                Log.warning(.audio, "Kokoro skipped a part: \(error)")
            }
        }
        while !stopped, generation == mine, pending > 0 {
            try? await Task.sleep(for: .milliseconds(40))
        }
        if generation == mine {
            player.stop()
            audio.pause()
        }
        if stopped { throw CancellationError() }
    }

    func stop() {
        stopped = true
        player.stop()
        if audio.isRunning { audio.pause() }
    }

    /// Writes a voice saying text to a 24 kHz WAV, for listening without playing it aloud.
    nonisolated static func render(_ text: String, voice: String, engine: KokoroEngine, to url: URL) throws -> SynthesisResult {
        let result = try engine.synthesize(text: text, voice: voice)
        let format = KokoroEngine.audioFormat
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(result.samples.count)) else { return result }
        buffer.frameLength = AVAudioFrameCount(result.samples.count)
        result.samples.withUnsafeBufferPointer { src in
            buffer.floatChannelData![0].update(from: src.baseAddress!, count: src.count)
        }
        try file.write(from: buffer)
        return result
    }
}
