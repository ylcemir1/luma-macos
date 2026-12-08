#if canImport(XCTest)
import XCTest
@testable import CeviriCore
import Carbon
import AppKit

final class LumaTests: XCTestCase {

    // MARK: - TranslationInput

    func testTranslationInputValidatedRejectsEmptyAndWhitespace() {
        for sample in ["", " ", " \n\t "] {
            XCTAssertThrowsError(try TranslationInput.validated(sample, source: "en", target: "tr")) { error in
                guard case InputError.empty = error else {
                    return XCTFail("Expected InputError.empty, got \(error)")
                }
            }
        }
    }

    func testTranslationInputValidatedRejectsOverLimit() {
        let tooLong = String(repeating: "a", count: 12_001)
        XCTAssertThrowsError(try TranslationInput.validated(tooLong, source: "en", target: "tr")) { error in
            guard case InputError.tooLong = error else {
                return XCTFail("Expected InputError.tooLong, got \(error)")
            }
        }
    }

    func testTranslationInputValidatedRejectsSameLanguage() {
        XCTAssertThrowsError(try TranslationInput.validated("Hello", source: "en", target: "en")) { error in
            guard case InputError.sameLanguage = error else {
                return XCTFail("Expected InputError.sameLanguage, got \(error)")
            }
        }
    }

    func testTranslationInputValidatedTrimsAndAllowsExactBoundary() throws {
        let trimmed = try TranslationInput.validated("  Hello\nworld \n\t", source: "en", target: "tr")
        XCTAssertEqual(trimmed.text, "Hello\nworld")
        XCTAssertEqual(trimmed.source, "en")
        XCTAssertEqual(trimmed.target, "tr")

        let boundary = String(repeating: "x", count: 12_000)
        let exact = try TranslationInput.validated(boundary, source: "en", target: "tr")
        XCTAssertEqual(exact.text.count, 12_000)
    }

    // MARK: - LanguageDetector

    func testLanguageDetectorDetectAndResolvePair() {
        XCTAssertNil(LanguageDetector.detect(text: "   \n\t "))

        let englishText = "The quick brown fox jumps over the lazy dog in the afternoon."
        XCTAssertEqual(LanguageDetector.detect(text: englishText), "en")
        let enPair = LanguageDetector.resolvePair(
            for: englishText,
            autoDetect: true,
            manualSource: "de",
            primaryTarget: "tr",
            secondaryTarget: "en"
        )
        XCTAssertEqual(enPair, ResolvedLanguagePair(source: "en", target: "tr", detectedSource: "en", autoSwapped: false))

        let turkishText = "Bugün hava çok güzel ve arkadaşlarımla yürüyüş yapmak istiyorum."
        XCTAssertEqual(LanguageDetector.detect(text: turkishText), "tr")
        let trPair = LanguageDetector.resolvePair(
            for: turkishText,
            autoDetect: true,
            manualSource: "en",
            primaryTarget: "tr",
            secondaryTarget: "en"
        )
        XCTAssertEqual(trPair, ResolvedLanguagePair(source: "tr", target: "en", detectedSource: "tr", autoSwapped: true))

        let germanText = "Guten Morgen, das Wetter ist heute sehr schön und wir gehen spazieren."
        XCTAssertEqual(LanguageDetector.detect(text: germanText), "de")
        let dePair = LanguageDetector.resolvePair(
            for: germanText,
            autoDetect: true,
            manualSource: "en",
            primaryTarget: "tr",
            secondaryTarget: "en"
        )
        XCTAssertEqual(dePair, ResolvedLanguagePair(source: "de", target: "tr", detectedSource: "de", autoSwapped: false))

        let manualPair = LanguageDetector.resolvePair(
            for: "Bonjour tout le monde",
            autoDetect: false,
            manualSource: "fr",
            primaryTarget: "tr",
            secondaryTarget: "en"
        )
        XCTAssertEqual(manualPair, ResolvedLanguagePair(source: "fr", target: "tr", detectedSource: nil, autoSwapped: false))

        let manualSwapped = LanguageDetector.resolvePair(
            for: "Merhaba",
            autoDetect: false,
            manualSource: "tr",
            primaryTarget: "tr",
            secondaryTarget: "en"
        )
        XCTAssertEqual(manualSwapped, ResolvedLanguagePair(source: "tr", target: "en", detectedSource: nil, autoSwapped: true))
    }

