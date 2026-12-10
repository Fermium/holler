import Foundation

/// A sound that plays before a message: none, one of ours, or a macOS alert sound.
public struct ChimeInfo: Sendable, Equatable, Hashable {
    public enum Source: String, Sendable {
        case none
        /// Made by the app, in ChimeSynth: no files, no licences.
        case original
        /// An alert sound from /System/Library/Sounds, read at run time and never copied.
        case macos
    }

    public var id: String
    public var name: String
    public var source: Source

    public init(id: String, name: String, source: Source) {
        self.id = id
        self.name = name
        self.source = source
    }

    /// Ours read plainly, macOS sounds say where they come from: "Bell", "Glass (macOS)".
    public var displayName: String { source == .macos ? "\(name) (macOS)" : name }
}

public enum ChimeCatalog {
    public static let none = ChimeInfo(id: "none", name: "None", source: .none)
    /// The chime from the first version, still the default.
    public static let defaultID = "soft"
    public static let originals: [ChimeInfo] = [
        ChimeInfo(id: "soft", name: "Soft", source: .original),
        ChimeInfo(id: "bell", name: "Bell", source: .original),
        ChimeInfo(id: "triple", name: "Triple", source: .original),
        ChimeInfo(id: "gong", name: "Gong", source: .original),
        ChimeInfo(id: "rise", name: "Rise", source: .original),
    ]
    public static let macosPrefix = "macos:"

    /// macOS alert sounds from file names like Glass.aiff, by name.
    public static func system(files: [String]) -> [ChimeInfo] {
        files.compactMap { file -> ChimeInfo? in
            let url = URL(fileURLWithPath: file)
            guard ["aiff", "aif", "caf", "wav", "m4a"].contains(url.pathExtension.lowercased()) else { return nil }
            let name = url.deletingPathExtension().lastPathComponent
            return ChimeInfo(id: macosPrefix + name.lowercased(), name: name, source: .macos)
        }
        .sorted { $0.name < $1.name }
    }

    /// None, then ours, then macOS's.
    public static func all(systemFiles: [String]) -> [ChimeInfo] {
        [none] + originals + system(files: systemFiles)
    }

    /// Finds a chime by id, name or display name, ignoring case: "bell", "Glass", "macos:glass", "Glass (macOS)".
    public static func match(_ query: String, in chimes: [ChimeInfo]) -> ChimeInfo? {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return nil }
        return chimes.first { $0.id == q } ?? chimes.first { $0.displayName.lowercased() == q }
            ?? chimes.first { $0.name.lowercased() == q } ?? chimes.first { $0.id == macosPrefix + q }
    }
}

/// Our chimes, drawn from sine partials and envelopes. Mono samples from -1 to 1 at 44.1 kHz.
public enum ChimeSynth {
    public static let sampleRate = 44_100.0

    struct Strike {
        var start: Double
        var freq: Double
        var gain: Double
        /// (ratio to freq, gain, decay seconds)
        var partials: [(Double, Double, Double)]
        var attack = 0.006
        /// Holds full level this long before decaying; for beeps.
        var hold = 0.0
        /// Cuts the note off this long after it starts; for beeps.
        var length: Double? = nil
        /// Glides from freq to this over glide seconds.
        var glideTo: Double? = nil
        var glide = 0.0
    }

    static let softBell: [(Double, Double, Double)] = [(1, 1, 0.42), (2, 0.22, 0.22), (2.76, 0.06, 0.12)]

