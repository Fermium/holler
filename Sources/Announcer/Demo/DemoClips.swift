//
//  DemoClips.swift
//
//  Demo video clips for marketing, rendered offscreen: nothing on the screen is captured and nothing plays out loud.
//  Each frame draws the app's own OverlayView with ImageRenderer from a scripted model, on a mock desktop (the one
//  from the State of the Notch renderer). The Settings clip draws the real Settings window, parked off every display
//  as --snapshots does. The timing follows Announcer.run: the media pause and its 350 ms wait, the overlay's fade and
//  three flashes, the chime, then the voice, the 10 second default, the 250 ms between queued messages and the resume.
//  The sound is the app's own: the chime from ChimeSynth and the voice from Kokoro, streamed as the app streams it
//  and timed on this Mac, mixed into the clip instead of played.
//
//      <app>/Contents/MacOS/<name> --demo-clips <dir>
//
//  Environment: DEMO_ONLY (comma separated clip names), DEMO_FPS (60), DEMO_CLOSEUP (1: also the close-ups),
//  DEMO_PREVIEW (seconds between PNG stills; no video), FFMPEG (path to ffmpeg).
//  scripts/render-demo.sh wraps this with the power check, nice and the build.
//

import AnnouncerCore
import AppKit
import KokoroCoreML
import SwiftUI

@MainActor
enum DemoClips {
    /// The mock screen in points, 16:10, rendered at 2x: 2560 x 1600.
    nonisolated static let screen = CGSize(width: 1280, height: 800)
    nonisolated static let output = CGSize(width: 2560, height: 1600)
    static let menuBarHeight: CGFloat = 32

    struct Camera {
        var name: String
        /// The part of the screen shown, in points, origin top left. Always 16:10.
        var rect: CGRect
        var scale: CGFloat { DemoClips.output.width / rect.width }
    }
    static let full = Camera(name: "", rect: CGRect(origin: .zero, size: screen))

    static var env: [String: String] { ProcessInfo.processInfo.environment }

    static func run(args: [String]) -> Bool {
        guard let i = args.firstIndex(of: "--demo-clips") else { return false }
        let root = URL(fileURLWithPath: i + 1 < args.count ? args[i + 1] : "demo-clips", isDirectory: true)
        Snapshots.active = true
        // Settings as a new install has them (70% volume, Soft chime, Heart, 10 seconds, flash on), without touching the
        // saved ones: the volatile argument domain is read first and never written.
        let fresh: [String: Any] = ["volume": 70, "showSeconds": 10.0, "flash": true, "speak": true, "pauseMedia": true,
                                    "screens": "all", "chimeSound": "soft", "voice": "kokoro:af_heart"]
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments.merge(fresh) { current, _ in current }
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let only = env["DEMO_ONLY"].map { Set($0.split(separator: ",").map(String.init)) }
        let closeups = env["DEMO_CLOSEUP"] == "1"
        for clip in Clip.all where only?.contains(clip.name) ?? true {
            guard let plan = clip.plan() else { print("\(clip.name): could not prepare"); continue }
            if plan.duration < 6 || plan.duration > 12 { print(String(format: "warning: %@ is %.2f s, outside 6 to 12 s", clip.name, plan.duration)) }
            var cameras = [full]
            if closeups, var c = plan.closeup {
                // Kept on the screen: nothing is drawn past its edges.
                c.origin.x = min(max(0, c.minX), screen.width - c.width)
                c.origin.y = min(max(0, c.minY), screen.height - c.height)
                cameras.append(Camera(name: "-closeup", rect: c))
            }
            for camera in cameras {
                let name = clip.name + camera.name
                print(String(format: "rendering %@, %.2f s", name, plan.duration))
                render(plan, camera: camera, to: root, name: name)
            }
        }
        if env["DEMO_PREVIEW"] == nil {
            let posters = Clip.all.compactMap { clip -> (String, CGImage)? in
                let url = root.appendingPathComponent("posters/\(clip.name).png")
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
                return (clip.name, image)
            }
            if !posters.isEmpty { contactSheet(posters, to: root.appendingPathComponent("contact-sheet.png")) }
        }
        return true
    }

    // MARK: One clip

    private static func render(_ plan: Plan, camera: Camera, to root: URL, name: String) {
        let fps = Double(env["DEMO_FPS"] ?? "60") ?? 60
        let frames = Int((plan.duration * fps).rounded())
        let preview = env["DEMO_PREVIEW"].flatMap(Double.init)
        let stage = Stage(camera: camera, settings: plan.settings)
        let width = Int(output.width), height = Int(output.height)
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        let silent = root.appendingPathComponent(".\(name)-video.mp4")
        let final = root.appendingPathComponent("\(name).mp4")
        var encoder: ClipEncoder?
        if preview == nil { encoder = ClipEncoder(url: plan.audio == nil ? final : silent, width: width, height: height, fps: fps) }
        var poster: CGImage?
        let started = Date()
        for i in 0..<frames {
            let t = Double(i) / fps
            stage.draw(plan.frame(t), time: t, into: ctx)
            if let encoder, let bytes = ctx.data { encoder.write(bytes, count: width * height * 4) }
            if poster == nil, t >= plan.poster { poster = ctx.makeImage() }
            if let preview, i % max(1, Int(preview * fps)) == 0, let image = ctx.makeImage() {
                writePNG(image, to: root.appendingPathComponent("preview/\(name)-\(String(format: "%05.2f", t)).png"))
            }
            if i % Int(fps) == 0 { print(String(format: "  %@ %4.1f s, %.0f ms a frame", name, t, Date().timeIntervalSince(started) * 1000 / Double(i + 1))) }
        }
        encoder?.finish()
        if preview == nil, let audio = plan.audio {
            let wav = root.appendingPathComponent(".\(name)-audio.wav")
            do {
                try DemoAudio.write(audio, to: wav)
                ClipEncoder.mux(video: silent, audio: wav, to: final)
            } catch { print("audio failed: \(error)") }
            try? FileManager.default.removeItem(at: wav)
            try? FileManager.default.removeItem(at: silent)
        }
        if let poster, preview == nil { writePNG(poster, to: root.appendingPathComponent("posters/\(name).png")) }
    }

