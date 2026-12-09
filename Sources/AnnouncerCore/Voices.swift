import Foundation

/// An installed voice, as AVSpeechSynthesisVoice describes it, without AVFoundation.
public struct VoiceInfo: Sendable, Equatable, Hashable {
    public enum Quality: Int, Sendable, Comparable {
        case standard = 1, enhanced = 2, premium = 3

        public static func < (a: Quality, b: Quality) -> Bool { a.rawValue < b.rawValue }

        public var word: String {
            switch self {
            case .standard: "standard"
            case .enhanced: "enhanced"
            case .premium: "premium"
            }
        }
    }

    public var id: String
    public var name: String
    /// BCP 47, like en-GB.
    public var language: String
    public var quality: Quality
    /// Bells, Bubbles and the other joke voices.
    public var novelty: Bool
    public var personal: Bool

    public init(id: String, name: String, language: String, quality: Quality, novelty: Bool = false, personal: Bool = false) {
        self.id = id
        self.name = name
        self.language = language
        self.quality = quality
        self.novelty = novelty
        self.personal = personal
    }

    var baseLanguage: String { Self.base(language) }

    static func base(_ language: String) -> String {
        String(language.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "")
    }
}

public enum VoicePicker {
    /// The best voice for a language: same base language, highest quality, then the same region, then by name.
    /// Joke voices and Personal Voice never win.
    public static func best(_ voices: [VoiceInfo], language: String) -> VoiceInfo? {
        let wanted = language.replacingOccurrences(of: "_", with: "-").lowercased()
        let base = VoiceInfo.base(language)
        let usable = voices.filter { !$0.novelty && !$0.personal }
        let candidates = usable.filter { $0.baseLanguage == base }
        let pool = candidates.isEmpty ? usable.filter { $0.baseLanguage == "en" } : candidates
        return pool.max { a, b in
            if a.quality != b.quality { return a.quality < b.quality }
            let ar = a.language.lowercased() == wanted, br = b.language.lowercased() == wanted
            if ar != br { return !ar }
            return a.name > b.name
        }
    }

    /// True when the language has an enhanced or premium voice; Settings says so once when it hasn't.
    public static func hasGoodVoice(_ voices: [VoiceInfo], language: String) -> Bool {
        (best(voices, language: language)?.quality ?? .standard) >= .enhanced
    }

    /// Finds the voice a request names: its identifier, its name, or the start of its name ("Zoe" finds "Zoe (Premium)").
    /// Among several with that name, the best quality wins.
    public static func match(_ query: String, in voices: [VoiceInfo]) -> VoiceInfo? {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return nil }
        if let exact = voices.first(where: { $0.id.lowercased() == q }) { return exact }
        let named = voices.filter { $0.name.lowercased() == q }
        if let v = named.max(by: { $0.quality < $1.quality }) { return v }
        let prefixed = voices.filter { $0.name.lowercased().hasPrefix(q + " ") || $0.name.lowercased().hasPrefix(q + "(") }
        return prefixed.max(by: { $0.quality < $1.quality })
    }
}