    static func strikes(_ id: String) -> (length: Double, strikes: [Strike])? {
        switch id {
        case "soft":
            // Two soft bell notes rising a fourth, E5 then A5.
            return (1.15, [Strike(start: 0, freq: 659.26, gain: 0.55, partials: softBell),
                           Strike(start: 0.17, freq: 880, gain: 0.62, partials: softBell)])
        case "bell":
            // One bright struck bell, C6, with the inharmonic partials of a real bell and a long ring.
            return (1.6, [Strike(start: 0, freq: 1046.5, gain: 1, partials: [(1, 1, 0.9), (2.0, 0.5, 0.5), (2.76, 0.35, 0.35),
                                                                             (5.4, 0.18, 0.15), (8.93, 0.08, 0.08)], attack: 0.002)])
        case "triple":
            // Three short square-ish beeps on A5, quick and insistent.
            let beep: [(Double, Double, Double)] = [(1, 1, 10), (3, 0.3, 10), (5, 0.14, 10)]
            return (0.62, (0..<3).map { i in
                Strike(start: Double(i) * 0.17, freq: 880, gain: 0.8, partials: beep, attack: 0.004, hold: 0.09, length: 0.1)
            })
        case "gong":
            // A low gong on C3, slow attack and spread partials that beat against each other.
            return (2.4, [Strike(start: 0, freq: 130.81, gain: 1, partials: [(1, 1, 1.6), (1.47, 0.6, 1.2), (2.09, 0.5, 1.0),
                                                                             (2.56, 0.35, 0.8), (3.18, 0.25, 0.6), (4.1, 0.15, 0.4)],
                                 attack: 0.03)])
        case "rise":
            // A ping that glides up an octave, G5 to G6, and rings out.
            return (0.9, [Strike(start: 0, freq: 783.99, gain: 0.9, partials: [(1, 1, 0.35), (2, 0.15, 0.2)], attack: 0.004,
                                 glideTo: 1567.98, glide: 0.12)])
        default:
            return nil
        }
    }

    /// The samples for one of our chimes, peaking at 0.7 so it never clips, or nil for an unknown id.
    public static func render(_ id: String) -> [Float]? {
        guard let (length, strikes) = strikes(id) else { return nil }
        let count = Int(length * sampleRate)
        var samples = [Double](repeating: 0, count: count)
        for s in strikes {
            let first = Int(s.start * sampleRate)
            let last = s.length.map { min(count, first + Int($0 * sampleRate)) } ?? count
            var phase = 0.0
            for i in first..<last {
                let t = Double(i - first) / sampleRate
                var f = s.freq
                if let to = s.glideTo, s.glide > 0 { f = s.freq * pow(to / s.freq, min(1, t / s.glide)) }
                phase += 2 * .pi * f / sampleRate
                let attack = min(1, t / s.attack)
                let decayT = max(0, t - s.hold)
                var v = 0.0
                for (ratio, gain, decay) in s.partials { v += gain * exp(-decayT / decay) * sin(phase * ratio) }
                // Beeps end with a 6 ms release so they don't click.
                if let len = s.length { v *= min(1, max(0, (len - t) / 0.006)) }
                samples[i] += s.gain * attack * v
            }
        }
        let fade = min(count, Int(0.12 * sampleRate))
        for i in 0..<fade { samples[count - 1 - i] *= Double(i) / Double(fade) }
        let peak = samples.map(abs).max() ?? 1
        return samples.map { Float($0 / max(peak, 1e-9) * 0.7) }
    }

    /// 16-bit mono WAV bytes.
    public static func wav(_ samples: [Float]) -> Data {
        var data = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36) + bytes)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(sampleRate)); put(UInt32(sampleRate * 2)); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(bytes)
        for s in samples { put(Int16(max(-1, min(1, s)) * Float(Int16.max))) }
        return data
    }

    /// Measurements for checking chimes without listening: length, peak, loudness and pitch.
    public struct Measure: Sendable {
        public var seconds: Double
        public var peak: Float
        public var rms: Float
        /// Zero crossings over the first 100 ms, halved: close to the main pitch for these sounds.
        public var pitch: Double
        /// Separate bursts of sound, counted where the level rises past half its peak.
        public var onsets: Int
    }

    public static func measure(_ s: [Float]) -> Measure {
        let seconds = Double(s.count) / sampleRate
        let peak = s.map(abs).max() ?? 0
        let rms = (s.reduce(0) { $0 + $1 * $1 } / Float(max(1, s.count))).squareRoot()
        let window = Array(s.prefix(Int(0.1 * sampleRate)))
        var crossings = 0
        for i in 1..<max(1, window.count) where (window[i - 1] < 0) != (window[i] < 0) { crossings += 1 }
        let pitch = Double(crossings) / 2 / 0.1
        let step = Int(0.01 * sampleRate)
        var levels: [Float] = []
        var i = 0
        while i < s.count {
            let chunk = s[i..<min(s.count, i + step)]
            levels.append(chunk.map(abs).max() ?? 0)
            i += step
        }
        let top = levels.max() ?? 0
        var onsets = 0
        var above = false
        for l in levels {
            if !above, l > top * 0.5 { onsets += 1; above = true } else if l < top * 0.2 { above = false }
        }
        return Measure(seconds: seconds, peak: peak, rms: rms, pitch: pitch, onsets: onsets)
    }
}