    static func writePNG(_ image: CGImage, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let rep = NSBitmapImageRep(cgImage: image)
        if let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: url) }
    }

    private static func contactSheet(_ posters: [(String, CGImage)], to url: URL) {
        let columns = 2
        let cell = CGSize(width: 960, height: 600), gap: CGFloat = 28, label: CGFloat = 44
        let rows = (posters.count + columns - 1) / columns
        let width = Int(CGFloat(columns) * cell.width + CGFloat(columns + 1) * gap)
        let height = Int(CGFloat(rows) * (cell.height + label) + CGFloat(rows + 1) * gap)
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(CGColor(gray: 0.1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        for (i, (name, image)) in posters.enumerated() {
            let x = gap + CGFloat(i % columns) * (cell.width + gap)
            let top = gap + CGFloat(i / columns) * (cell.height + label + gap)
            let y = CGFloat(height) - top - cell.height
            ctx.draw(image, in: CGRect(x: x, y: y, width: cell.width, height: cell.height))
            let text = NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 24, weight: .medium), .foregroundColor: NSColor(white: 0.9, alpha: 1)])
            ctx.textPosition = CGPoint(x: x, y: y - 32)
            CTLineDraw(CTLineCreateWithAttributedString(text), ctx)
        }
        if let image = ctx.makeImage() { writePNG(image, to: url) }
    }
}

// MARK: - Easing, as SwiftUI's curves

enum Ease {
    static func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }
    /// A cubic Bézier timing curve from (0, 0) to (1, 1), like SwiftUI's.
    static func bezier(_ x: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Double {
        let x = clamp(x)
        func coord(_ t: Double, _ a: Double, _ b: Double) -> Double { 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t }
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<40 {
            t = (lo + hi) / 2
            if coord(t, x1, x2) < x { lo = t } else { hi = t }
        }
        return coord(t, y1, y2)
    }
    static func easeOut(_ x: Double) -> Double { bezier(x, 0, 0, 0.58, 1) }
    static func easeIn(_ x: Double) -> Double { bezier(x, 0.42, 0, 1, 1) }
    static func easeInOut(_ x: Double) -> Double { bezier(x, 0.42, 0, 0.58, 1) }
    /// A trackpad scroll: quick start, long glide.
    static func scroll(_ x: Double) -> Double { let v = clamp(x); return 1 - pow(1 - v, 3) }

    static func glide(_ t: Double, from a: CGPoint, to b: CGPoint, start: Double, duration: Double) -> CGPoint {
        let k = CGFloat(easeInOut((t - start) / duration))
        return CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
    }
}

// MARK: - What one frame shows

struct DemoFrame {
    struct Overlay {
        var title: String?
        var text: String
        var waiting: Int
        /// The fade in and out, 0 to 1.
        var alpha: Double
        /// The flash, 0 (off) to 1 (amber).
        var pulse: Double
        /// Seconds since it showed, and how long it shows for (nil: until clicked).
        var elapsed: Double
        var total: Double?
    }
    var overlay: Overlay?
    var busy = false
    var cursor: CGPoint?
    var pressed = false
    var terminal: (title: String, lines: [DemoDesktop.Terminal.Line])?
    /// The player: whether it plays, and the position in the track.
    var player: (playing: Bool, position: Double)?
    var settings: SettingsState?
}

struct SettingsState: Hashable {
    /// 0: Sound, 1: Voice, between: the switch.
    var pane: Double
    var chimeScroll: Double = 0
    var voiceScroll: Double = 0
}

// MARK: - The run, as Announcer.run times it

struct DemoMessage {
    var title: String?
    var text: String
    var arrives: Double
    /// nil: the 10 second default runs out. A number: clicked this long after the voice ends.
    var clickAfterVoice: Double?
}

@MainActor
struct DemoRun {
    struct Shown {
        var message: DemoMessage
        var show: Double
        var chimeEnd: Double
        var voice: [(start: Double, samples: [Float])]
        var voiceEnd: Double
        var click: Double?
        /// When the hide starts.
        var hide: Double
    }
    var shown: [Shown] = []
    var pausedAt: Double?
    var resumedAt: Double?
    let messages: [DemoMessage]
    static let showFor = 10.0

