import AnnouncerCore
import AVFoundation
import Foundation

/// Speaks messages with the best Apple voice installed, or the one Settings or the request names.
@MainActor
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()

    private let synth = AVSpeechSynthesizer()
    private var finished: CheckedContinuation<Void, Never>?
    private var speaking: ObjectIdentifier?

    override private init() {
        super.init()
        synth.delegate = self
    }

    /// The language voices are picked for: the first preferred language, like en-GB.
    static var language: String { Locale.preferredLanguages.first ?? "en-US" }

    static func installedVoices() -> [VoiceInfo] {
        AVSpeechSynthesisVoice.speechVoices().map(info)
    }

    static func info(_ v: AVSpeechSynthesisVoice) -> VoiceInfo {
        let quality: VoiceInfo.Quality = switch v.quality {
        case .premium: .premium
        case .enhanced: .enhanced
        default: .standard
        }
        return VoiceInfo(id: v.identifier, name: v.name, language: v.language, quality: quality,
                         novelty: v.voiceTraits.contains(.isNoveltyVoice), personal: v.voiceTraits.contains(.isPersonalVoice))
    }

    static func bestVoice() -> VoiceInfo? { VoicePicker.best(installedVoices(), language: language) }

    /// The voice for a name or id from a request or Settings; the best installed one when it's nil or gone.
    static func voice(for query: String?) -> AVSpeechSynthesisVoice? {
        let all = installedVoices()
        let chosen = query.flatMap { VoicePicker.match($0, in: all) } ?? VoicePicker.best(all, language: language)
        return chosen.flatMap { AVSpeechSynthesisVoice(identifier: $0.id) }
    }

    /// Speaks and returns when done or stopped.
    func speak(_ text: String, voice: String?) async {
        stop()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice(for: voice)
        utterance.prefersAssistiveTechnologySettings = false
        utterance.volume = 1
        utterance.preUtteranceDelay = 0.05
        await withCheckedContinuation { done in
            finished = done
            speaking = ObjectIdentifier(utterance)
            synth.speak(utterance)
        }
    }

    var isSpeaking: Bool { synth.isSpeaking }

    func stop() {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        resume()
    }

    private func resume(_ utterance: ObjectIdentifier? = nil) {
        if let utterance, utterance != speaking { return }
        speaking = nil
        let f = finished
        finished = nil
        f?.resume()
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.resume(id) }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.resume(id) }
    }
}
