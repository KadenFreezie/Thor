import AVFoundation
import ThorEngine

/// Reads subtitles aloud with the Apple TV's own voices, and turns the film down while it speaks.
@MainActor
final class Narrator {
    private let voice = AVSpeechSynthesizer()
    private var read: Set<String> = []
    private weak var player: EnginePlayer?

    init(_ player: EnginePlayer) { self.player = player }

    /// Called as often as the subtitles are looked at. `tongue` is the subtitles' language, such as "fr".
    func follow(_ captions: [EnginePlayer.Caption], tongue: String?) {
        let lines = captions.compactMap { Spoken.line($0.runs.map(\.text).joined()) }
        let new = lines.filter { !read.contains($0) }
        read = Set(lines)
        if !new.isEmpty {
            // Behind is worse than cut off.
            if voice.isSpeaking { voice.stopSpeaking(at: .immediate) }
            let say = AVSpeechUtterance(string: new.joined(separator: " "))
            say.voice = Self.voice(tongue)
            say.rate = 0.53
            player?.volume = 0.3
            voice.speak(say)
        } else if !voice.isSpeaking {
            player?.volume = 1
        }
    }

    func hush() {
        voice.stopSpeaking(at: .immediate)
        read = []
        player?.volume = 1
    }

    /// Going through every voice takes a moment, which a line that is due doesn't have.
    private static var voices: [String: AVSpeechSynthesisVoice] = [:]

    /// The best one the Apple TV has for the language.
    private static func voice(_ tongue: String?) -> AVSpeechSynthesisVoice? {
        guard let tongue else { return nil }
        if let known = voices[tongue] { return known }
        let found = best(tongue)
        voices[tongue] = found
        return found
    }

    private static func best(_ tongue: String) -> AVSpeechSynthesisVoice? {
        let own = AVSpeechSynthesisVoice.currentLanguageCode()
        if own.hasPrefix(tongue) { return AVSpeechSynthesisVoice(language: own) }
        return AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(tongue) }.max { $0.quality.rawValue < $1.quality.rawValue }
    }
}