    /// `speeches[i]` is what message i says. `media`: something is playing that the app pauses.
    init(_ messages: [DemoMessage], speeches: [DemoAudio.Speech], chimeSeconds: Double, media: Bool) {
        self.messages = messages
        guard let first = messages.first else { return }
        var t = first.arrives
        if media {
            // The pause goes out over Apple Events (about 150 ms here), then the app waits 350 ms for it to take.
            pausedAt = t + 0.15
            t = pausedAt! + 0.35
        }
        for (i, m) in messages.enumerated() {
            t = max(t, m.arrives)
            let show = t
            let chimeEnd = show + chimeSeconds
            var cursor = chimeEnd
            var voice: [(Double, [Float])] = []
            let speech = speeches[i]
            for (k, chunk) in speech.chunks.enumerated() {
                let start = max(cursor, chimeEnd + speech.arrivals[k])
                voice.append((start, chunk))
                cursor = start + Double(chunk.count) / Double(KokoroEngine.sampleRate)
            }
            let voiceEnd = cursor
            // The run loop looks every 100 ms: the hide starts at the first look after the close.
            let closeAt: Double
            var click: Double?
            if let after = m.clickAfterVoice {
                click = voiceEnd + after
                closeAt = click!
            } else {
                closeAt = max(show + Self.showFor, voiceEnd)
            }
            let hide = show + ceil((closeAt - show) / 0.1 - 1e-9) * 0.1
            shown.append(Shown(message: m, show: show, chimeEnd: chimeEnd, voice: voice, voiceEnd: voiceEnd, click: click, hide: hide))
            t = hide + 0.16
            if i + 1 < messages.count, messages[i + 1].arrives <= t { t += 0.25 }
        }
        if media, let last = shown.last {
            // After the last one: 160 ms for the hide, 200 ms, then play over Apple Events.
            resumedAt = last.hide + 0.16 + 0.2 + 0.15
        }
    }

    var end: Double { max(shown.last.map { $0.hide + 0.14 } ?? 0, resumedAt ?? 0) }

    /// The overlay at a time: the fade in and out, the three flashes, the count of waiting messages.
    func overlay(at t: Double) -> DemoFrame.Overlay? {
        guard let s = shown.last(where: { $0.show <= t }), t < s.hide + 0.14 else { return nil }
        var alpha = Ease.easeOut((t - s.show) / 0.18)
        if t >= s.hide { alpha *= 1 - Ease.easeIn((t - s.hide) / 0.14) }
        // OverlayController.runFlash: three pulses at 2 a second, on in 80 ms, off at 250 ms over 200 ms.
        var pulse = 0.0
        let dt = t - s.show
        if dt < 1.5 {
            let k = floor(dt / 0.5), local = dt - k * 0.5
            pulse = local < 0.25 ? Ease.easeOut(local / 0.08) : 1 - Ease.easeOut((local - 0.25) / 0.2)
        }
        let index = shown.firstIndex { $0.show == s.show } ?? 0
        let waiting = messages.enumerated().filter { $0.offset > index && $0.element.arrives <= t }.count
        return DemoFrame.Overlay(title: s.message.title, text: s.message.text, waiting: waiting, alpha: alpha, pulse: pulse,
                                 elapsed: dt, total: Self.showFor)
    }

    func busy(at t: Double) -> Bool { shown.contains { $0.show <= t && t < $0.hide + 0.16 } }

    /// The chime and the voice, as the app plays them, on a track of `duration` seconds.
    func sound(duration: Double, chime: [Float]) -> DemoAudio.Track {
        var track = DemoAudio.Track(samples: [Float](repeating: 0, count: Int(duration * DemoAudio.rate)))
        let chime48 = DemoAudio.resample(chime, from: ChimeSynth.sampleRate)
        for s in shown {
            track.add(chime48, at: s.show)
            for v in s.voice { track.add(DemoAudio.resample(v.samples, from: Double(KokoroEngine.sampleRate)), at: v.start) }
        }
        return track
    }
}

// MARK: - The clips

@MainActor
struct Plan {
    var duration: Double
    var poster: Double
    var closeup: CGRect?
    var settings = false
    var audio: [Float]?
    var frame: (Double) -> DemoFrame
}

@MainActor
struct Clip {
    var name: String
    var plan: () -> Plan?

    static var all: [Clip] { [message, musicPause, queue, settings] }

    static let voice = "af_heart"
    private static var engineCache: KokoroEngine?
    static var engine: KokoroEngine? {
        if let engineCache { return engineCache }
        guard let dir = KokoroVoice.modelDirectory, KokoroEngine.isDownloaded(at: dir) else { print("no Kokoro models in the app"); return nil }
        engineCache = try? KokoroEngine(modelDirectory: dir)
        return engineCache
    }

    static func speeches(_ messages: [DemoMessage]) -> [DemoAudio.Speech]? {
        guard let engine else { return nil }
        return messages.map { m in
            let s = DemoAudio.speech(m.text, voice: voice, engine: engine)
            print(String(format: "  voice: \"%@\", %d chunks, first after %.2f s, %.2f s of speech", m.text, s.chunks.count, s.arrivals.first ?? 0,
                         Double(s.chunks.reduce(0) { $0 + $1.count }) / Double(KokoroEngine.sampleRate)))
            return s
        }
    }

