import AVFoundation
import Foundation

/// The chime before each message: two soft bell notes rising a fourth, E5 then A5, about a second long.
/// Drawn from sine partials here in code, so the sound is our own and ships inside the binary.
@MainActor
enum Chime {
    static let sampleRate = 44_100.0

    /// 16-bit mono WAV bytes.
    static let wav: Data = {
        let notes: [(start: Double, freq: Double, gain: Double)] = [(0, 659.26, 0.55), (0.17, 880.0, 0.62)]
        // Bell-like partials: the fundamental, a soft octave, and a faint inharmonic shimmer.
        let partials: [(ratio: Double, gain: Double, decay: Double)] = [(1, 1, 0.42), (2, 0.22, 0.22), (2.76, 0.06, 0.12)]
        let length = 1.15
        let count = Int(length * sampleRate)
        var samples = [Double](repeating: 0, count: count)
        for note in notes {
            let first = Int(note.start * sampleRate)
            for i in first..<count {
                let t = Double(i - first) / sampleRate
                let attack = min(1, t / 0.006)
                var v = 0.0
                for p in partials {
                    v += p.gain * exp(-t / p.decay) * sin(2 * .pi * note.freq * p.ratio * t)
                }
                samples[i] += note.gain * attack * v
            }
        }
        // Fade the tail so it ends in silence, then leave headroom.
        let fade = Int(0.12 * sampleRate)
        for i in 0..<fade { samples[count - 1 - i] *= Double(i) / Double(fade) }
        let peak = samples.map(abs).max() ?? 1
        let pcm = samples.map { Int16(($0 / peak) * 0.7 * Double(Int16.max)) }

        var data = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(pcm.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36) + bytes)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(sampleRate)); put(UInt32(sampleRate * 2)); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(bytes)
        for s in pcm { put(s) }
        return data
    }()

    private static var player: AVAudioPlayer?

    /// Plays the chime and returns once it has finished, or at once if it can't play.
    static func play() async {
        guard let p = try? AVAudioPlayer(data: wav) else { return }
        player = p
        p.prepareToPlay()
        guard p.play() else { return }
        try? await Task.sleep(for: .seconds(p.duration))
        if player === p { player = nil }
    }

    static func stop() {
        player?.stop()
        player = nil
    }
}
