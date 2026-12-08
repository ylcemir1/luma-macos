import AVFAudio
import CoreServices
import Foundation

/// On-demand local text-to-speech player backed by `AVSpeechSynthesizer`.
/// Lazily allocates the synthesizer on first playback so idle memory and power remain zero.
@MainActor
final class SpeechPlayer: NSObject, AVSpeechSynthesizerDelegate {
    private var synthesizer: AVSpeechSynthesizer?

    var onStateChange: ((Bool) -> Void)?
    private(set) var isSpeaking = false

    private static let localeMap: [String: String] = [
        "tr": "tr-TR",
        "en": "en-US",
        "de": "de-DE",
        "fr": "fr-FR",
        "es": "es-ES",
        "it": "it-IT",
        "ja": "ja-JP",
        "ko": "ko-KR",
        "zh-Hans": "zh-CN",
        "ru": "ru-RU",
        "ar": "ar-SA",
        "pt": "pt-BR",
        "nl": "nl-NL",
        "pl": "pl-PL",
        "uk": "uk-UA",
        "sv": "sv-SE"
    ]

    override init() {
        super.init()
    }

    func toggleSpeak(_ text: String, languageCode: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if isSpeaking || synthesizer?.isSpeaking == true {
            stop()
            return
        }

        let synth: AVSpeechSynthesizer
        if let existing = synthesizer {
            synth = existing
        } else {
            let created = AVSpeechSynthesizer()
            created.delegate = self
            synthesizer = created
            synth = created
        }

        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = AVSpeechSynthesisVoice(language: Self.bcp47Locale(for: languageCode))

        isSpeaking = true
        onStateChange?(true)
        synth.speak(utterance)
    }

    func stop() {
        if synthesizer?.isSpeaking == true {
            synthesizer?.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
        onStateChange?(false)
    }

    static func bcp47Locale(for code: String) -> String {
        localeMap[code] ?? "en-US"
    }

    // MARK: - AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in
            self?.handlePlaybackEnded()
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in
            self?.handlePlaybackEnded()
        }
    }

    private func handlePlaybackEnded() {
        isSpeaking = false
        onStateChange?(false)
    }
}

/// Offline lookup against macOS Dictionary Services for short single- or two-word selections.
enum DictionaryLookup {
    private static let maxDefinitionLength = 260

    static func isLookupCandidate(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard !trimmed.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" }) else {
            return false
        }
        guard trimmed.count <= 32 else { return false }
        guard trimmed.split(whereSeparator: \.isWhitespace).count <= 2 else { return false }
        return trimmed.unicodeScalars.contains { CharacterSet.letters.contains($0) }
    }

    static func lookup(_ text: String) -> String? {
        guard isLookupCandidate(text) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        let range = CFRange(location: 0, length: (trimmed as NSString).length)
        guard let raw = DCSCopyTextDefinition(nil, trimmed as CFString, range)?.takeRetainedValue() as String? else {
            return nil
        }

        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        guard !collapsed.isEmpty else { return nil }
        guard collapsed.count > maxDefinitionLength else { return collapsed }

        var truncated = String(collapsed.prefix(maxDefinitionLength - 1))
        if let lastSpace = truncated.lastIndex(of: " "),
           truncated.distance(from: truncated.startIndex, to: lastSpace) > maxDefinitionLength / 2 {
            truncated = String(truncated[..<lastSpace])
        }
        return truncated.trimmingCharacters(in: .whitespaces) + "…"
    }
}