    static var chime: [Float] { ChimeSynth.render(ChimeCatalog.defaultID) ?? [] }
    static var chimeSeconds: Double { Double(chime.count) / ChimeSynth.sampleRate }

    typealias Line = DemoDesktop.Terminal.Line

    /// Log lines that come in one by one; `at[i]` is when line i appears.
    static func lines(_ all: [Line], at times: [Double], _ t: Double) -> [Line] {
        Array(all.prefix(times.filter { $0 <= t }.count))
    }

    static let buildLog: [Line] = [
        Line(text: "$ agent run \"fix the refund rounding and run the tests\"", tone: .prompt),
        Line(text: "  Editing src/payments/refunds.ts", tone: .dim),
        Line(text: "  Editing src/payments/rounding.ts", tone: .dim),
        Line(text: "  Building…", tone: .dim),
        Line(text: "  checkout   48 passed", tone: .good),
        Line(text: "  accounts   31 passed", tone: .good),
        Line(text: "  payments   22 passed, 3 failed", tone: .bad),
        Line(text: "  Build finished in 2 min 14 s", tone: .plain),
    ]
    static let buildTimes: [Double] = [-9, -8, -7, -6, -0.9, -0.6, -0.3, -0.05]

    /// The pointer gliding onto the card, a click, and staying there.
    static func click(_ t: Double, at click: Double, from rest: CGPoint, to target: CGPoint) -> (CGPoint, Bool) {
        let p = Ease.glide(t, from: rest, to: target, start: click - 0.95, duration: 0.8)
        return (p, t > click - 0.06 && t < click + 0.07)
    }

    // 1. A message arrives on a quiet desktop and runs its 10 seconds.
    static var message: Clip {
        Clip(name: "message") {
            let arrive = 0.8
            let m = DemoMessage(title: "Claude Code", text: "Build finished. Three tests failed in the payments module", arrives: arrive)
            guard let speeches = speeches([m]) else { return nil }
            let run = DemoRun([m], speeches: speeches, chimeSeconds: chimeSeconds, media: false)
            let duration = run.end + 0.8
            let audio = run.sound(duration: duration, chime: chime).samples
            let rest = CGPoint(x: 1010, y: 330)
            return Plan(duration: duration, poster: arrive + 0.16, audio: fades(audio)) { t in
                var f = DemoFrame()
                f.terminal = ("refunds · agent", lines(buildLog, at: buildTimes.map { $0 + arrive }, t))
                f.overlay = run.overlay(at: t)
                f.busy = run.busy(at: t)
                f.cursor = rest
                return f
            }
        }
    }

    // 2. Music plays; a message pauses it and it carries on after the click.
    static var musicPause: Clip {
        Clip(name: "music-pause") {
            let arrive = 1.6
            let m = DemoMessage(title: "Claude Code", text: "The database migration finished without errors", arrives: arrive, clickAfterVoice: 0.7)
            guard let speeches = speeches([m]) else { return nil }
            let run = DemoRun([m], speeches: speeches, chimeSeconds: chimeSeconds, media: true)
            let duration = run.end + 1.7
            let paused = run.pausedAt!, resumed = run.resumedAt!
            let songStart = 72.0
            func position(_ t: Double) -> Double { t < paused ? songStart + t : t < resumed ? songStart + paused : songStart + paused + (t - resumed) }
            // The music: plays, stops at the pause (a 60 ms fade, no click), carries on from the same place.
            let song = DemoAudio.music(from: songStart, seconds: duration + 0.5)
            var track = run.sound(duration: duration, chime: chime)
            let fade = Int(0.06 * DemoAudio.rate)
            let pauseIndex = Int(paused * DemoAudio.rate), resumeIndex = Int(resumed * DemoAudio.rate)
            for i in 0..<track.samples.count {
                var v: Float = 0
                if i < pauseIndex + fade {
                    v = song[i] * Float(min(1, Double(pauseIndex + fade - i) / Double(fade)))
                } else if i >= resumeIndex {
                    let j = pauseIndex + (i - resumeIndex)
                    if j < song.count { v = song[j] * Float(min(1, Double(i - resumeIndex) / Double(fade))) }
                }
                track.samples[i] += v
            }
            let log: [Line] = [
                Line(text: "$ agent run \"add the refunds table and migrate staging\"", tone: .prompt),
                Line(text: "  Writing migrations/0042_add_refunds.sql", tone: .dim),
                Line(text: "  Applying 0042_add_refunds to staging", tone: .dim),
                Line(text: "  0042_add_refunds   applied in 1.8 s", tone: .good),
                Line(text: "  Checking constraints   all good", tone: .good),
                Line(text: "  Migration finished, no errors", tone: .plain),
            ]
            let times = [-9, -8, -7, -0.8, -0.4, -0.05].map { $0 + arrive }
            let player = DemoDesktop.playerRect
            let rest = CGPoint(x: 1040, y: 470), target = CGPoint(x: 905, y: 505)
            let closeup = CGRect(x: player.midX - 300, y: player.midY - 187.5 - 40, width: 600, height: 375)
            return Plan(duration: duration, poster: run.shown[0].show + 1.2, closeup: closeup, audio: fades(track.samples)) { t in
                var f = DemoFrame()
                f.terminal = ("staging · agent", lines(log, at: times, t))
                f.overlay = run.overlay(at: t)
                f.busy = run.busy(at: t)
                f.player = (t < paused || t >= resumed, position(t))
                (f.cursor, f.pressed) = click(t, at: run.shown[0].click!, from: rest, to: target)
                return f
            }
        }
    }

