import AVFoundation
import Foundation
import KokoroCoreML

/// `--kokoro-sample <wav> [voice]`: loads Kokoro from the app, times a ten-word message and writes a sample
/// to a WAV file without playing anything, then quits.
enum KokoroBench {
    static func run(args: [String]) -> Bool {
        guard let i = args.firstIndex(of: "--kokoro-sample") else { return false }
        let out = URL(fileURLWithPath: i + 1 < args.count ? args[i + 1] : "kokoro-sample.wav")
        let voice = i + 2 < args.count ? args[i + 2] : "af_heart"
        let report = out.deletingPathExtension().appendingPathExtension("txt")
        var lines: [String] = []
        func say(_ s: String) { lines.append(s); print(s) }
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Kokoro"), KokoroEngine.isDownloaded(at: dir) else {
            say("no models in the app")
            try? lines.joined(separator: "\n").write(to: report, atomically: true, encoding: .utf8)
            return true
        }
        do {
            let t0 = Date()
            let engine = try KokoroEngine(modelDirectory: dir)
            let warm = try engine.synthesize(text: "Ready", voice: voice)
            say(String(format: "load and warm up: %.2f s (first synthesis %.2f s)", Date().timeIntervalSince(t0), warm.synthesisTime))
            let ten = "The nightly build finished and every test passed this time"
            for run in 1...3 {
                let r = try engine.synthesize(text: ten, voice: voice)
                say(String(format: "ten words, run %d: %.3f s to synthesise %.2f s of speech (%.1fx real time)", run, r.synthesisTime, r.duration, r.realTimeFactor))
            }
            // Preview latency: from asking for the preview line to the first playable sound, as Settings does it.
            // Previews play from samples made once per voice: time to make one, and to make a playable buffer from it.
            let p0 = Date()
            let made = try engine.synthesize(text: KokoroVoice.previewLine, voice: "bf_emma").samples
            say(String(format: "making one voice's preview samples: %.3f s", Date().timeIntervalSince(p0)))
            let b0 = Date()
            let buffer = AVAudioPCMBuffer(pcmFormat: KokoroEngine.audioFormat, frameCapacity: AVAudioFrameCount(made.count))!
            buffer.frameLength = AVAudioFrameCount(made.count)
            made.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
            say(String(format: "preview start from cached samples: %.4f s to a playable buffer", Date().timeIntervalSince(b0)))
            let r = try KokoroVoice.render("Build finished. Three tests failed in the payments module", voice: voice, engine: engine, to: out)
            say(String(format: "sample: %@, voice %@, %.2f s of speech, synthesised in %.3f s", out.path, voice, r.duration, r.synthesisTime))
        } catch {
            say("failed: \(error)")
        }
        try? lines.joined(separator: "\n").write(to: report, atomically: true, encoding: .utf8)
        return true
    }
}