    // MARK: - TextCleaner

    func testTextCleanerJoinsHyphenationAndHardWrappedLines() {
        let raw = "This is a long aca-\ndemic sentence wrapped\nacross lines."
        XCTAssertTrue(TextCleaner.looksLikeHardWrappedPDF(raw))
        XCTAssertEqual(
            TextCleaner.cleanPDFText(raw),
            "This is a long academic sentence wrapped across lines."
        )

        let softRaw = "Informa\u{00AD}\ntion retrieval"
        XCTAssertTrue(TextCleaner.looksLikeHardWrappedPDF(softRaw))
        XCTAssertEqual(TextCleaner.cleanPDFText(softRaw), "Information retrieval")
    }

    func testTextCleanerPreservesListsAndDoubleNewlines() {
        let raw = """
        Here is an intro-\nduction wrapped across\nlines.

        - First item
        - Second item

        1. Step one
        2. Step two
        """
        XCTAssertTrue(TextCleaner.looksLikeHardWrappedPDF(raw))
        XCTAssertEqual(
            TextCleaner.cleanPDFText(raw),
            "Here is an introduction wrapped across lines.\n\n- First item\n- Second item\n\n1. Step one\n2. Step two"
        )
    }

    func testTextCleanerLeavesCleanProseUntouched() {
        let cleanProse = "First paragraph is already clean.\n\nSecond paragraph is also clean."
        XCTAssertFalse(TextCleaner.looksLikeHardWrappedPDF(cleanProse))
        let result = TextCleaner.normalizeIfNeeded(cleanProse, enabled: true)
        XCTAssertEqual(result.text, cleanProse)
        XCTAssertFalse(result.wasCleaned)

        let raw = "Wrapped-\nword line"
        let disabled = TextCleaner.normalizeIfNeeded(raw, enabled: false)
        XCTAssertEqual(disabled.text, raw)
        XCTAssertFalse(disabled.wasCleaned)
    }

    // MARK: - AppExclusionStore

    func testAppExclusionStoreDefaultsCaseInsensitivityAndRoundTrip() {
        let defaults = AppExclusionStore.defaultExcludedApps
        XCTAssertTrue(defaults.contains { $0.bundleID == "com.apple.Terminal" })
        XCTAssertTrue(defaults.contains { $0.bundleID == "com.apple.dt.Xcode" })
        XCTAssertTrue(defaults.contains { $0.bundleID == "com.microsoft.VSCode" })

        XCTAssertTrue(AppExclusionStore.isExcluded(bundleID: "com.apple.terminal", entries: defaults))
        XCTAssertTrue(AppExclusionStore.isExcluded(bundleID: "COM.MICROSOFT.VSCODE", entries: defaults))
        XCTAssertFalse(AppExclusionStore.isExcluded(bundleID: "com.apple.Safari", entries: defaults))
        XCTAssertFalse(AppExclusionStore.isExcluded(bundleID: nil, entries: defaults))
        XCTAssertFalse(AppExclusionStore.isExcluded(bundleID: "", entries: defaults))

        let suiteName = "dev.local.ceviri.tests.\(UUID().uuidString)"
        guard let isolatedDefaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("Failed to create isolated UserDefaults suite")
        }
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(AppExclusionStore.load(from: isolatedDefaults), defaults)