    // 3. Two messages, one after the other: the second waits ("1 more") and follows the first.
    static var queue: Clip {
        Clip(name: "queue") {
            let a = DemoMessage(title: "Claude Code", text: "Build finished. Three tests failed in the payments module", arrives: 0.5, clickAfterVoice: 0.4)
            let b = DemoMessage(title: "Release agent", text: "The staging deploy is live", arrives: 1.6, clickAfterVoice: 0.45)
            guard let speeches = speeches([a, b]) else { return nil }
            let run = DemoRun([a, b], speeches: speeches, chimeSeconds: chimeSeconds, media: false)
            let duration = run.end + 0.8
            let audio = run.sound(duration: duration, chime: chime).samples
            let rest = CGPoint(x: 1010, y: 330), target = CGPoint(x: 905, y: 505)
            return Plan(duration: duration, poster: 2.4, audio: fades(audio)) { t in
                var f = DemoFrame()
                f.terminal = ("refunds · agent", lines(buildLog, at: buildTimes.map { $0 + a.arrives }, t))
                f.overlay = run.overlay(at: t)
                f.busy = run.busy(at: t)
                let first = run.shown[0].click!, second = run.shown[1].click!
                if t < first + 0.5 { (f.cursor, f.pressed) = click(t, at: first, from: rest, to: target) }
                else { (f.cursor, f.pressed) = click(t, at: second, from: target, to: CGPoint(x: 860, y: 520)) }
                return f
            }
        }
    }

    // 4. Settings: the Sound pane and its chimes, then the Voice pane and its voices.
    static var settings: Clip {
        Clip(name: "settings") {
            guard SettingsShots.prepare() else { return nil }
            let w = SettingsShots.window
            let voiceTab = CGPoint(x: w.minX + SettingsShots.voiceTabX, y: w.minY + 46)
            let chimeList = CGPoint(x: w.minX + 250, y: w.minY + SettingsShots.chimeListY)
            let voiceList = CGPoint(x: w.minX + 250, y: w.minY + SettingsShots.voiceListY)
            let rest = CGPoint(x: 1060, y: 640)
            let chimeMax = SettingsShots.chimeScrollMax, voiceMax = min(SettingsShots.voiceScrollMax, 360)
            let closeup = CGRect(x: w.midX - 520, y: max(0, w.minY - 20), width: 1040, height: 650)
            return Plan(duration: 10.4, poster: 6.2, closeup: closeup, settings: true) { t in
                var f = DemoFrame()
                f.terminal = ("refunds · agent", buildLog)
                var s = SettingsState(pane: 0)
                s.chimeScroll = chimeMax * (Ease.scroll((t - 1.3) / 1.3) - Ease.scroll((t - 3.0) / 1.0))
                s.pane = Ease.easeInOut((t - 4.45) / 0.3)
                s.voiceScroll = voiceMax * (Ease.scroll((t - 5.6) / 1.6) - Ease.scroll((t - 7.8) / 1.2))
                f.settings = s
                if t < 1.2 { f.cursor = Ease.glide(t, from: rest, to: chimeList, start: 0.3, duration: 0.8) }
                else if t < 4.4 { f.cursor = Ease.glide(t, from: chimeList, to: voiceTab, start: 3.4, duration: 0.85) }
                else { f.cursor = Ease.glide(t, from: voiceTab, to: voiceList, start: 4.7, duration: 0.7) }
                f.pressed = t > 4.32 && t < 4.45
                return f
            }
        }
    }

    /// 250 ms in and out at the ends of the track, so a clip starts and ends clean.
    static func fades(_ s: [Float]) -> [Float] {
        var s = s
        let n = min(s.count / 2, Int(0.25 * DemoAudio.rate))
        for i in 0..<n {
            let k = Float(i) / Float(n)
            s[i] *= k
            s[s.count - 1 - i] *= k
        }
        return s
    }
}

// MARK: - Drawing a frame

@MainActor
final class Stage {
    let camera: DemoClips.Camera
    let scale: CGFloat
    private let wallpaper: CGImage?
    private var menuBars: [Bool: CGImage] = [:]
    private var terminals: [Int: CGImage] = [:]
    private let model = OverlayModel()

    init(camera: DemoClips.Camera, settings: Bool) {
        self.camera = camera
        scale = camera.scale
        wallpaper = DemoDesktop.wallpaper(screen: DemoClips.screen, camera: camera.rect, output: DemoClips.output)
        if settings { SettingsShots.scale = scale }
    }

