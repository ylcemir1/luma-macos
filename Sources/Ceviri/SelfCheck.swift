import Foundation
import AppKit
import SwiftUI
import Carbon

@MainActor enum SelfCheck {
    static func run() {
        var passed = 0
        func rejects(_ text: String, source: String = "en", target: String = "tr") {
            do {
                _ = try TranslationInput.validated(text, source: source, target: target)
                fatalError("Geçersiz girdi kabul edildi")
            } catch {
                passed += 1
            }
        }

        rejects(" \n ")
        rejects(String(repeating: "a", count: 12001))
        rejects("Hello", source: "en", target: "en")
        let valid = try! TranslationInput.validated("  Hello\nworld \n", source: "en", target: "tr")
        precondition(valid.text == "Hello\nworld"); passed += 1
        _ = try! TranslationInput.validated(String(repeating: "a", count: 12000), source: "en", target: "tr"); passed += 1

        let state = AppState()
        state.text = "Hello"
        state.start()
        let oldID = state.requestID
        let oldConfiguration = state.configuration
        state.invalidate()
        precondition(state.requestID != oldID && state.pending == nil && state.configuration == nil && !state.busy)
        passed += 1
        state.start()
        precondition(state.configuration != oldConfiguration, "Aynı dil çiftiyle ikinci istek yeniden başlamalı")
        passed += 1
        state.invalidate()

        // Shortcut validation, CapsLock tolerance, F-key, modifier-only rejection, and backward compatibility
        let plain = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "k", charactersIgnoringModifiers: "k", isARepeat: false, keyCode: UInt16(kVK_ANSI_K))!
        precondition(Shortcut.from(plain) == nil); passed += 1