        let custom = [
            AppExclusionEntry(bundleID: "com.example.AppOne", displayName: "App One"),
            AppExclusionEntry(bundleID: "com.example.AppTwo", displayName: "App Two")
        ]
        AppExclusionStore.save(custom, to: isolatedDefaults)
        XCTAssertEqual(AppExclusionStore.load(from: isolatedDefaults), custom)
    }

    // MARK: - SelectionSnapshot

    func testSelectionSnapshotIsolationExpiryAndClear() {
        var snapshot = SelectionSnapshot()
        let windowA = "TabA|doc1|0:0:800:600"
        let windowB = "TabB|doc2|0:0:800:600"

        snapshot.store("selected", source: 100, windowKey: windowA, at: 10.0)

        XCTAssertEqual(snapshot.recentText(source: 100, windowKey: windowA, at: 11.5), "selected")
        XCTAssertEqual(snapshot.recentText(source: 100, windowKey: windowA, at: 13.0), "selected")
        XCTAssertNil(snapshot.recentText(source: 100, windowKey: windowA, at: 13.01))
        XCTAssertNil(snapshot.recentText(source: 100, windowKey: windowA, at: 9.0))
        XCTAssertNil(snapshot.recentText(source: 100, windowKey: windowB, at: 11.0))
        XCTAssertNil(snapshot.recentText(source: 200, windowKey: windowA, at: 11.0))

        snapshot.clear()
        XCTAssertNil(snapshot.recentText(source: 100, windowKey: windowA, at: 11.0))
    }

    // MARK: - SelectionGestureTracker

    func testSelectionGestureTracker() {
        var tracker = SelectionGestureTracker()
        let winFrame = CGRect(x: 100, y: 100, width: 800, height: 600)

        // Single click rejected
        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 1, pid: 10, windowFrame: winFrame, at: 1.0)
        XCTAssertNil(tracker.resolveMouseUp(at: NSPoint(x: 201, y: 201), clickCount: 1, modifiers: [], pid: 10, windowFrame: winFrame, at: 1.1))

        // Drag returns midpoint and distance
        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 1, pid: 10, windowFrame: winFrame, at: 2.0)
        let dragResult = tracker.resolveMouseUp(at: NSPoint(x: 260, y: 200), clickCount: 1, modifiers: [], pid: 10, windowFrame: winFrame, at: 2.3)
        XCTAssertEqual(dragResult, .drag(midPoint: NSPoint(x: 230, y: 200), distance: 60))

        // Window move rejected
        let movedFrame = CGRect(x: 160, y: 100, width: 800, height: 600)
        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 1, pid: 10, windowFrame: winFrame, at: 3.0)
        XCTAssertNil(tracker.resolveMouseUp(at: NSPoint(x: 260, y: 200), clickCount: 1, modifiers: [], pid: 10, windowFrame: movedFrame, at: 3.2))

        // Window resize rejected
        let resizedFrame = CGRect(x: 100, y: 100, width: 820, height: 600)
        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 1, pid: 10, windowFrame: winFrame, at: 3.5)
        XCTAssertNil(tracker.resolveMouseUp(at: NSPoint(x: 260, y: 200), clickCount: 1, modifiers: [], pid: 10, windowFrame: resizedFrame, at: 3.7))

        // Multi-click
        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 2, pid: 10, windowFrame: winFrame, at: 4.0)
        XCTAssertEqual(
            tracker.resolveMouseUp(at: NSPoint(x: 200, y: 200), clickCount: 2, modifiers: [], pid: 10, windowFrame: winFrame, at: 4.1),
            .multiClick(count: 2)
        )

        // Shift-click
        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 1, pid: 10, windowFrame: winFrame, at: 5.0)
        XCTAssertEqual(
            tracker.resolveMouseUp(at: NSPoint(x: 200, y: 200), clickCount: 1, modifiers: [.shift], pid: 10, windowFrame: winFrame, at: 5.1),
            .shiftClick
        )

        // Cross-PID drag rejected
        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 1, pid: 10, windowFrame: winFrame, at: 6.0)
        XCTAssertNil(tracker.resolveMouseUp(at: NSPoint(x: 260, y: 200), clickCount: 1, modifiers: [], pid: 20, windowFrame: winFrame, at: 6.2))
    }

    // MARK: - Shortcut

    func testShortcutValidationMatchingFKeysAndLegacyDecoding() throws {
        let plain = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "k",
            charactersIgnoringModifiers: "k",
            isARepeat: false,
            keyCode: UInt16(kVK_ANSI_K)
        )!
        XCTAssertNil(Shortcut.from(plain))

        let modifierOnly = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.option],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: 58
        )!
        XCTAssertNil(Shortcut.from(modifierOnly))

        let customEvent = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.control, .option],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "k",
            charactersIgnoringModifiers: "k",
            isARepeat: false,
            keyCode: UInt16(kVK_ANSI_K)
        )!
        let shortcut = try XCTUnwrap(Shortcut.from(customEvent))
        XCTAssertEqual(shortcut.keyCode, UInt32(kVK_ANSI_K))
        XCTAssertEqual(shortcut.modifiers, UInt32(controlKey | optionKey))
        XCTAssertEqual(shortcut.label, "⌃⌥K")

        let capsLockEvent = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.control, .option, .capsLock],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "K",
            charactersIgnoringModifiers: "K",
            isARepeat: false,
            keyCode: UInt16(kVK_ANSI_K)
        )!
        XCTAssertTrue(shortcut.matches(capsLockEvent))

        let f6Event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.option],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: UInt16(kVK_F6)
        )!
        let f6Shortcut = try XCTUnwrap(Shortcut.from(f6Event))
        XCTAssertEqual(f6Shortcut.label, "⌥F6")

        let legacyData = #"{"label":"⌃⌥Ç","keyCode":47,"modifiers":6144}"#.data(using: .utf8)!
        let legacyShortcut = try JSONDecoder().decode(Shortcut.self, from: legacyData)
        XCTAssertEqual(legacyShortcut.keyCode, 47)
        XCTAssertEqual(legacyShortcut.modifiers, 6144)
        XCTAssertEqual(legacyShortcut.label, "⌃⌥Ç")
    }

    // MARK: - DictionaryLookup

    func testDictionaryLookupIsLookupCandidate() {
        XCTAssertTrue(DictionaryLookup.isLookupCandidate("serendipity"))
        XCTAssertTrue(DictionaryLookup.isLookupCandidate("  hello  "))
        XCTAssertTrue(DictionaryLookup.isLookupCandidate("phrasal verb"))

        XCTAssertFalse(DictionaryLookup.isLookupCandidate(""))
        XCTAssertFalse(DictionaryLookup.isLookupCandidate("   \t "))
        XCTAssertFalse(DictionaryLookup.isLookupCandidate("12345"))
        XCTAssertFalse(DictionaryLookup.isLookupCandidate("---"))
        XCTAssertFalse(DictionaryLookup.isLookupCandidate("one two three"))
        XCTAssertFalse(DictionaryLookup.isLookupCandidate("hello\nworld"))
        XCTAssertFalse(DictionaryLookup.isLookupCandidate(String(repeating: "a", count: 33)))
    }

    // MARK: - SessionHistoryStore

    @MainActor
    func testSessionHistoryStoreRecordDeduplicateCapAndClear() {
        let store = SessionHistoryStore(capacity: 20)
        XCTAssertTrue(store.items.isEmpty)

        // Ignores empty inputs
        store.record(sourceText: "  ", translatedText: "Merhaba", sourceLang: "en", targetLang: "tr", engineName: "Apple")
        store.record(sourceText: "Hello", translatedText: " \n ", sourceLang: "en", targetLang: "tr", engineName: "Apple")
        XCTAssertTrue(store.items.isEmpty)

        // Record & deduplicate same source + language pair
        store.record(sourceText: "Hello", translatedText: "Selam", sourceLang: "en", targetLang: "tr", engineName: "Apple")
        store.record(sourceText: "World", translatedText: "Dünya", sourceLang: "en", targetLang: "tr", engineName: "Apple")
        store.record(sourceText: "  Hello ", translatedText: "Merhaba", sourceLang: "en", targetLang: "tr", engineName: "DeepL")

        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(store.items[0].sourceText, "Hello")
        XCTAssertEqual(store.items[0].translatedText, "Merhaba")
        XCTAssertEqual(store.items[0].engineName, "DeepL")
        XCTAssertEqual(store.items[1].sourceText, "World")

        // Different target language is kept separately
        store.record(sourceText: "Hello", translatedText: "Hallo", sourceLang: "en", targetLang: "de", engineName: "Apple")
        XCTAssertEqual(store.items.count, 3)

        // 20-item cap
        store.clear()
        XCTAssertTrue(store.items.isEmpty)

        for index in 1...25 {
            store.record(
                sourceText: "Word \(index)",
                translatedText: "Kelime \(index)",
                sourceLang: "en",
                targetLang: "tr",
                engineName: "Apple"
            )
        }
        XCTAssertEqual(store.items.count, 20)
        XCTAssertEqual(store.items.first?.sourceText, "Word 25")
        XCTAssertEqual(store.items.last?.sourceText, "Word 6")

        store.clear()
        XCTAssertTrue(store.items.isEmpty)
    }

    // MARK: - ExternalTranslator

    func testExternalTranslatorDeepLCodesRequestsAndParsing() throws {
        XCTAssertEqual(ExternalTranslator.deepLTargetCode(for: "en"), "EN-US")
        XCTAssertEqual(ExternalTranslator.deepLTargetCode(for: "pt"), "PT-BR")
        XCTAssertEqual(ExternalTranslator.deepLTargetCode(for: "zh-Hans"), "ZH-HANS")
        XCTAssertEqual(ExternalTranslator.deepLTargetCode(for: "tr"), "TR")

        XCTAssertEqual(ExternalTranslator.deepLSourceCode(for: "zh-Hans"), "ZH")
        XCTAssertEqual(ExternalTranslator.deepLSourceCode(for: "en"), "EN")
        XCTAssertEqual(ExternalTranslator.deepLSourceCode(for: "tr"), "TR")

        let input = TranslationInput(text: "Hello", source: "en", target: "tr")
        var freeSettings = ExternalEngineSettings()
        freeSettings.deeplUseFreeEndpoint = true

        let freeRequest = try ExternalTranslator.buildDeepLRequest(input: input, settings: freeSettings, apiKey: "test-deepl-key")
        XCTAssertEqual(freeRequest.url?.absoluteString, "https://api-free.deepl.com/v2/translate")
        XCTAssertEqual(freeRequest.httpMethod, "POST")
        XCTAssertEqual(freeRequest.value(forHTTPHeaderField: "Authorization"), "DeepL-Auth-Key test-deepl-key")
        XCTAssertEqual(freeRequest.value(forHTTPHeaderField: "Content-Type"), "application/json")

        let bodyData = try XCTUnwrap(freeRequest.httpBody)
        let bodyJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        XCTAssertEqual(bodyJSON["text"] as? [String], ["Hello"])
        XCTAssertEqual(bodyJSON["source_lang"] as? String, "EN")
        XCTAssertEqual(bodyJSON["target_lang"] as? String, "TR")

        var proSettings = ExternalEngineSettings()
        proSettings.deeplUseFreeEndpoint = false
        let proRequest = try ExternalTranslator.buildDeepLRequest(input: input, settings: proSettings, apiKey: "test-deepl-key")
        XCTAssertEqual(proRequest.url?.absoluteString, "https://api.deepl.com/v2/translate")

        let responseData = #"{"translations":[{"text":"  Merhaba  "}]}"#.data(using: .utf8)!
        XCTAssertEqual(try ExternalTranslator.parseDeepLResponse(responseData), "Merhaba")
        XCTAssertThrowsError(try ExternalTranslator.parseDeepLResponse(#"{"translations":[]}"#.data(using: .utf8)!)) { error in
            XCTAssertEqual(error as? ExternalTranslationError, .emptyResponse)
        }
    }

    func testExternalTranslatorOpenAIRequestAndParsing() throws {
        let input = TranslationInput(text: "Good morning", source: "en", target: "tr")
        var settings = ExternalEngineSettings()
        settings.openaiBaseURL = "https://api.openai.com/v1/"
        settings.openaiModel = "gpt-4o-mini"

        let request = try ExternalTranslator.buildOpenAIRequest(input: input, settings: settings, apiKey: "test-openai-key")
        XCTAssertEqual(request.url?.absoluteString, "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-openai-key")

        let bodyData = try XCTUnwrap(request.httpBody)
        let bodyJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        XCTAssertEqual(bodyJSON["model"] as? String, "gpt-4o-mini")
        let messages = try XCTUnwrap(bodyJSON["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages[1]["content"] as? String, "Good morning")

        let responseData = #"{"choices":[{"message":{"content":"Günaydın"}}]}"#.data(using: .utf8)!
        XCTAssertEqual(try ExternalTranslator.parseOpenAIResponse(responseData), "Günaydın")
        XCTAssertThrowsError(try ExternalTranslator.parseOpenAIResponse(#"{"choices":[]}"#.data(using: .utf8)!)) { error in
            XCTAssertEqual(error as? ExternalTranslationError, .emptyResponse)
        }
    }

    func testExternalTranslatorGeminiRequestUsesHeaderNotQueryAndParses() throws {
        let input = TranslationInput(text: "Good night", source: "en", target: "tr")
        var settings = ExternalEngineSettings()
        settings.geminiModel = "gemini-2.5-flash"
        let apiKey = "test-gemini-secret-key"

        let request = try ExternalTranslator.buildGeminiRequest(input: input, settings: settings, apiKey: apiKey)
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.absoluteString, "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent")
        XCTAssertNil(url.query)
        XCTAssertFalse(url.absoluteString.contains(apiKey))
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), apiKey)
        XCTAssertEqual(request.httpMethod, "POST")

        let responseData = #"{"candidates":[{"content":{"parts":[{"text":"İyi "},{"text":"geceler"}]}}]}"#.data(using: .utf8)!
        XCTAssertEqual(try ExternalTranslator.parseGeminiResponse(responseData), "İyi geceler")
        XCTAssertThrowsError(try ExternalTranslator.parseGeminiResponse(#"{"candidates":[]}"#.data(using: .utf8)!)) { error in
            XCTAssertEqual(error as? ExternalTranslationError, .emptyResponse)
        }
    }

    func testExternalTranslatorOllamaRequestAndParsing() throws {
        let input = TranslationInput(text: "Thank you", source: "en", target: "tr")
        var settings = ExternalEngineSettings()
        settings.ollamaBaseURL = "http://127.0.0.1:11434/"
        settings.ollamaModel = "gemma3:4b"

        let request = try ExternalTranslator.buildOllamaRequest(input: input, settings: settings)
        XCTAssertEqual(request.url?.absoluteString, "http://127.0.0.1:11434/api/chat")
        XCTAssertEqual(request.httpMethod, "POST")

        let bodyData = try XCTUnwrap(request.httpBody)
        let bodyJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        XCTAssertEqual(bodyJSON["model"] as? String, "gemma3:4b")
        XCTAssertEqual(bodyJSON["stream"] as? Bool, false)

        let responseData = #"{"message":{"content":"Teşekkür ederim"}}"#.data(using: .utf8)!
        XCTAssertEqual(try ExternalTranslator.parseOllamaResponse(responseData), "Teşekkür ederim")
        XCTAssertThrowsError(try ExternalTranslator.parseOllamaResponse(#"{"message":{"content":"   "}}"#.data(using: .utf8)!)) { error in
            XCTAssertEqual(error as? ExternalTranslationError, .emptyResponse)
        }
    }
}
#endif
