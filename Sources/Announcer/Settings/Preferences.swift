import AnnouncerCore
import Foundation
import SwiftUI

/// What a message gets when it leaves a field out, and where the overlay shows. Stored in UserDefaults.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let defaults = UserDefaults.standard

    enum Displays: String, CaseIterable {
        case active, all
    }

    private enum Key {
        static let volume = "volume", seconds = "showSeconds", untilClicked = "showUntilClicked"
        static let flash = "flash", chime = "chime", speak = "speak", voice = "voice"
        static let pauseMedia = "pauseMedia", displays = "displays"
    }

    /// Output volume while a message plays, 0 to 100. The app raises the volume to this, never lowers it.
    @Published var volume: Int { didSet { defaults.set(volume, forKey: Key.volume) } }
    /// How long the overlay stays; 0 means until clicked.
    @Published var showSeconds: Double { didSet { defaults.set(showSeconds, forKey: Key.seconds) } }
    @Published var flash: Bool { didSet { defaults.set(flash, forKey: Key.flash) } }
    @Published var chime: Bool { didSet { defaults.set(chime, forKey: Key.chime) } }
    @Published var speak: Bool { didSet { defaults.set(speak, forKey: Key.speak) } }
    /// A voice identifier, or nil for the best one installed.
    @Published var voice: String? { didSet { defaults.set(voice, forKey: Key.voice) } }
    @Published var pauseMedia: Bool { didSet { defaults.set(pauseMedia, forKey: Key.pauseMedia) } }
    @Published var displays: Displays { didSet { defaults.set(displays.rawValue, forKey: Key.displays) } }

    private init() {
        defaults.register(defaults: [Key.volume: 70, Key.seconds: 10.0, Key.flash: true, Key.chime: true, Key.speak: true,
                                     Key.pauseMedia: true, Key.displays: Displays.active.rawValue])
        volume = min(100, max(0, defaults.integer(forKey: Key.volume)))
        showSeconds = max(0, defaults.double(forKey: Key.seconds))
        flash = defaults.bool(forKey: Key.flash)
        chime = defaults.bool(forKey: Key.chime)
        speak = defaults.bool(forKey: Key.speak)
        voice = defaults.string(forKey: Key.voice)
        pauseMedia = defaults.bool(forKey: Key.pauseMedia)
        displays = Displays(rawValue: defaults.string(forKey: Key.displays) ?? "") ?? .active
    }

    var showFor: ShowFor { showSeconds > 0 ? .seconds(showSeconds) : .untilClicked }

    var announcementDefaults: AnnouncementDefaults {
        AnnouncementDefaults(volume: volume, showFor: showFor, flash: flash, chime: chime, speak: speak, voice: voice)
    }
}