        let modifierOnly = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.option], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 58)!
        precondition(Shortcut.from(modifierOnly) == nil); passed += 1

        let custom = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .option], timestamp: 0, windowNumber: 0, context: nil, characters: "k", charactersIgnoringModifiers: "k", isARepeat: false, keyCode: UInt16(kVK_ANSI_K))!
        let shortcut = Shortcut.from(custom)!
        precondition(shortcut.keyCode == kVK_ANSI_K && shortcut.modifiers == UInt32(controlKey | optionKey)); passed += 1
        precondition(shortcut.label == "⌃⌥K"); passed += 1
        precondition(try! JSONDecoder().decode(Shortcut.self, from: JSONEncoder().encode(shortcut)) == shortcut); passed += 1

        let withCapsLock = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .option, .capsLock], timestamp: 0, windowNumber: 0, context: nil, characters: "K", charactersIgnoringModifiers: "K", isARepeat: false, keyCode: UInt16(kVK_ANSI_K))!
        precondition(shortcut.matches(withCapsLock)); passed += 1

        let f6Event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.option], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(kVK_F6))!
        let f6Shortcut = Shortcut.from(f6Event)
        precondition(f6Shortcut?.label == "⌥F6"); passed += 1

        let legacyData = #"{"label":"⌃⌥Ç","keyCode":47,"modifiers":6144}"#.data(using: .utf8)!
        let legacyShortcut = try! JSONDecoder().decode(Shortcut.self, from: legacyData)
        precondition(legacyShortcut.keyCode == 47 && legacyShortcut.modifiers == 6144 && legacyShortcut.label == "⌃⌥Ç"); passed += 1

        // SelectionReader filtering & deferred copy rules
        precondition(SelectionReader.nonemptySelection(nil) == nil); passed += 1
        precondition(SelectionReader.nonemptySelection("") == nil); passed += 1
        precondition(SelectionReader.nonemptySelection(" \n\t") == nil); passed += 1
        precondition(SelectionReader.nonemptySelection(" selected text ") == " selected text "); passed += 1
        precondition(SelectionReader.isIgnoredChromeRole("AXScrollBar")); passed += 1
        precondition(SelectionReader.isIgnoredChromeRole("AXTitleBar")); passed += 1
        precondition(!SelectionReader.isIgnoredChromeRole("AXStaticText")); passed += 1
        precondition(!SelectionReader.isIgnoredChromeRole("AXWebArea")); passed += 1

        let largeDrag = SelectionGestureKind.drag(midPoint: NSPoint(x: 100, y: 100), distance: 40)
        let tinyDrag = SelectionGestureKind.drag(midPoint: NSPoint(x: 100, y: 100), distance: 5)
        precondition(!SelectionReader.shouldAllowDeferredCopy(bundleID: "com.apple.finder", gesture: largeDrag, isSecureField: false, isIgnoredChrome: false, isPDFOrDocumentSurface: false, copyFallbackEnabled: true, canCopy: true)); passed += 1
        precondition(!SelectionReader.shouldAllowDeferredCopy(bundleID: "com.apple.Preview", gesture: largeDrag, isSecureField: true, isIgnoredChrome: false, isPDFOrDocumentSurface: true, copyFallbackEnabled: true, canCopy: true)); passed += 1
        precondition(!SelectionReader.shouldAllowDeferredCopy(bundleID: "com.apple.Preview", gesture: tinyDrag, isSecureField: false, isIgnoredChrome: false, isPDFOrDocumentSurface: true, copyFallbackEnabled: true, canCopy: true)); passed += 1
        precondition(!SelectionReader.shouldAllowDeferredCopy(bundleID: "com.apple.Preview", gesture: largeDrag, isSecureField: false, isIgnoredChrome: false, isPDFOrDocumentSurface: true, copyFallbackEnabled: false, canCopy: true)); passed += 1
        precondition(!SelectionReader.shouldAllowDeferredCopy(bundleID: "com.apple.Preview", gesture: largeDrag, isSecureField: false, isIgnoredChrome: false, isPDFOrDocumentSurface: true, copyFallbackEnabled: true, canCopy: false)); passed += 1
        precondition(SelectionReader.shouldAllowDeferredCopy(bundleID: "com.apple.Preview", gesture: largeDrag, isSecureField: false, isIgnoredChrome: false, isPDFOrDocumentSurface: true, copyFallbackEnabled: true, canCopy: true)); passed += 1
        precondition(SelectionReader.shouldAllowDeferredCopy(bundleID: "com.apple.Safari", gesture: .multiClick(count: 2), isSecureField: false, isIgnoredChrome: false, isPDFOrDocumentSurface: true, copyFallbackEnabled: true, canCopy: true)); passed += 1

        // SelectionSnapshot window & PID isolation
        var snapshot = SelectionSnapshot()
        snapshot.store("selected", source: 100, windowKey: "TabA|doc1|0:0:800:600", at: 10)
        precondition(snapshot.recentText(source: 100, windowKey: "TabA|doc1|0:0:800:600", at: 11) == "selected"); passed += 1
        precondition(snapshot.recentText(source: 100, windowKey: "TabB|doc2|0:0:800:600", at: 11) == nil); passed += 1
        precondition(snapshot.recentText(source: 200, windowKey: "TabA|doc1|0:0:800:600", at: 11) == nil); passed += 1
        precondition(snapshot.recentText(source: 100, windowKey: "TabA|doc1|0:0:800:600", at: 14) == nil); passed += 1
        snapshot.clear()
        precondition(snapshot.recentText(source: 100, windowKey: "TabA|doc1|0:0:800:600", at: 11) == nil); passed += 1

        // SelectionGestureTracker
        var tracker = SelectionGestureTracker()
        let winFrame = CGRect(x: 100, y: 100, width: 800, height: 600)
        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 1, pid: 10, windowFrame: winFrame, at: 1.0)
        precondition(tracker.resolveMouseUp(at: NSPoint(x: 201, y: 201), clickCount: 1, modifiers: [], pid: 10, windowFrame: winFrame, at: 1.1) == nil); passed += 1

        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 1, pid: 10, windowFrame: winFrame, at: 2.0)
        let dragResult = tracker.resolveMouseUp(at: NSPoint(x: 260, y: 200), clickCount: 1, modifiers: [], pid: 10, windowFrame: winFrame, at: 2.3)
        precondition(dragResult == .drag(midPoint: NSPoint(x: 230, y: 200), distance: 60)); passed += 1

        let movedFrame = CGRect(x: 160, y: 100, width: 800, height: 600)
        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 1, pid: 10, windowFrame: winFrame, at: 3.0)
        precondition(tracker.resolveMouseUp(at: NSPoint(x: 260, y: 200), clickCount: 1, modifiers: [], pid: 10, windowFrame: movedFrame, at: 3.2) == nil); passed += 1

        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 2, pid: 10, windowFrame: winFrame, at: 4.0)
        precondition(tracker.resolveMouseUp(at: NSPoint(x: 200, y: 200), clickCount: 2, modifiers: [], pid: 10, windowFrame: winFrame, at: 4.1) == .multiClick(count: 2)); passed += 1

        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 1, pid: 10, windowFrame: winFrame, at: 5.0)
        precondition(tracker.resolveMouseUp(at: NSPoint(x: 200, y: 200), clickCount: 1, modifiers: [.shift], pid: 10, windowFrame: winFrame, at: 5.1) == .shiftClick); passed += 1

        tracker.recordMouseDown(at: NSPoint(x: 200, y: 200), clickCount: 1, pid: 10, windowFrame: winFrame, at: 6.0)
        precondition(tracker.resolveMouseUp(at: NSPoint(x: 260, y: 200), clickCount: 1, modifiers: [], pid: 20, windowFrame: winFrame, at: 6.2) == nil); passed += 1

        // HelperPresentationKey deduplication
        let k1 = HelperPresentationKey(pid: 10, windowKey: "w1", text: "hello", deferredCopy: false)
        let k2 = HelperPresentationKey(pid: 10, windowKey: "w1", text: "hello", deferredCopy: false)
        let k3 = HelperPresentationKey(pid: 10, windowKey: "w2", text: "hello", deferredCopy: false)
        precondition(k1 == k2 && k1 != k3); passed += 1

        // Stage 1: LanguageDetector
        let enPair = LanguageDetector.resolvePair(for: "The quick brown fox jumps over the lazy dog in the afternoon.", autoDetect: true, manualSource: "de", primaryTarget: "tr", secondaryTarget: "en")
        precondition(enPair.source == "en" && enPair.target == "tr"); passed += 1
        let trPair = LanguageDetector.resolvePair(for: "Bugün hava çok güzel ve yürüyüş yapmak istiyorum.", autoDetect: true, manualSource: "en", primaryTarget: "tr", secondaryTarget: "en")
        precondition(trPair.source == "tr" && trPair.target == "en" && trPair.autoSwapped); passed += 1
        let manualPair = LanguageDetector.resolvePair(for: "Bonjour tout le monde", autoDetect: false, manualSource: "fr", primaryTarget: "tr", secondaryTarget: "en")
        precondition(manualPair.source == "fr" && manualPair.target == "tr" && manualPair.detectedSource == nil); passed += 1

        // Stage 1: TextCleaner
        let pdfRaw = "This is a long aca-\ndemic sentence wrapped\nacross lines.\n\n- First item\n- Second item"
        precondition(TextCleaner.looksLikeHardWrappedPDF(pdfRaw)); passed += 1
        let pdfClean = TextCleaner.cleanPDFText(pdfRaw)
        precondition(pdfClean == "This is a long academic sentence wrapped across lines.\n\n- First item\n- Second item"); passed += 1
        let cleanProse = "First paragraph is already clean.\n\nSecond paragraph is also clean."
        precondition(!TextCleaner.looksLikeHardWrappedPDF(cleanProse)); passed += 1

        // Stage 1: AppExclusionStore
        precondition(AppExclusionStore.isExcluded(bundleID: "com.apple.terminal", entries: AppExclusionStore.defaultExcludedApps)); passed += 1
        precondition(!AppExclusionStore.isExcluded(bundleID: "com.apple.Safari", entries: AppExclusionStore.defaultExcludedApps)); passed += 1

        // Stage 2: SpeechPlayer & DictionaryLookup
        precondition(SpeechPlayer.bcp47Locale(for: "tr") == "tr-TR"); passed += 1
        precondition(SpeechPlayer.bcp47Locale(for: "zh-Hans") == "zh-CN"); passed += 1
        precondition(DictionaryLookup.isLookupCandidate("serendipity")); passed += 1
        precondition(!DictionaryLookup.isLookupCandidate("first line\nsecond line")); passed += 1
        precondition(!DictionaryLookup.isLookupCandidate("12345")); passed += 1

        // Stage 2: SessionHistoryStore (RAM-only, deduplicate, 20-item cap)
        let history = SessionHistoryStore(capacity: 20)
        for i in 1...25 {
            history.record(sourceText: "word \(i)", translatedText: "kelime \(i)", sourceLang: "en", targetLang: "tr", engineName: "Apple")
        }
        precondition(history.items.count == 20 && history.items.first?.sourceText == "word 25"); passed += 1
        history.record(sourceText: "word 10", translatedText: "kelime 10 yeni", sourceLang: "en", targetLang: "tr", engineName: "DeepL")
        precondition(history.items.count == 20 && history.items.first?.sourceText == "word 10" && history.items.first?.engineName == "DeepL"); passed += 1
        history.clear()
        precondition(history.items.isEmpty); passed += 1

        // Stage 2: ExternalTranslator request builders & response parsers
        let sampleInput = TranslationInput(text: "Good morning", source: "en", target: "tr")
        let settings = ExternalEngineSettings()
        let dlReq = try! ExternalTranslator.buildDeepLRequest(input: sampleInput, settings: settings, apiKey: "dl-key")
        precondition(dlReq.url?.absoluteString == "https://api-free.deepl.com/v2/translate"); passed += 1
        precondition(dlReq.value(forHTTPHeaderField: "Authorization") == "DeepL-Auth-Key dl-key"); passed += 1
        precondition((try! ExternalTranslator.parseDeepLResponse(#"{"translations":[{"text":"Günaydın"}]}"#.data(using: .utf8)!)) == "Günaydın"); passed += 1

        let oaiReq = try! ExternalTranslator.buildOpenAIRequest(input: sampleInput, settings: settings, apiKey: "oai-key")
        precondition(oaiReq.url?.absoluteString == "https://api.openai.com/v1/chat/completions"); passed += 1
        precondition((try! ExternalTranslator.parseOpenAIResponse(#"{"choices":[{"message":{"content":"Günaydın"}}]}"#.data(using: .utf8)!)) == "Günaydın"); passed += 1

        let gemReq = try! ExternalTranslator.buildGeminiRequest(input: sampleInput, settings: settings, apiKey: "gem-key")
        precondition(gemReq.value(forHTTPHeaderField: "x-goog-api-key") == "gem-key" && !(gemReq.url?.absoluteString.contains("gem-key") ?? true)); passed += 1
        precondition((try! ExternalTranslator.parseGeminiResponse(#"{"candidates":[{"content":{"parts":[{"text":"Günaydın"}]}}]}"#.data(using: .utf8)!)) == "Günaydın"); passed += 1

        let ollReq = try! ExternalTranslator.buildOllamaRequest(input: sampleInput, settings: settings)
        precondition(ollReq.url?.absoluteString == "http://127.0.0.1:11434/api/chat"); passed += 1
        precondition((try! ExternalTranslator.parseOllamaResponse(#"{"message":{"content":"Günaydın"}}"#.data(using: .utf8)!)) == "Günaydın"); passed += 1

        print("\(passed) kontrol geçti: girdi doğrulama, kısayol, seçim filtresi, jest/pencere yalıtımı, dil algılama, PDF temizliği, uygulama filtresi, ses/sözlük, oturum geçmişi ve dış çeviri motorları.")
    }

    static func renderShowcase(to directory: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.appearance = NSAppearance(named: .darkAqua)

        let outDir = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        func saveSnapshot<V: View>(_ view: V, to filename: String) {
            let root = view
                .environment(\.colorScheme, .dark)
                .preferredColorScheme(.dark)
            let hosting = NSHostingView(rootView: root)
            hosting.appearance = NSAppearance(named: .darkAqua)
            hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
            hosting.layoutSubtreeIfNeeded()
            let size = hosting.fittingSize

            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.appearance = NSAppearance(named: .darkAqua)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.contentView = hosting
            hosting.frame = NSRect(origin: .zero, size: size)
            hosting.layoutSubtreeIfNeeded()

            let scale: CGFloat = 2.0
            let pixelW = max(1, Int(size.width * scale))
            let pixelH = max(1, Int(size.height * scale))
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixelW,
                pixelsHigh: pixelH,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) else { return }
            rep.size = size

            NSGraphicsContext.saveGraphicsState()
            if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
                NSGraphicsContext.current = ctx
                hosting.displayIgnoringOpacity(hosting.bounds, in: ctx)
            }
            NSGraphicsContext.restoreGraphicsState()

            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: outDir.appendingPathComponent(filename), options: .atomic)
            }
            window.orderOut(nil)
        }

        // 1. Compact reading card + QuickAction pill
        let compactState = AppState()
        compactState.activeSource = "en"
        compactState.activeTarget = "tr"
        compactState.detectedLanguage = "en"
        compactState.text = "Turn your system of record into a system of action. Every Jira plan comes with the AI tools you need to activate your team, wherever they work."
        compactState.result = "Kayıt sisteminizi bir eylem sistemine dönüştürün. Her Jira planı, nerede çalışırlarsa çalışsınlar ekibinizi harekete geçirmek için ihtiyaç duyduğunuz yapay zeka araçlarıyla birlikte gelir."
        compactState.dictionaryDefinition = "system of record (noun): an authoritative data source for a given data element or piece of information."
        compactState.message = "Apple Çeviri · EN → TR"

        let compactShowcase = ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.08, blue: 0.13), Color(red: 0.08, green: 0.14, blue: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Text("1. Select text anywhere")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                    QuickActionView(state: compactState, translate: {})
                        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("2. Full translation pops open cleanly — auto-sized with zero clipping")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                    CompactResultView(state: compactState, expand: {}, close: {}, onResize: {})
                        .shadow(color: .black.opacity(0.55), radius: 22, y: 10)
                }
            }
            .padding(36)
        }
        saveSnapshot(compactShowcase, to: "compact-card.png")

        // 2. Main Panel + RAM Session History side-by-side
        let panelState = AppState()
        panelState.activeSource = "en"
        panelState.activeTarget = "tr"
        panelState.detectedLanguage = "en"
        panelState.text = "Accessibility IPC runs off the main thread."
        panelState.result = "Erişilebilirlik IPC çağrıları ana iş parçacığı dışında çalışır."
        panelState.dictionaryDefinition = "stall (verb): stop or cause to stop making progress."
        panelState.message = "Apple Çeviri · EN → TR"

        let historyState = AppState()
        historyState.history.record(
            sourceText: "Zero background clipboard polling or idle CPU wakeups.",
            translatedText: "Arka planda sıfır pano taraması veya boşta CPU uyandırması.",
            sourceLang: "en", targetLang: "tr", engineName: "Apple"
        )
        historyState.history.record(
            sourceText: "Bu mimari düşük pil tüketimi için tasarlandı.",
            translatedText: "This architecture is designed for low battery consumption.",
            sourceLang: "tr", targetLang: "en", engineName: "DeepL"
        )
        historyState.history.record(
            sourceText: "Datenschutz hat oberste Priorität auf diesem Gerät.",
            translatedText: "Bu cihazda gizlilik en yüksek önceliğe sahiptir.",
            sourceLang: "de", targetLang: "tr", engineName: "Ollama"
        )
        historyState.historyVisible = true

        let mainShowcase = ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.08, blue: 0.13), Color(red: 0.08, green: 0.14, blue: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(alignment: .top, spacing: 24) {
                PanelView(state: panelState, close: {})
                    .shadow(color: .black.opacity(0.55), radius: 24, y: 12)
                PanelView(state: historyState, close: {})
                    .shadow(color: .black.opacity(0.55), radius: 24, y: 12)
            }
            .padding(36)
        }
        saveSnapshot(mainShowcase, to: "main-panel.png")

        // 3. Settings: Multi-engine + Language + App Exclusions
        let settingsState = AppState()
        settingsState.settingsVisible = true

        let settingsShowcase = ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.08, blue: 0.13), Color(red: 0.08, green: 0.14, blue: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(alignment: .top, spacing: 24) {
                PanelView(state: settingsState, close: {})
                    .shadow(color: .black.opacity(0.55), radius: 24, y: 12)
                VStack(alignment: .leading, spacing: 14) {
                    Text("Multi-Engine & Privacy Controls")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    VStack(alignment: .leading, spacing: 10) {
                        featureBadge("Apple Translation", "Offline on-device default", "cpu")
                        featureBadge("DeepL / OpenAI / Gemini", "API keys stored in macOS Keychain", "key.fill")
                        featureBadge("Ollama (Local LLM)", "Private local model endpoint", "desktopcomputer")
                        featureBadge("App Exclusion List", "Auto-disabled in Terminal, Xcode, VS Code", "app.badge.checkmark")
                        featureBadge("PDF Smart Cleaner", "Joins broken lines & hyphenations", "doc.text.magnifyingglass")
                    }
                }
                .padding(24)
                .frame(width: 340, alignment: .leading)
                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 22, y: 10)
            }
            .padding(36)
        }
        saveSnapshot(settingsShowcase, to: "settings-engines.png")
        print("Rendered showcase images to \(outDir.path)")
    }

    private static func featureBadge(_ title: String, _ subtitle: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.teal)
                .frame(width: 30, height: 30)
                .background(Color.teal.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }
}
