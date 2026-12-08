import SwiftUI
import Translation
import ApplicationServices
import ServiceManagement

struct TranslationInput: Equatable {
    let text: String
    let source: String
    let target: String
    static func validated(_ text: String, source: String, target: String) throws -> Self {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw InputError.empty }
        guard clean.count <= 12000 else { throw InputError.tooLong }
        guard source != target else { throw InputError.sameLanguage }
        return Self(text: clean, source: source, target: target)
    }
}

enum InputError: LocalizedError {
    case empty, tooLong, sameLanguage
    var errorDescription: String? {
        switch self {
        case .empty: return "Çevirmek için metin yazın veya bir uygulamada metin seçin."
        case .tooLong: return "Tek seferde en fazla 12.000 karakter çevrilebilir."
        case .sameLanguage: return "Kaynak ve hedef dil farklı olmalı."
        }
    }
}

@MainActor final class AppState: ObservableObject {
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginMessage = ""
    @Published var loginNeedsApproval = false

    func refreshLoginStatus() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled
        loginNeedsApproval = status == .requiresApproval
        switch status {
        case .enabled: loginMessage = "Açık · Oturum açtığında menü çubuğunda hazır olur."
        case .requiresApproval: loginMessage = "macOS onayı gerekiyor. Giriş Öğeleri bölümünden izin ver."
        case .notFound: loginMessage = "Uygulama bulunamadı. Kurulu Luma.app üzerinden tekrar dene."
        default: loginMessage = "Kapalı · Uygulamayı kendin açman gerekiyor."
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            refreshLoginStatus()
        } catch {
            refreshLoginStatus()
            loginMessage = "Başlangıç ayarı değiştirilemedi: \(error.localizedDescription)"
        }
    }

    @Published var shortcut: Shortcut = {
        guard let data = UserDefaults.standard.data(forKey: "shortcut"),
              let value = try? JSONDecoder().decode(Shortcut.self, from: data) else { return .standard }
        return value
    }()
    @Published var shortcutStatus = ""
    @Published var copyFallback = UserDefaults.standard.object(forKey: "copyFallback") as? Bool ?? true {
        didSet { UserDefaults.standard.set(copyFallback, forKey: "copyFallback") }
    }
    var powerSettingsChanged: (() -> Void)?
    @Published var energySaving = UserDefaults.standard.object(forKey: "energySaving") as? Bool ?? true {
        didSet { UserDefaults.standard.set(energySaving, forKey: "energySaving"); powerSettingsChanged?() }
    }
    @Published var selectionHelper = UserDefaults.standard.object(forKey: "selectionHelper") as? Bool ?? true {
        didSet { UserDefaults.standard.set(selectionHelper, forKey: "selectionHelper"); powerSettingsChanged?() }
    }
    @Published var rightClickHelper = UserDefaults.standard.object(forKey: "rightClickHelper") as? Bool ?? false {
        didSet { UserDefaults.standard.set(rightClickHelper, forKey: "rightClickHelper"); powerSettingsChanged?() }
    }
    @Published var autoDetectLanguage = UserDefaults.standard.object(forKey: "autoDetectLanguage") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoDetectLanguage, forKey: "autoDetectLanguage") }
    }
    @Published var cleanPDFLineBreaks = UserDefaults.standard.object(forKey: "cleanPDFLineBreaks") as? Bool ?? true {
        didSet { UserDefaults.standard.set(cleanPDFLineBreaks, forKey: "cleanPDFLineBreaks") }
    }
    @Published var compactMode = UserDefaults.standard.object(forKey: "compactMode") as? Bool ?? true {
        didSet { UserDefaults.standard.set(compactMode, forKey: "compactMode") }
    }
    @Published var excludedApps: [AppExclusionEntry] = AppExclusionStore.load() {
        didSet { AppExclusionStore.save(excludedApps) }
    }
    @Published var engineSettings: ExternalEngineSettings = ExternalEngineSettings.load() {
        didSet { engineSettings.save() }
    }

    let speechPlayer = SpeechPlayer()
    let history = SessionHistoryStore()

    var suspendShortcut: (() -> Void)?
    var resumeShortcut: (() -> Void)?
    @Published var isRecordingShortcut = false
    @Published var accessGranted = AXIsProcessTrusted()
    var changeShortcut: ((Shortcut) -> Bool)?
    var captureScreen: (() -> Void)?
    var speakResult: (() -> Void)?

    func saveShortcut(_ value: Shortcut) {
        if value == shortcut {
            _ = changeShortcut?(shortcut)
            shortcutStatus = "Bu kısayol zaten etkin: \(value.label)"
            return
        }
        guard changeShortcut?(value) == true else {
            _ = changeShortcut?(shortcut)
            shortcutStatus = "Bu kısayol kullanılamadı (başka bir uygulama veya sistem kullanıyor olabilir). Önceki kısayol korundu: \(shortcut.label)"
            return
        }
        shortcut = value
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: "shortcut")
        shortcutStatus = "Kaydedildi: \(value.label)"
    }

    func resetShortcutToDefault() {
        saveShortcut(.standard)
    }

    func addExcludedApp(_ entry: AppExclusionEntry) {
        guard !AppExclusionStore.isExcluded(bundleID: entry.bundleID, entries: excludedApps) else { return }
        excludedApps.append(entry)
    }

    func removeExcludedApp(_ bundleID: String) {
        excludedApps.removeAll { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    func resetExcludedApps() {
        excludedApps = AppExclusionStore.defaultExcludedApps
    }

    @Published var text = ""
    @Published var result = ""
    @Published var message = "Metin seçin veya Ayarlar’dan genel kısayol belirleyin."
    @Published var busy = false
    @Published var configuration: TranslationSession.Configuration?
    private var sessionConfiguration: TranslationSession.Configuration?
    private var externalTask: Task<Void, Never>?
    @Published var pending: TranslationInput?
    @Published var requestID = UUID()
    @Published var pinned = false
    @Published var settingsVisible = false
    @Published var historyVisible = false
    @Published var activeTranslationSurface: TranslationSurface = .full
    @Published var dictionaryDefinition = ""
    @Published var isSpeaking = false

    @Published var source: String { didSet { UserDefaults.standard.set(source, forKey: "source") } }
    @Published var target: String { didSet { UserDefaults.standard.set(target, forKey: "target") } }
    @Published var secondaryTarget: String { didSet { UserDefaults.standard.set(secondaryTarget, forKey: "secondaryTarget") } }
    @Published var activeSource: String
    @Published var activeTarget: String
    @Published var detectedLanguage: String?
    @Published var theme: String { didSet { UserDefaults.standard.set(theme, forKey: "theme") } }
    @Published var fontSize: Double { didSet { UserDefaults.standard.set(fontSize, forKey: "fontSize") } }

    init() {
        let savedSource = UserDefaults.standard.string(forKey: "source") ?? "en"
        let savedTarget = UserDefaults.standard.string(forKey: "target") ?? "tr"
        let savedSecondary = UserDefaults.standard.string(forKey: "secondaryTarget") ?? "en"
        source = savedSource
        target = savedTarget
        secondaryTarget = savedSecondary
        activeSource = savedSource
        activeTarget = savedTarget
        theme = UserDefaults.standard.string(forKey: "theme") ?? "system"
        fontSize = UserDefaults.standard.object(forKey: "fontSize") as? Double ?? 16
        refreshLoginStatus()

        speechPlayer.onStateChange = { [weak self] speaking in
            self?.isSpeaking = speaking
        }
        speakResult = { [weak self] in
            guard let self, !self.result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            self.speechPlayer.toggleSpeak(self.result, languageCode: self.activeTarget)
        }
    }

    func invalidate() {
        externalTask?.cancel()
        externalTask = nil
        speechPlayer.stop()
        requestID = UUID()
        pending = nil
        configuration = nil
        busy = false
        dictionaryDefinition = ""
    }

    func start(respectAutoDetect: Bool = true) {
        invalidate()
        result = ""

        let cleaned = TextCleaner.normalizeIfNeeded(text, enabled: cleanPDFLineBreaks)
        if cleaned.wasCleaned {
            text = cleaned.text
        }

        let resolved = LanguageDetector.resolvePair(
            for: text,
            autoDetect: respectAutoDetect && autoDetectLanguage,
            manualSource: source,
            primaryTarget: target,
            secondaryTarget: secondaryTarget
        )
        activeSource = resolved.source
        activeTarget = resolved.target
        detectedLanguage = resolved.detectedSource

        do {
            let validated = try TranslationInput.validated(text, source: activeSource, target: activeTarget)
            pending = validated
            dictionaryDefinition = DictionaryLookup.lookup(validated.text) ?? ""

            if engineSettings.provider == .apple {
                let sourceLanguage = Locale.Language(identifier: activeSource)
                let targetLanguage = Locale.Language(identifier: activeTarget)
                var next = sessionConfiguration ?? .init(source: sourceLanguage, target: targetLanguage)
                next.source = sourceLanguage
                next.target = targetLanguage
                next.invalidate()
                sessionConfiguration = next
                configuration = next
                busy = true
                message = "Dil desteği kontrol ediliyor…"
            } else {
                configuration = nil
                busy = true
                let provider = engineSettings.provider
                let snapshotSettings = engineSettings
                let id = requestID
                message = "\(provider.displayName) ile çevriliyor…"
                externalTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    do {
                        let translated = try await ExternalTranslator.translate(validated, settings: snapshotSettings)
                        guard self.requestID == id, !Task.isCancelled else { return }
                        self.result = translated
                        self.message = "\(provider.shortName) · \(LanguageCatalog.shortLabel(for: validated.source)) → \(LanguageCatalog.shortLabel(for: validated.target))"
                        self.busy = false
                        self.history.record(
                            sourceText: validated.text,
                            translatedText: translated,
                            sourceLang: validated.source,
                            targetLang: validated.target,
                            engineName: provider.shortName
                        )
                    } catch {
                        guard self.requestID == id, !Task.isCancelled else { return }
                        self.busy = false
                        self.message = error.localizedDescription
                    }
                }
            }
        } catch {
            message = error.localizedDescription
        }
    }

    func swapActiveLanguagesAndRetranslate() {
        let nextSource = activeTarget
        let nextTarget = activeSource
        source = nextSource
        target = nextTarget
        activeSource = nextSource
        activeTarget = nextTarget
        detectedLanguage = nil
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            start(respectAutoDetect: false)
        }
    }

    func restoreFromHistory(_ item: TranslationHistoryItem) {
        invalidate()
        text = item.sourceText
        result = item.translatedText
        activeSource = item.sourceLang
        activeTarget = item.targetLang
        source = item.sourceLang
        target = item.targetLang
        detectedLanguage = nil
        dictionaryDefinition = DictionaryLookup.lookup(item.sourceText) ?? ""
        historyVisible = false
        settingsVisible = false
        message = "\(item.engineName) · Geçmişten geri yüklendi"
    }

    func translate(using session: TranslationSession) async {
        guard engineSettings.provider == .apple, let input = pending else { return }
        let id = requestID
        do {
            let availability = await LanguageAvailability().status(from: .init(identifier: input.source), to: .init(identifier: input.target))
            guard requestID == id, !Task.isCancelled else { return }
            guard availability != .unsupported else {
                busy = false
                message = "Apple Çeviri \(LanguageCatalog.name(for: input.source)) → \(LanguageCatalog.name(for: input.target)) çiftini desteklemiyor."
                return
            }
            message = availability == .installed ? "Çevriliyor…" : "Dil paketi gerekiyor. macOS indirme onayı gösterebilir."
            try await session.prepareTranslation()
            guard requestID == id, !Task.isCancelled else { return }
            let response = try await session.translate(input.text)
            guard requestID == id, !Task.isCancelled else { return }
            result = response.targetText
            message = "Apple Çeviri · \(LanguageCatalog.shortLabel(for: input.source)) → \(LanguageCatalog.shortLabel(for: input.target))"
            busy = false
            history.record(
                sourceText: input.text,
                translatedText: response.targetText,
                sourceLang: input.source,
                targetLang: input.target,
                engineName: "Apple"
            )
        } catch {
            guard requestID == id, !Task.isCancelled else { return }
            busy = false
            message = "Çeviri tamamlanamadı: \(error.localizedDescription)"
        }
    }
}
