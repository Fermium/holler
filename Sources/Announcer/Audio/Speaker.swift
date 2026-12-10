import AnnouncerCore
import AVFoundation
import Foundation

/// Speaks messages with Kokoro, the neural voice inside the app, or an Apple voice: the one Settings or the
/// request names, else the best one. Apple's voices take over if Kokoro can't load or fails.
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

    /// Kokoro's voices first, then Apple's.
    static func installedVoices() -> [VoiceInfo] {
        KokoroVoice.shared.voices + appleVoices()
    }

    /// Apple's voices, each once: macOS lists some twice under different identifiers.
    static func appleVoices() -> [VoiceInfo] {
        VoiceLabels.dedupe(AVSpeechSynthesisVoice.speechVoices().map(info)).kept
    }

    /// The Apple rows dropped as duplicates, for the log and the report.
    static func droppedAppleVoices() -> [VoiceInfo] {
        VoiceLabels.dedupe(AVSpeechSynthesisVoice.speechVoices().map(info)).dropped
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
    static func resolve(_ query: String?) -> VoiceInfo? {
        let all = installedVoices()
        return query.flatMap { VoicePicker.match($0, in: all) } ?? VoicePicker.best(all, language: language)
    }

    /// Says the preview line in one voice, as it is: no music pause, no volume change, no overlay.
    /// Does nothing while a message plays.
    func preview(_ voice: VoiceInfo) async {
        guard Announcer.shared.queue.current == nil else { return }
        stop()
        if voice.isKokoro {
            try? await KokoroVoice.shared.playPreview(String(voice.id.dropFirst(VoiceInfo.kokoroPrefix.count)))
        } else {
            await speakApple(KokoroVoice.previewLine, voice: AVSpeechSynthesisVoice(identifier: voice.id))
        }
    }

    /// Speaks and returns when done or stopped.
    func speak(_ text: String, voice: String?) async {
        stop()
        let chosen = Self.resolve(voice)
        if let chosen, chosen.isKokoro {
            do {
                try await KokoroVoice.shared.speak(text, voice: String(chosen.id.dropFirst(VoiceInfo.kokoroPrefix.count)))
                return
            } catch is CancellationError {
                return
            } catch {
                Log.error(.audio, "Kokoro failed, using an Apple voice: \(error)")
            }
        }
        let apple = chosen.flatMap { $0.isKokoro ? nil : AVSpeechSynthesisVoice(identifier: $0.id) }
            ?? VoicePicker.best(Self.appleVoices(), language: Self.language).flatMap { AVSpeechSynthesisVoice(identifier: $0.id) }
        await speakApple(text, voice: apple)
    }

    private func speakApple(_ text: String, voice: AVSpeechSynthesisVoice?) async {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.prefersAssistiveTechnologySettings = false
        utterance.volume = 1
        utterance.preUtteranceDelay = 0.05
        await withCheckedContinuation { done in
            finished = done
            speaking = ObjectIdentifier(utterance)
            synth.speak(utterance)
        }
    }

    func stop() {
        KokoroVoice.shared.stop()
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
