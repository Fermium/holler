import AnnouncerCore
import Foundation
import SwiftUI

/// What a message gets when it leaves a field out, and where the overlay shows. Stored in UserDefaults.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let defaults = UserDefaults.standard

    private enum Key {
        static let volume = "volume", seconds = "showSeconds", untilClicked = "showUntilClicked"
        static let flash = "flash", chime = "chime", chimeSound = "chimeSound", speak = "speak", voice = "voice"
        static let pauseMedia = "pauseMedia", screens = "screens"
    }

    /// Output volume while a message plays, 0 to 100. The app raises the volume to this, never lowers it.
    @Published var volume: Int { didSet { defaults.set(volume, forKey: Key.volume) } }
    /// How long the overlay stays; 0 means until clicked.
    @Published var showSeconds: Double { didSet { defaults.set(showSeconds, forKey: Key.seconds) } }
    @Published var flash: Bool { didSet { defaults.set(flash, forKey: Key.flash) } }
    /// The chime id, like soft, bell or macos:glass, or none.
    @Published var chimeSound: String { didSet { defaults.set(chimeSound, forKey: Key.chimeSound) } }
    var chime: Bool { chimeSound != ChimeCatalog.none.id }
    @Published var speak: Bool { didSet { defaults.set(speak, forKey: Key.speak) } }
    /// A voice identifier, or nil for the best one installed.
    @Published var voice: String? { didSet { defaults.set(voice, forKey: Key.voice) } }
    @Published var pauseMedia: Bool { didSet { defaults.set(pauseMedia, forKey: Key.pauseMedia) } }
    /// Where the overlay shows: every screen by default.
    @Published var screens: ScreenChoice { didSet { defaults.set(screens.rawValue, forKey: Key.screens) } }

    private init() {
        defaults.register(defaults: [Key.volume: 70, Key.seconds: 10.0, Key.flash: true, Key.speak: true,
                                     Key.pauseMedia: true, Key.screens: ScreenChoice.all.rawValue])
        volume = min(100, max(0, defaults.integer(forKey: Key.volume)))
        showSeconds = max(0, defaults.double(forKey: Key.seconds))
        flash = defaults.bool(forKey: Key.flash)
        // Before the list there was one chime and a switch; switched off becomes None.
        chimeSound = defaults.string(forKey: Key.chimeSound)
            ?? (defaults.object(forKey: Key.chime) as? Bool == false ? ChimeCatalog.none.id : ChimeCatalog.defaultID)
        speak = defaults.bool(forKey: Key.speak)
        voice = defaults.string(forKey: Key.voice)
        pauseMedia = defaults.bool(forKey: Key.pauseMedia)
        screens = ScreenChoice(rawValue: defaults.string(forKey: Key.screens) ?? "") ?? .all
    }

    var showFor: ShowFor { showSeconds > 0 ? .seconds(showSeconds) : .untilClicked }

    var announcementDefaults: AnnouncementDefaults {
        AnnouncementDefaults(volume: volume, showFor: showFor, flash: flash, chime: chime, speak: speak, voice: voice, screens: screens,
                             chimeSound: chime ? chimeSound : ChimeCatalog.defaultID)
    }
}
