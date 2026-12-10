import Foundation

/// How long the overlay stays.
public enum ShowFor: Sendable, Equatable {
    case seconds(Double)
    case untilClicked

    public static let range: ClosedRange<Double> = 1...3600
    public static let untilClickedWords: Set<String> = ["until_clicked", "until clicked", "until-clicked", "click"]

    /// The JSON form: seconds, or "until_clicked".
    public var json: Any {
        switch self {
        case .seconds(let s): s.rounded() == s ? Int(s) as Any : s as Any
        case .untilClicked: "until_clicked"
        }
    }
}

/// A message an agent sent, as it asked. Nil fields take the defaults in Settings.
public struct Announcement: Sendable, Equatable, Identifiable {
    public static let maxText = 1000
    public static let maxTitle = 120

    public var id: String
    public var text: String
    public var title: String?
    public var voice: String?
    /// Output volume, 0 to 100.
    public var volume: Int?
    public var showFor: ShowFor?
    public var flash: Bool?
    public var chime: Bool?
    /// A chime id or name, when the request named one.
    public var chimeSound: String?
    public var speak: Bool?
    public var screens: ScreenChoice?
    public var createdAt: Date

    public init(id: String = "", text: String, title: String? = nil, voice: String? = nil, volume: Int? = nil, showFor: ShowFor? = nil,
                flash: Bool? = nil, chime: Bool? = nil, speak: Bool? = nil, screens: ScreenChoice? = nil, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.title = title
        self.voice = voice
        self.volume = volume
        self.showFor = showFor
        self.flash = flash
        self.chime = chime
        self.speak = speak
        self.screens = screens
        self.createdAt = createdAt
    }

    /// The request with every default filled in.
    public func resolved(_ d: AnnouncementDefaults) -> Resolved {
        Resolved(id: id, text: text, title: title, voice: voice ?? d.voice, volume: volume ?? d.volume, showFor: showFor ?? d.showFor,
                 flash: flash ?? d.flash, chime: chime ?? d.chime, chimeSound: chimeSound ?? d.chimeSound,
                 speak: speak ?? d.speak, screens: screens ?? d.screens)
    }

    public struct Resolved: Sendable, Equatable {
        public var id: String
        public var text: String
        public var title: String?
        public var voice: String?
        public var volume: Int
        public var showFor: ShowFor
        public var flash: Bool
        public var chime: Bool
        /// The chime to play when chime is true.
        public var chimeSound: String
        public var speak: Bool
        public var screens: ScreenChoice
    }
}

/// What a message gets for each field it leaves out. People set these in Settings.
public struct AnnouncementDefaults: Sendable, Equatable {
    public var volume: Int
    public var showFor: ShowFor
    public var flash: Bool
    public var chime: Bool
    public var chimeSound: String
    public var speak: Bool
    public var voice: String?
    public var screens: ScreenChoice

    public init(volume: Int = 70, showFor: ShowFor = .seconds(10), flash: Bool = true, chime: Bool = true, speak: Bool = true, voice: String? = nil,
                screens: ScreenChoice = .all, chimeSound: String = ChimeCatalog.defaultID) {
        self.chimeSound = chimeSound
        self.screens = screens
        self.volume = volume
        self.showFor = showFor
        self.flash = flash
        self.chime = chime
        self.speak = speak
        self.voice = voice
    }
}

/// A refusal with an HTTP status and a stable code. Messages follow the copy rules: no full stop.
public struct AnnounceError: Error, Sendable, Equatable {
    public var status: Int
    public var code: String
    public var message: String

    public init(_ status: Int, _ code: String, _ message: String) {
        self.status = status
        self.code = code
        self.message = message
    }

    public static func bad(_ code: String, _ message: String) -> AnnounceError { AnnounceError(400, code, message) }
}

public enum AnnouncementParser {
    public static let fields: Set<String> = ["text", "title", "voice", "volume", "duration", "flash", "chime", "speak", "screens"]