    /// Renders a view laid out at `rect` on the screen, only the part the camera shows.
    func render(_ view: some View, at rect: CGRect) -> (CGImage, CGRect)? {
        let visible = rect.intersection(camera.rect)
        guard !visible.isNull, visible.width > 0.5, visible.height > 0.5 else { return nil }
        let content = view
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX - visible.minX, y: rect.minY - visible.minY)
            .frame(width: visible.width, height: visible.height, alignment: .topLeading)
            .clipped()
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: content)
        renderer.scale = scale
        renderer.proposedSize = ProposedViewSize(visible.size)
        renderer.isOpaque = false
        guard let image = renderer.cgImage else { return nil }
        return (image, visible)
    }

    /// Draws an image sized in points at a rect in screen points, origin top left.
    private func draw(_ image: CGImage?, at rect: CGRect, in ctx: CGContext, alpha: CGFloat = 1) {
        guard let image else { return }
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.draw(image, in: pixels(rect))
        ctx.restoreGState()
    }

    private func pixels(_ rect: CGRect) -> CGRect {
        CGRect(x: (rect.minX - camera.rect.minX) * scale, y: DemoClips.output.height - (rect.maxY - camera.rect.minY) * scale,
               width: rect.width * scale, height: rect.height * scale)
    }

    func draw(_ f: DemoFrame, time: Double, into ctx: CGContext) {
        let screen = DemoClips.screen
        ctx.interpolationQuality = .high
        ctx.setBlendMode(.normal)
        draw(wallpaper, at: CGRect(origin: .zero, size: screen), in: ctx)
        if let terminal = f.terminal {
            let rect = DemoDesktop.terminalRect
            if terminals[terminal.lines.count] == nil {
                terminals[terminal.lines.count] = render(DemoDesktop.Terminal(title: terminal.title, lines: terminal.lines, size: rect.size), at: rect)?.0
            }
            drawShadow(for: rect, radius: 14, in: ctx)
            draw(terminals[terminal.lines.count], at: rect.intersection(camera.rect), in: ctx)
        }
        if let player = f.player {
            let rect = DemoDesktop.playerRect
            drawShadow(for: rect, radius: 16, in: ctx)
            if let (image, visible) = render(DemoDesktop.Player(playing: player.playing, position: player.position, time: time, size: rect.size), at: rect) {
                draw(image, at: visible, in: ctx)
            }
        }
        if let s = f.settings { drawSettings(s, in: ctx) }
        let barRect = CGRect(x: 0, y: 0, width: screen.width, height: DemoClips.menuBarHeight)
        if menuBars[f.busy] == nil { menuBars[f.busy] = render(DemoDesktop.MenuBar(busy: f.busy), at: barRect)?.0 }
        if let bar = menuBars[f.busy] { draw(bar, at: barRect.intersection(camera.rect), in: ctx) }
        if let o = f.overlay, o.alpha > 0.001 { drawOverlay(o, in: ctx) }
        if let p = f.cursor { drawCursor(at: p, pressed: f.pressed, in: ctx) }
    }

    /// The app's OverlayView over the whole screen, from the model the controller would set.
    private func overlayImage(_ o: DemoFrame.Overlay, pulse: Bool) -> (CGImage, CGRect)? {
        model.title = o.title
        model.text = o.text
        model.waiting = o.waiting
        model.visible = true
        model.flash = pulse
        model.pulse = pulse
        model.flashDone = !pulse
        let now = Date()
        model.startedAt = now.addingTimeInterval(-o.elapsed)
        model.closesAt = o.total.map { model.startedAt.addingTimeInterval($0) }
        return render(OverlayView(model: model, size: DemoClips.screen, reduceMotion: false), at: CGRect(origin: .zero, size: DemoClips.screen))
    }

    private func drawOverlay(_ o: DemoFrame.Overlay, in ctx: CGContext) {
        let alpha = CGFloat(o.alpha)
        if o.pulse < 0.001 || o.pulse > 0.999 {
            if let (image, visible) = overlayImage(o, pulse: o.pulse > 0.5) { draw(image, at: visible, in: ctx, alpha: alpha) }
            return
        }
        // Between flash states: an exact cross-fade of the two, then the fade on top.
        guard let (plain, visible) = overlayImage(o, pulse: false), let (lit, _) = overlayImage(o, pulse: true),
              let mix = CGContext(data: nil, width: plain.width, height: plain.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        let r = CGRect(x: 0, y: 0, width: plain.width, height: plain.height)
        mix.setAlpha(CGFloat(1 - o.pulse)); mix.draw(plain, in: r)
        mix.setBlendMode(.plusLighter)
        mix.setAlpha(CGFloat(o.pulse)); mix.draw(lit, in: r)
        draw(mix.makeImage(), at: visible, in: ctx, alpha: alpha)
    }

    private func drawSettings(_ s: SettingsState, in ctx: CGContext) {
        let top = SettingsShots.window.origin
        let a = SettingsShots.image(pane: 0, chimeScroll: s.chimeScroll, voiceScroll: 0)
        let b = s.pane > 0.001 ? SettingsShots.image(pane: 1, chimeScroll: 0, voiceScroll: s.voiceScroll) : nil
        // The window resizes from the top left as the pane changes, as NSTabViewController does, and the panes cross-fade.
        let ha = a.map { CGFloat($0.height) / SettingsShots.scale } ?? 0, hb = b.map { CGFloat($0.height) / SettingsShots.scale } ?? ha
        let w = a.map { CGFloat($0.width) / SettingsShots.scale } ?? 0
        let h = ha + (hb - ha) * CGFloat(s.pane)
        let rect = CGRect(x: top.x, y: top.y, width: w, height: h)
        drawShadow(for: rect, radius: 26, in: ctx)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: pixels(rect), cornerWidth: 26 * scale, cornerHeight: 26 * scale, transform: nil))
        ctx.clip()
        if let a { draw(a, at: CGRect(x: top.x, y: top.y, width: w, height: ha), in: ctx, alpha: 1) }
        if let b { draw(b, at: CGRect(x: top.x, y: top.y, width: w, height: hb), in: ctx, alpha: CGFloat(s.pane)) }
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: pixels(rect).insetBy(dx: 0.5, dy: 0.5), cornerWidth: 26 * scale, cornerHeight: 26 * scale, transform: nil))
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.18))
        ctx.setLineWidth(1)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawShadow(for rect: CGRect, radius: CGFloat, in ctx: CGContext) {
        let r = pixels(rect)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 40 * scale, color: CGColor(gray: 0, alpha: 0.45))
        ctx.setFillColor(CGColor(gray: 0.1, alpha: 1))
        ctx.addPath(CGPath(roundedRect: r.insetBy(dx: 2 * scale, dy: 2 * scale), cornerWidth: radius * scale, cornerHeight: radius * scale, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// The standard arrow pointer: black with a white edge, tip at `p`.
    private func drawCursor(at p: CGPoint, pressed: Bool, in ctx: CGContext) {
        let s = scale * (pressed ? 0.92 : 1)
        let tip = CGPoint(x: (p.x - camera.rect.minX) * scale, y: DemoClips.output.height - (p.y - camera.rect.minY) * scale)
        let points: [CGPoint] = [(0, 0), (0, 17), (4.2, 13.1), (7.1, 19.6), (9.8, 18.4), (7, 12.1), (12.4, 12.1)].map { CGPoint(x: $0.0, y: $0.1) }
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: tip.x + $0.x * s, y: tip.y - $0.y * s) })
        path.closeSubpath()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1.5 * scale), blur: 3 * scale, color: CGColor(gray: 0, alpha: 0.4))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.addPath(path); ctx.setLineWidth(3 * s); ctx.setStrokeColor(CGColor(gray: 1, alpha: 1)); ctx.setLineJoin(.round)
        ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.addPath(path); ctx.fillPath()
    }
}

