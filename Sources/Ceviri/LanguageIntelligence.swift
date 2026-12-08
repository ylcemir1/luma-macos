import Foundation
import NaturalLanguage

/// A supported translation language with its BCP-47/provider code and Turkish display name.
struct SupportedLanguage: Identifiable, Hashable, Sendable {
    let code: String
    let name: String

    var id: String { code }
}

/// Catalog and normalization helpers for Luma's 16 supported languages.
enum LanguageCatalog {
    static let autoCode = "auto"

    static let all: [SupportedLanguage] = [
        SupportedLanguage(code: "tr", name: "Türkçe"),
        SupportedLanguage(code: "en", name: "İngilizce"),
        SupportedLanguage(code: "de", name: "Almanca"),
        SupportedLanguage(code: "fr", name: "Fransızca"),
        SupportedLanguage(code: "es", name: "İspanyolca"),
        SupportedLanguage(code: "it", name: "İtalyanca"),
        SupportedLanguage(code: "ja", name: "Japonca"),
        SupportedLanguage(code: "ko", name: "Korece"),
        SupportedLanguage(code: "zh-Hans", name: "Çince"),
        SupportedLanguage(code: "ru", name: "Rusça"),
        SupportedLanguage(code: "ar", name: "Arapça"),
        SupportedLanguage(code: "pt", name: "Portekizce"),
        SupportedLanguage(code: "nl", name: "Felemenkçe"),
        SupportedLanguage(code: "pl", name: "Lehçe"),
        SupportedLanguage(code: "uk", name: "Ukraynaca"),
        SupportedLanguage(code: "sv", name: "İsveççe")
    ]

    private static let namesByCode: [String: String] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.code, $0.name) }
    )

    private static let supportedCodes: Set<String> = Set(all.map(\.code))

    /// Returns the Turkish display name for a language code or `"auto"`.
    static func name(for code: String) -> String {
        if code == autoCode {
            return "Otomatik"
        }
        return namesByCode[code] ?? code.uppercased()
    }

    /// Returns a compact uppercase badge label for a language code.
    static func shortLabel(for code: String) -> String {
        switch code {
        case autoCode:
            return "OTO"
        case "zh-Hans":
            return "ZH"
        default:
            return code.uppercased()
        }
    }

    /// Normalizes a locale or recognizer code into a catalog-compatible language code.
    static func normalizedCode(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()

        if lowered == "zh" || lowered == "zh-cn" || lowered == "zh-hans" || lowered == "zh-hant" {
            return "zh-Hans"
        }

        if let separatorIndex = lowered.firstIndex(where: { $0 == "-" || $0 == "_" }) {
            let prefix = String(lowered[..<separatorIndex])
            if prefix == "zh" {
                return "zh-Hans"
            }
            return prefix
        }

        return lowered
    }

    /// Returns whether the exact code is present in `LanguageCatalog.all`.
    static func isSupported(_ code: String) -> Bool {
        supportedCodes.contains(code)
    }
}

/// The resolved source/target language pair for a translation request.
struct ResolvedLanguagePair: Equatable, Sendable {
    let source: String
    let target: String
    let detectedSource: String?
    let autoSwapped: Bool
}

/// On-device language detection and smart source/target pair resolution.
enum LanguageDetector {
    /// Detects the language of `text` if it matches a supported catalog language with sufficient confidence.
    static func detect(text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)

        guard let dominant = recognizer.dominantLanguage else { return nil }

        let hypotheses = recognizer.languageHypotheses(withMaximum: 3)
        let code = LanguageCatalog.normalizedCode(dominant.rawValue)
        guard LanguageCatalog.isSupported(code) else { return nil }

        let topHypothesis = hypotheses.max { $0.value < $1.value }
        let topConfidence = topHypothesis?.value ?? 0
        let dominantMatchesTop = topHypothesis.map {
            $0.key == dominant || LanguageCatalog.normalizedCode($0.key.rawValue) == code
        } ?? false

        if topConfidence >= 0.45 {
            return code
        }

        if trimmed.count >= 4, !hypotheses.isEmpty, dominantMatchesTop {
            return code
        }

        return nil
    }

    /// Resolves source and target languages, swapping away from `primaryTarget` when source matches it.
    static func resolvePair(
        for text: String,
        autoDetect: Bool,
        manualSource: String,
        primaryTarget: String,
        secondaryTarget: String
    ) -> ResolvedLanguagePair {
        if !autoDetect {
            if manualSource == primaryTarget {
                let fallbackTarget = secondaryTarget != manualSource
                    ? secondaryTarget
                    : (manualSource == "tr" ? "en" : "tr")
                return ResolvedLanguagePair(
                    source: manualSource,
                    target: fallbackTarget,
                    detectedSource: nil,
                    autoSwapped: true
                )
            }
            return ResolvedLanguagePair(
                source: manualSource,
                target: primaryTarget,
                detectedSource: nil,
                autoSwapped: false
            )
        }

        if let detected = detect(text: text) {
            if detected == primaryTarget {
                let target = secondaryTarget != detected
                    ? secondaryTarget
                    : (detected == "tr" ? "en" : "tr")
                return ResolvedLanguagePair(
                    source: detected,
                    target: target,
                    detectedSource: detected,
                    autoSwapped: true
                )
            }
            return ResolvedLanguagePair(
                source: detected,
                target: primaryTarget,
                detectedSource: detected,
                autoSwapped: false
            )
        }

        let fallbackSource = (manualSource != primaryTarget && manualSource != LanguageCatalog.autoCode)
            ? manualSource
            : (primaryTarget == "tr" ? "en" : "tr")
        return ResolvedLanguagePair(
            source: fallbackSource,
            target: primaryTarget,
            detectedSource: nil,
            autoSwapped: false
        )
    }
}