    /// Reads a JSON object from POST /v1/announce or the announce tool.
    public static func parse(_ object: [String: Any]) throws(AnnounceError) -> Announcement {
        let values = object.filter { !$0.key.hasPrefix("_") && !($0.value is NSNull) }
        if let unknown = values.keys.filter({ !fields.contains($0) }).sorted().first {
            throw .bad("unknown_field", "\(unknown) isn't a field; the fields are \(fields.sorted().joined(separator: ", "))")
        }
        guard let rawText = values["text"] else { throw .bad("text_required", "text is required") }
        guard let text = rawText as? String else { throw .bad("bad_text", "text must be a string") }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .bad("text_required", "text is empty") }
        guard trimmed.count <= Announcement.maxText else { throw .bad("text_too_long", "text is longer than \(Announcement.maxText) characters") }

        var a = Announcement(text: trimmed)
        if let raw = values["title"] {
            guard let title = raw as? String else { throw .bad("bad_title", "title must be a string") }
            let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard t.count <= Announcement.maxTitle else { throw .bad("title_too_long", "title is longer than \(Announcement.maxTitle) characters") }
            a.title = t.isEmpty ? nil : t
        }
        if let raw = values["voice"] {
            guard let voice = raw as? String else { throw .bad("bad_voice", "voice must be a string, like a name from GET /v1/voices") }
            let v = voice.trimmingCharacters(in: .whitespaces)
            a.voice = v.isEmpty ? nil : v
        }
        if let raw = values["volume"] {
            guard let n = number(raw), n >= 0, n <= 100 else { throw .bad("bad_volume", "volume must be a number from 0 to 100") }
            a.volume = Int(n.rounded())
        }
        if let raw = values["duration"] {
            a.showFor = try duration(raw)
        }
        a.flash = try bool(values, "flash")
        if let raw = values["chime"] as? String, (try? bool(["chime": raw], "chime")) == nil {
            let word = raw.trimmingCharacters(in: .whitespaces)
            guard !word.isEmpty else { throw .bad("bad_chime", "chime must be a chime from GET /v1/chimes, none, true or false") }
            if word.lowercased() == ChimeCatalog.none.id {
                a.chime = false
            } else {
                a.chime = true
                a.chimeSound = word
            }
        } else if values["chime"] != nil {
            guard let on = try? bool(values, "chime") else {
                throw .bad("bad_chime", "chime must be a chime from GET /v1/chimes, none, true or false")
            }
            a.chime = on
        }
        a.speak = try bool(values, "speak")
        if let raw = values["screens"] {
            guard let word = raw as? String, let choice = ScreenChoice(word: word) else {
                throw .bad("bad_screens", "screens must be all, pointer or main")
            }
            a.screens = choice
        }
        return a
    }

    public static func duration(_ raw: Any) throws(AnnounceError) -> ShowFor {
        if let s = raw as? String {
            let word = s.trimmingCharacters(in: .whitespaces).lowercased()
            if ShowFor.untilClickedWords.contains(word) { return .untilClicked }
            if let n = Double(word), ShowFor.range.contains(n) { return .seconds(n) }
        } else if let n = number(raw), ShowFor.range.contains(n) {
            return .seconds(n)
        }
        throw .bad("bad_duration", "duration must be seconds from 1 to 3600, or until_clicked")
    }

    static func number(_ raw: Any) -> Double? {
        if let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.doubleValue }
        if let i = raw as? Int { return Double(i) }
        if let d = raw as? Double { return d }
        if let s = raw as? String { return Double(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    static func bool(_ values: [String: Any], _ key: String) throws(AnnounceError) -> Bool? {
        guard let raw = values[key] else { return nil }
        if let n = raw as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue }
        if let b = raw as? Bool { return b }
        if let s = raw as? String {
            switch s.lowercased() {
            case "true", "on", "yes", "1": return true
            case "false", "off", "no", "0": return false
            default: break
            }
        }
        throw .bad("bad_\(key)", "\(key) must be true or false")
    }
}