// MARK: - The Settings window, off every display

/// The real Settings window (Snapshots.settingsWindow), parked far off any display like --snapshots and drawn
/// with cacheDisplay; nothing shows on the screen. Scrolling sets the lists' clip views and draws again.
@MainActor
enum SettingsShots {
    static var scale: CGFloat = 2
    static var window = CGRect.zero
    static var voiceTabX: CGFloat = 0
    static var chimeListY: CGFloat = 0, voiceListY: CGFloat = 0
    static var chimeScrollMax: CGFloat = 0, voiceScrollMax: CGFloat = 0
    private static var nsWindow: NSWindow?
    private static var pane = -1
    private static var cache: [String: CGImage] = [:]

    private final class ShotWindow: NSWindow {
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        @objc func _hasActiveAppearance() -> Bool { true }
        @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }
        @objc func _hasKeyAppearance() -> Bool { true }
        @objc func _hasActiveControls() -> Bool { true }
        @objc func hasKeyAppearance() -> Bool { true }
    }

    /// Builds the window on the Sound pane and measures where the tab and lists are.
    static func prepare() -> Bool {
        if nsWindow != nil { return true }
        // Voice previews come from Kokoro; without them the preview buttons draw disabled.
        KokoroVoice.shared.load()
        let until = Date().addingTimeInterval(90)
        while KokoroVoice.shared.previews.count < KokoroVoice.shared.voices.count, Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        // The window Snapshots.settingsWindow builds, as a ShotWindow from the start, so it draws as the key window.
        let built = Snapshots.settingsWindow(selecting: 1)
        guard let tabs = built.contentViewController else { return false }
        built.contentViewController = nil
        let w = ShotWindow(contentViewController: tabs)
        w.styleMask = built.styleMask
        w.toolbarStyle = built.toolbarStyle
        w.initialFirstResponder = built.initialFirstResponder
        w.appearance = NSAppearance(named: .darkAqua)
        w.isReleasedWhenClosed = false
        w.animationBehavior = .none
        nsWindow = w
        select(1)
        guard let sound = w.contentView?.superview?.bounds.size else { return false }
        window = CGRect(x: ((DemoClips.screen.width - sound.width) / 2).rounded(), y: 74, width: sound.width, height: sound.height)
        // The toolbar's Voice tab: the third of five, centred in the toolbar.
        voiceTabX = sound.width / 2
        chimeBase = offset(height: 252)
        if let (y, max) = list(height: 252) { chimeListY = y; chimeScrollMax = max }
        select(2)
        voiceBase = offset(height: 392)
        if let (y, max) = list(height: 392) { voiceListY = y; voiceScrollMax = max }
        select(1)
        print(String(format: "  settings window %.0f x %.0f, chime list at %.0f (scrolls %.0f), voice list at %.0f (scrolls %.0f)",
                     sound.width, sound.height, chimeListY, chimeScrollMax, voiceListY, voiceScrollMax))
        return true
    }

    private static func select(_ index: Int) {
        guard let w = nsWindow, let tabs = w.contentViewController as? NSTabViewController else { return }
        // A pane change settles for half a second (the tab switch and the window's resize); otherwise it only redraws.
        if pane != index {
            tabs.selectedTabViewItemIndex = index
            pane = index
            w.setFrameTopLeftPoint(NSPoint(x: -20_000, y: -10_000))
            w.orderFrontRegardless()
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            w.setFrameTopLeftPoint(NSPoint(x: -20_000, y: -10_000))
        }
        w.contentView?.layoutSubtreeIfNeeded()
        w.displayIfNeeded()
    }

    private static func scrollViews() -> [NSScrollView] {
        guard let root = nsWindow?.contentView else { return [] }
        var found: [NSScrollView] = []
        func walk(_ v: NSView) {
            if let s = v as? NSScrollView { found.append(s) }
            v.subviews.forEach(walk)
        }
        walk(root)
        return found
    }

    /// The list's scroll view: the one of about this height. Returns its middle in window points from the top, and how far it scrolls.
    private static func list(height: CGFloat) -> (CGFloat, CGFloat)? {
        guard let w = nsWindow, let frameView = w.contentView?.superview,
              let s = scrollViews().min(by: { abs($0.frame.height - height) < abs($1.frame.height - height) }),
              abs(s.frame.height - height) < 40, let doc = s.documentView else { return nil }
        let r = s.convert(s.bounds, to: frameView)
        let y = frameView.isFlipped ? r.midY : frameView.bounds.height - r.midY
        return (y, max(0, doc.frame.height - s.contentView.bounds.height - s.contentView.bounds.minY))
    }

    /// Where a list sits when its pane opens (it scrolls the chosen row into view), so scrolling starts from there.
    private static func offset(height: CGFloat) -> CGFloat {
        scrollViews().min(by: { abs($0.frame.height - height) < abs($1.frame.height - height) })?.contentView.bounds.minY ?? 0
    }
    static var chimeBase: CGFloat = 0, voiceBase: CGFloat = 0

    private static func scroll(height: CGFloat, to y: CGFloat) {
        guard let s = scrollViews().min(by: { abs($0.frame.height - height) < abs($1.frame.height - height) }) else { return }
        s.contentView.scroll(to: NSPoint(x: 0, y: y))
        s.reflectScrolledClipView(s.contentView)
        s.displayIfNeeded()
    }

    /// The window on a pane (0: Sound, 1: Voice) with its list scrolled, at the camera's scale.
    static func image(pane index: Int, chimeScroll: Double, voiceScroll: Double) -> CGImage? {
        let key = "\(index)-\(Int((chimeScroll * 4).rounded()))-\(Int((voiceScroll * 4).rounded()))-\(scale)"
        if let hit = cache[key] { return hit }
        select(index == 0 ? 1 : 2)
        if index == 0 { scroll(height: 252, to: chimeBase + CGFloat(chimeScroll)) } else { scroll(height: 392, to: voiceBase + CGFloat(voiceScroll)) }
        guard let w = nsWindow, let view = w.contentView?.superview else { return nil }
        w.displayIfNeeded()
        let bounds = view.bounds
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * scale), pixelsHigh: Int(bounds.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = bounds.size
        view.cacheDisplay(in: bounds, to: rep)
        guard let image = rep.cgImage else { return nil }
        if cache.count > 40 { cache.removeAll() }
        cache[key] = image
        return image
    }
}

