import AppKit
import CoreAudio
import Foundation

/// Pauses what's playing before a message and resumes it after, only what was playing.
///
/// Music and Spotify: asked over Apple Events, which tell exactly whether they play (macOS asks once for each).
/// Browsers and other players: CoreAudio says which apps are sending sound right now; when one of them is,
/// the system's Now Playing pause goes out, and play goes out afterwards.
@MainActor
final class MediaPauser {
    struct Paused: Equatable {
        var scripted: [String] = []
        var nowPlaying = false
        var isEmpty: Bool { scripted.isEmpty && !nowPlaying }
    }

    static let scriptedPlayers = ["com.apple.Music", "com.spotify.client"]
    /// Apps whose sound means something is playing. Prefixes, so helpers like com.google.Chrome.helper count.
    static let mediaApps = [
        "com.apple.Safari", "com.apple.WebKit", "com.google.Chrome", "company.thebrowser", "org.mozilla.firefox",
        "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi", "com.operasoftware", "app.zen-browser",
        "com.apple.podcasts", "com.apple.TV", "com.apple.QuickTimePlayerX", "com.colliderli.iina", "org.videolan.vlc",
    ]

    /// Pauses what plays and says what to resume.
    func pause() async -> Paused {
        var paused = Paused()
        for id in Self.scriptedPlayers where !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            let result = await Self.osascript("tell application id \"\(id)\"\nif player state is playing then\npause\nreturn \"paused\"\nend if\nend tell")
            if result == "paused" { paused.scripted.append(id) }
        }
        let sounding = Self.appsSendingSound()
        let media = sounding.filter { id in Self.mediaApps.contains { id.hasPrefix($0) } }
        if !media.isEmpty, NowPlaying.send(.pause) {
            paused.nowPlaying = true
            Log.info(.audio, "paused now playing (\(media.sorted().joined(separator: ", ")))")
        }
        if !paused.scripted.isEmpty { Log.info(.audio, "paused \(paused.scripted.joined(separator: ", "))") }
        return paused
    }

    func resume(_ paused: Paused) async {
        if paused.nowPlaying, NowPlaying.send(.play) { Log.info(.audio, "resumed now playing") }
        for id in paused.scripted {
            _ = await Self.osascript("tell application id \"\(id)\" to play")
            Log.info(.audio, "resumed \(id)")
        }
    }

    /// Runs an AppleScript in osascript, so a slow app or a permission prompt never blocks the main thread.
    nonisolated static func osascript(_ source: String) async -> String? {
        await withCheckedContinuation { done in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", source]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            p.terminationHandler = { proc in
                let data = out.fileHandleForReading.readDataToEndOfFile()
                let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                done.resume(returning: proc.terminationStatus == 0 ? text : nil)
            }
            do {
                try p.run()
            } catch {
                done.resume(returning: nil)
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 8) { if p.isRunning { p.terminate() } }
        }
    }

    /// Bundle ids of the apps sending sound to an output right now, this app left out.
    nonisolated static func appsSendingSound() -> Set<String> {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &objects) == noErr else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        var found = Set<String>()
        for object in objects {
            var running = UInt32(0)
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            var runningAddress = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningOutput,
                                                            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(object, &runningAddress, 0, nil, &runningSize, &running) == noErr, running != 0 else { continue }
            var pid = pid_t(0)
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            var pidAddress = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID,
                                                        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            if AudioObjectGetPropertyData(object, &pidAddress, 0, nil, &pidSize, &pid) == noErr, pid == me { continue }
            var bundle: Unmanaged<CFString>?
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var bundleAddress = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID,
                                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            if AudioObjectGetPropertyData(object, &bundleAddress, 0, nil, &bundleSize, &bundle) == noErr, let id = bundle?.takeRetainedValue() {
                found.insert(id as String)
            }
        }
        return found
    }
}

/// The system's Now Playing commands, the same ones the keyboard's play key sends.
/// MediaRemote is private, so it loads at run time and does nothing if it's missing.
enum NowPlaying {
    enum Command: UInt32 {
        case play = 0
        case pause = 1
    }

    private typealias Send = @convention(c) (UInt32, CFDictionary?) -> Bool

    nonisolated(unsafe) private static let sendCommand: Send? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY),
              let symbol = dlsym(handle, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(symbol, to: Send.self)
    }()

    static var isAvailable: Bool { sendCommand != nil }

    @discardableResult
    static func send(_ command: Command) -> Bool {
        sendCommand?(command.rawValue, nil) ?? false
    }
}
