import AnnouncerCore
import Foundation

/// `--chime-samples <dir>`: writes each of our chimes to a WAV and a line of measurements per chime to
/// chimes.txt, without playing anything, then quits.
enum ChimeBench {
    static func run(args: [String]) -> Bool {
        guard let i = args.firstIndex(of: "--chime-samples") else { return false }
        let dir = URL(fileURLWithPath: i + 1 < args.count ? args[i + 1] : "chimes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var lines: [String] = []
        for c in ChimeCatalog.originals {
            guard let s = ChimeSynth.render(c.id) else { lines.append("\(c.id): no samples"); continue }
            try? ChimeSynth.wav(s).write(to: dir.appendingPathComponent("\(c.id).wav"))
            let m = ChimeSynth.measure(s)
            lines.append(String(format: "%@: %.2f s, peak %.2f, rms %.3f, pitch about %.0f Hz, %d onsets", c.name, m.seconds, m.peak, m.rms, m.pitch, m.onsets))
        }
        try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("chimes.txt"), atomically: true, encoding: .utf8)
        return true
    }
}