// MARK: - Encoding

/// Raw BGRA frames into ffmpeg: H.264 MP4, then the sound muxed in.
final class ClipEncoder {
    private let process = Process()
    private let pipe = Pipe()

    static var ffmpeg: String {
        ProcessInfo.processInfo.environment["FFMPEG"]
            ?? ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first { FileManager.default.isExecutableFile(atPath: $0) } ?? "ffmpeg"
    }

    init?(url: URL, width: Int, height: Int, fps: Double) {
        process.executableURL = URL(fileURLWithPath: Self.ffmpeg)
        process.arguments = ["-hide_banner", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(width)x\(height)", "-r", "\(Int(fps))", "-i", "-",
                             "-vf", "scale=out_color_matrix=bt709:out_range=tv", "-c:v", "libx264", "-preset", "slow", "-crf", "14", "-pix_fmt", "yuv420p",
                             "-profile:v", "high", "-movflags", "+faststart",
                             "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", url.path]
        process.standardInput = pipe
        do { try process.run() } catch { print("ffmpeg did not start: \(error)"); return nil }
    }

    func write(_ bytes: UnsafeMutableRawPointer, count: Int) {
        pipe.fileHandleForWriting.write(Data(bytesNoCopy: bytes, count: count, deallocator: .none))
    }

    func finish() {
        try? pipe.fileHandleForWriting.close()
        process.waitUntilExit()
    }

    /// The video with the sound as AAC stereo, cut to the video's length.
    static func mux(video: URL, audio: URL, to out: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: ffmpeg)
        p.arguments = ["-hide_banner", "-loglevel", "error", "-y", "-i", video.path, "-i", audio.path, "-map", "0:v", "-map", "1:a",
                       "-c:v", "copy", "-c:a", "aac", "-b:a", "256k", "-ar", "48000", "-ac", "2", "-shortest", "-movflags", "+faststart", out.path]
        try? p.run()
        p.waitUntilExit()
    }
}
