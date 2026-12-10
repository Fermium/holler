import Foundation

/// How voices read in lists: the name, then in round brackets the source, and the region and quality
/// where they matter, like "Emma (Kokoro, UK)", "Daniel (Apple, UK)" or "Ava (Apple, US, Premium)".
public enum VoiceLabels {
    /// The name without its own bracketed suffix: "Zoe (Premium)" and "Heart (Kokoro)" become "Zoe" and "Heart".
    public static func baseName(_ v: VoiceInfo) -> String {
        guard let open = v.name.firstIndex(of: "(") else { return v.name }
        return v.name[..<open].trimmingCharacters(in: .whitespaces)
    }

    /// UK for Great Britain, else the country code, like US, AU, IE.
    public static func region(_ v: VoiceInfo) -> String {
        let parts = v.language.split(whereSeparator: { $0 == "-" || $0 == "_" })
        guard parts.count > 1 else { return "" }
        let code = parts[1].uppercased()
        return code == "GB" ? "UK" : code
    }

    static func source(_ v: VoiceInfo) -> String { v.isKokoro ? "Kokoro" : "Apple" }

    static func qualityWord(_ v: VoiceInfo) -> String? {
        switch v.quality {
        case .premium: "Premium"
        case .enhanced: "Enhanced"
        default: nil
        }
    }

    /// Drops rows that are the same voice twice: the same identifier, or the same source, name, region and
    /// quality under another identifier (macOS lists compact and super-compact Daniel, for one). Keeps the fuller one.
    public static func dedupe(_ voices: [VoiceInfo]) -> (kept: [VoiceInfo], dropped: [VoiceInfo]) {
        var kept: [VoiceInfo] = []
        var dropped: [VoiceInfo] = []
        func key(_ v: VoiceInfo) -> String { "\(source(v))|\(baseName(v).lowercased())|\(v.language.lowercased())|\(v.quality.rawValue)" }
        func rank(_ v: VoiceInfo) -> Int {
            v.id.contains("super-compact") || v.id.contains("ttsbundle") ? 1 : 0
        }
        for v in voices {
            if let i = kept.firstIndex(where: { $0.id == v.id }) { dropped.append(v); _ = i; continue }
            if let i = kept.firstIndex(where: { key($0) == key(v) }) {
                if rank(v) < rank(kept[i]) { dropped.append(kept[i]); kept[i] = v } else { dropped.append(v) }
                continue
            }
            kept.append(v)
        }
        return (kept, dropped)
    }

    /// Kokoro first, then Apple; each by region, then name.
    public static func sorted(_ voices: [VoiceInfo]) -> [VoiceInfo] {
        voices.sorted { a, b in
            if a.isKokoro != b.isKokoro { return a.isKokoro }
            if region(a) != region(b) { return region(a) < region(b) }
            if baseName(a) != baseName(b) { return baseName(a) < baseName(b) }
            return a.quality > b.quality
        }
    }

    /// A label for each voice, by id: source, then region (the accent, so it always matters), then Premium or
    /// Enhanced for Apple voices. Rows that still read the same after that are the same voice, and dedupe drops them.
    public static func labels(_ voices: [VoiceInfo]) -> [String: String] {
        var out: [String: String] = [:]
        for v in voices {
            var details = [source(v)]
            let r = region(v)
            if !r.isEmpty { details.append(r) }
            if !v.isKokoro, let q = qualityWord(v) { details.append(q) }
            out[v.id] = "\(baseName(v)) (\(details.joined(separator: ", ")))"
        }
        return out
    }

    public static func label(_ v: VoiceInfo, among voices: [VoiceInfo]) -> String {
        labels(voices.contains(v) ? voices : voices + [v])[v.id] ?? v.name
    }
}
