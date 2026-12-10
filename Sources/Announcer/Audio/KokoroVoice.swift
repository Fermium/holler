import AnnouncerCore
import AVFoundation
import Foundation
import KokoroCoreML

/// Kokoro-82M, a neural voice that runs on this Mac through Core ML. The models ship in the app's
/// Resources/Kokoro, so it works from first launch with no download. It loads in the background at launch.
@MainActor
final class KokoroVoice: ObservableObject {
    static let shared = KokoroVoice()

    /// The line voice previews say in Settings.
    nonisolated static let previewLine = "Build finished. Three tests failed"

    /// True once the models have loaded and run the preview line once, so a preview starts at once.
    @Published private(set) var isWarm = false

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
            let engine = try KokoroEngine(modelDirectory: dir)
            self.engine = engine
            Log.info(.audio, "Kokoro loading, \(engine.availableVoices.count) voices")
            warm(engine)
        } catch {
            Log.error(.audio, "Kokoro didn't load: \(error)")
        }
    }

    /// Warms the model for real messages, then makes the preview line in every English voice, kept on disk
    /// in Caches so later launches skip it. Previews play from these samples, so they start at once.
    private func warm(_ engine: KokoroEngine) {
        let start = Date()
        let cache = Self.previewCache
        Thread.detachNewThread {
            _ = try? engine.synthesize(text: "Ready", voice: "af_heart")
            Task { @MainActor in
                KokoroVoice.shared.isWarm = true
                Log.info(.audio, String(format: "Kokoro ready in %.1f s", Date().timeIntervalSince(start)))
            }
            try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            for v in engine.availableVoices.sorted() where v.hasPrefix("a") || v.hasPrefix("b") {
                let file = cache.appendingPathComponent("\(v).f32")
                var samples = (try? Data(contentsOf: file)).map { data in
                    data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
                } ?? []
                if samples.isEmpty, let made = try? engine.synthesize(text: Self.previewLine, voice: v).samples {
                    samples = made
                    try? samples.withUnsafeBytes { Data($0) }.write(to: file, options: .atomic)
                }
                guard !samples.isEmpty else { continue }
                let ready = samples
                Task { @MainActor in KokoroVoice.shared.previews[v] = ready }
            }
            Task { @MainActor in Log.info(.audio, String(format: "Kokoro previews ready in %.1f s", Date().timeIntervalSince(start))) }
        }
    }

    /// Where the preview samples live, per model release and preview line.
    nonisolated static var previewCache: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let key = String(previewLine.utf8.reduce(UInt32(5381)) { ($0 &* 33) ^ UInt32($1) }, radix: 16)
        return base.appendingPathComponent(Brand.name).appendingPathComponent("previews-models-2026-03-23-\(key)")
    }

    /// The preview line in each voice, as samples, by file name like af_heart.
    @Published private(set) var previews: [String: [Float]] = [:]

    func hasPreview(_ voice: String) -> Bool { previews[voice] != nil }

    /// Plays the preview line in a Kokoro voice from the samples made at launch. Returns when it has played or stopped.
    func playPreview(_ voice: String) async throws {
        guard let samples = previews[voice],
              let buffer = AVAudioPCMBuffer(pcmFormat: KokoroEngine.audioFormat, frameCapacity: AVAudioFrameCount(samples.count)) else {
            throw CancellationError()
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
        stop()
        generation += 1
        let mine = generation
        stopped = false
        pending = 1
        if !audio.isRunning { try audio.start() }
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in if self?.generation == mine { self?.pending -= 1 } }
        }
        player.play()
        while !stopped, generation == mine, pending > 0 {
            try? await Task.sleep(for: .milliseconds(40))
        }
        if generation == mine {
            player.stop()
            audio.pause()
        }
        if stopped { throw CancellationError() }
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
