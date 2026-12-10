import AnnouncerCore
import AVFoundation
import Foundation
import KokoroCoreML

/// The demo clips' sound, made offline and never played: the app's own chime samples, the Kokoro voice as the app
/// streams it, and a short original music loop for the player. Everything is mixed into one 48 kHz track.
@MainActor
enum DemoAudio {
    nonisolated static let rate = 48_000.0

    /// What the voice says, as the app's player gets it: the chunks Kokoro streams, and when each arrived after
    /// speaking started, measured on this Mac.
    struct Speech {
        var chunks: [[Float]] = []
        var arrivals: [Double] = []
    }

    private final class Collector {
        var speech = Speech()
        var done = false
    }

    /// Streams `text` through Kokoro like KokoroVoice.speak, collecting the buffers instead of playing them.
    /// The engine is warmed first, as the app warms it at launch.
    static func speech(_ text: String, voice: String, engine: KokoroEngine) -> Speech {
        _ = try? engine.synthesize(text: "Ready", voice: voice)
        _ = try? engine.synthesize(text: text, voice: voice)
        let collector = Collector()
        let start = Date()
        Task { @MainActor in
            defer { collector.done = true }
            guard let stream = try? engine.speak(text, voice: voice) else { return }
            for await event in stream {
                guard case .audio(let buffer) = event, let data = buffer.floatChannelData?[0] else { continue }
                collector.speech.chunks.append(Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength))))
                collector.speech.arrivals.append(Date().timeIntervalSince(start))
            }
        }
        while !collector.done { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        return collector.speech
    }

    /// Samples at another rate brought to 48 kHz.
    static func resample(_ samples: [Float], from source: Double) -> [Float] {
        guard source != rate, !samples.isEmpty else { return samples }
        let inFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: source, channels: 1, interleaved: false)!
        let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)!
        guard let converter = AVAudioConverter(from: inFormat, to: outFormat),
              let input = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(samples.count)),
              let output = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: AVAudioFrameCount(Double(samples.count) * rate / source) + 4096)
        else { return samples }
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        input.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { input.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
        nonisolated(unsafe) var fed = false
        nonisolated(unsafe) let source = input
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if fed { status.pointee = .endOfStream; return nil }
            fed = true
            status.pointee = .haveData
            return source
        }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }

    // MARK: Music

    /// A calm original loop at 84 bpm, Fmaj7 Em7 Dm7 Cmaj7: a pad, an electric piano arpeggio, bass and soft drums.
    /// `from` is the position in the track in seconds; the same position always gives the same samples.
    static func music(from start: Double, seconds: Double) -> [Float] {
        let count = Int(seconds * rate)
        var out = [Double](repeating: 0, count: count)
        let beat = 60.0 / 84, bar = 4 * beat
        let chords: [[Double]] = [[53, 57, 60, 64], [52, 55, 59, 62], [50, 53, 57, 60], [48, 52, 55, 59]]
        func hz(_ midi: Double) -> Double { 440 * pow(2, (midi - 69) / 12) }
        var noiseState: UInt64 = 0x9E37_79B9_7F4A_7C15
        func noise() -> Double {
            noiseState = noiseState &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(Int64(bitPattern: noiseState >> 11) % 2_000_001) / 1_000_000 - 1
        }
        /// Adds one sound starting at track time `at`, `length` seconds long, `f` giving its value at a time since it started.
        func add(at: Double, length: Double, _ f: (Double) -> Double) {
            let first = Int(((at - start) * rate).rounded())
            let n = Int(length * rate)
            guard -first < n else { return }
            for k in max(0, -first)..<n {
                let i = first + k
                if i >= count { break }
                out[i] += f(Double(k) / rate)
            }
        }
        let firstBar = Int(floor((start - 2) / bar)), lastBar = Int(ceil((start + seconds) / bar))
        let pattern = [0, 2, 1, 3, 2, 1, 3, 2]
        for b in firstBar...lastBar {
            let t0 = Double(b) * bar
            let chord = chords[((b % 4) + 4) % 4]
            // Pad: the chord, slightly detuned pairs, swelling in and out across the bar.
            add(at: t0, length: bar + 0.6) { t in
                let env = min(1, t / 0.6) * min(1, max(0, (bar + 0.6 - t) / 0.9))
                return 0.028 * env * chord.reduce(0) { $0 + sin(2 * .pi * hz($1) * t) + 0.7 * sin(2 * .pi * hz($1) * 1.004 * t) }
            }
            // Electric piano: eighth notes an octave up, each ringing out.
            for step in 0..<8 {
                let f = hz(chord[pattern[step]] + 12)
                let accent = step % 2 == 0 ? 1.0 : 0.75
                add(at: t0 + Double(step) * beat / 2, length: 1.4) { t in
                    let env = min(1, t / 0.004) * exp(-t / 0.42)
                    return 0.075 * accent * env * (sin(2 * .pi * f * t) + 0.28 * sin(4 * .pi * f * t) * exp(-t / 0.15))
                }
            }
            // Bass on one, the and of two, and three.
            for (beatAt, len) in [(0.0, 1.2), (1.5, 0.5), (2.0, 1.6)] {
                let f = hz(chord[0] - 12)
                add(at: t0 + beatAt * beat, length: len + 0.3) { t in
                    let env = min(1, t / 0.01) * exp(-t / 0.7) * min(1, max(0, (len + 0.3 - t) / 0.08))
                    return 0.16 * env * (sin(2 * .pi * f * t) + 0.2 * sin(4 * .pi * f * t))
                }
            }
            // Soft drums: kick on one and three, a brushed snare on two and four, closed hats on the eighths.
            for k in [0.0, 2.0] {
                add(at: t0 + k * beat, length: 0.4) { t in
                    let f = 46 + 70 * exp(-t / 0.03)
                    return 0.32 * exp(-t / 0.16) * sin(2 * .pi * f * t)
                }
            }
            for k in [1.0, 3.0] {
                add(at: t0 + k * beat, length: 0.35) { t in 0.055 * exp(-t / 0.09) * noise() + 0.03 * exp(-t / 0.05) * sin(2 * .pi * 190 * t) }
            }
            for k in 0..<8 {
                var last = 0.0
                add(at: t0 + Double(k) * beat / 2, length: 0.08) { t in
                    let n = noise(), v = n - last
                    last = n
                    return (k % 2 == 1 ? 0.022 : 0.012) * exp(-t / 0.025) * v
                }
            }
        }
        let peak = out.map(abs).max() ?? 1
        return out.map { Float(tanh($0 / max(peak, 1e-9) * 1.2) / tanh(1.2) * 0.3) }
    }

    // MARK: Mixing

    struct Track {
        var samples: [Float]
        mutating func add(_ s: [Float], at seconds: Double, gain: Float = 1) {
            let first = Int((seconds * DemoAudio.rate).rounded())
            for (k, v) in s.enumerated() {
                let i = first + k
                if i < 0 { continue }
                if i >= samples.count { break }
                samples[i] += v * gain
            }
        }
    }

    /// Writes mono 32-bit float samples at 48 kHz to a WAV file.
    static func write(_ samples: [Float], to url: URL) throws {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
        try file.write(from: buffer)
    }
}
