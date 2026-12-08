import SwiftUI
import Translation
import AppKit
import ApplicationServices
import ServiceManagement

struct PanelView: View {
    @ObservedObject var state: AppState
    let close: () -> Void
    @State private var runningApps: [AppExclusionEntry] = []
    @State private var apiKeyDraft = ""
    @State private var apiKeySaved = false
    @State private var apiKeyStatus = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(nsImage: Brand.logo).resizable().interpolation(.high).frame(width: 27, height: 27).accessibilityHidden(true)
                Text(headerTitle).font(.system(size: 15, weight: .semibold))
                Spacer()
                if !state.settingsVisible && !state.historyVisible {
                    tool(state.pinned ? "pin.fill" : "pin", "Pencereyi sabitle") { state.pinned.toggle() }
                }
                tool(state.historyVisible ? "arrow.left" : "clock.arrow.circlepath", state.historyVisible ? "Çeviriye dön" : "Oturum geçmişi") {
                    state.settingsVisible = false
                    state.historyVisible.toggle()
                }
                tool(state.settingsVisible ? "arrow.left" : "slider.horizontal.3", state.settingsVisible ? "Çeviriye dön" : "Ayarlar") {
                    state.historyVisible = false
                    state.accessGranted = AXIsProcessTrusted()
                    state.refreshLoginStatus()
                    if !state.settingsVisible {
                        runningApps = AppExclusionStore.runningExternalApps(excluding: state.excludedApps)
                        refreshKeyStatus()
                    }
                    state.settingsVisible.toggle()
                }
                tool("xmark", "Kapat · Esc", action: close)
            }.padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 16)
            Divider().padding(.horizontal, 22)
            ScrollView {
                if state.settingsVisible { settingsContent }
                else if state.historyVisible {
                    SessionHistoryView(store: state.history) { item in
                        state.restoreFromHistory(item)
                    }.padding(22)
                }
                else { translationContent }
            }.scrollIndicators(.hidden)
        }.frame(width: 420, height: 510)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.primary.opacity(0.09), lineWidth: 1))
            .preferredColorScheme(state.theme == "system" ? nil : state.theme == "dark" ? .dark : .light)
            .translationTask(state.configuration) { session in
                guard state.activeTranslationSurface == .full else { return }
                await state.translate(using: session)
            }
            .onChange(of: state.source) { resetForLanguage() }
            .onChange(of: state.target) { resetForLanguage() }
            .onChange(of: state.excludedApps) {
                runningApps = AppExclusionStore.runningExternalApps(excluding: state.excludedApps)
            }
            .onChange(of: state.engineSettings.provider) {
                refreshKeyStatus()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                state.accessGranted = AXIsProcessTrusted()
                state.refreshLoginStatus()
            }
            .onExitCommand {
                if !state.isRecordingShortcut {
                    close()
                }
            }
    }

    private var headerTitle: String {
        if state.settingsVisible { return "Ayarlar" }
        if state.historyVisible { return "Geçmiş" }
        return "Luma"
    }

    private func refreshKeyStatus() {
        let provider = state.engineSettings.provider
        apiKeyDraft = ""
        apiKeySaved = provider.requiresAPIKey ? KeychainStore.hasKey(for: provider) : false
        apiKeyStatus = ""
    }

    private var translationContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 6) {
                if state.autoDetectLanguage {
                    let badge = state.detectedLanguage.map { "Otomatik (\(LanguageCatalog.shortLabel(for: $0)))" } ?? "Otomatik"
                    Text(badge)
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                } else {
                    Picker("Kaynak", selection: $state.source) {
                        ForEach(LanguageCatalog.all) { Text($0.name).tag($0.code) }
                    }.labelsHidden()
                }
                Button {
                    if state.autoDetectLanguage {
                        state.swapActiveLanguagesAndRetranslate()
                    } else {
                        let old = state.source; state.source = state.target; state.target = old
                    }
                } label: {
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 26, height: 28)
                }.buttonStyle(.plain).help("Dilleri değiştir")
                Picker("Hedef", selection: $state.target) {
                    ForEach(LanguageCatalog.all) { Text($0.name).tag($0.code) }
                }.labelsHidden()
                Spacer(minLength: 0)
                Text(state.engineSettings.provider.shortName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.primary.opacity(0.05), in: Capsule())
            }.controlSize(.small)

            VStack(alignment: .leading, spacing: 8) {
                caption("KAYNAK", trailing: "\(state.text.count) / 12.000")
                TextEditor(text: Binding(get: { state.text }, set: {
                    state.invalidate(); state.result = ""; state.text = $0; state.message = "Hazır olduğunda Çevir’e bas."
                })).font(.system(size: state.fontSize - 1)).scrollContentBackground(.hidden)
                    .padding(10).frame(height: 84)
                    .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Çevrilecek metin")
            }

            HStack(spacing: 10) {
                tool("doc.on.clipboard", "Panodan yapıştır") {
                    state.invalidate(); state.result = ""
                    if let text = NSPasteboard.general.string(forType: .string) { state.text = text; state.message = "Metin yapıştırıldı." }
                    else { state.message = "Panoda metin bulunamadı." }
                }
                tool("viewfinder", "Ekrandan alan çevir") { state.captureScreen?() }
                Spacer()
                if state.busy {
                    ProgressView().controlSize(.small)
                    Button("İptal") { state.invalidate(); state.message = "İptal edildi." }.buttonStyle(.plain).font(.caption)
                }
                Button { state.start() } label: {
                    HStack(spacing: 8) { Text("Çevir"); Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)) }
                        .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 15).padding(.vertical, 9)
                        .foregroundStyle(Color.black.opacity(0.9)).background(Color.teal, in: Capsule())
                }.buttonStyle(.plain).keyboardShortcut(.return, modifiers: .command)
            }

            Divider()
            caption("ÇEVİRİ", trailing: "")
            Text(state.result.isEmpty ? (state.busy ? "Çevriliyor…" : "Bir metin, yeni bir anlam.") : state.result)
                .font(.system(size: state.fontSize + 2, weight: .regular)).lineSpacing(4)
                .foregroundStyle(state.result.isEmpty ? .secondary : .primary)
                .textSelection(.enabled).frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)

            if !state.dictionaryDefinition.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    caption("SÖZLÜK", trailing: "")
                    Text(state.dictionaryDefinition)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            }

            HStack(alignment: .top, spacing: 8) {
                Text(state.message).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !state.result.isEmpty, let speak = state.speakResult {
                    Button(action: speak) {
                        Image(systemName: state.isSpeaking ? "stop.circle" : "speaker.wave.2")
                            .font(.system(size: 13))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .help(state.isSpeaking ? "Seslendirmeyi durdur" : "Seslendir")
                    .accessibilityLabel(state.isSpeaking ? "Seslendirmeyi durdur" : "Çeviriyi seslendir")
                }
                Button {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(state.result, forType: .string)
                    state.message = "Çeviri kopyalandı."
                } label: { Image(systemName: "square.on.square").font(.system(size: 14)).frame(width: 28, height: 28) }
                .buttonStyle(.plain).disabled(state.result.isEmpty).help("Çeviriyi kopyala").accessibilityLabel("Çeviriyi kopyala")
            }
        }.padding(22)
    }

    private var settingsContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            settingsSection("ÇEVİRİ MOTORU") {
                Picker("Motor", selection: $state.engineSettings.provider) {
                    ForEach(TranslationProviderKind.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }

                if state.engineSettings.provider.requiresAPIKey {
                    HStack(spacing: 8) {
                        SecureField("API anahtarı (Keychain’de saklanır)", text: $apiKeyDraft)
                            .textFieldStyle(.roundedBorder)
                        Button("Kaydet") {
                            let ok = KeychainStore.save(key: apiKeyDraft, for: state.engineSettings.provider)
                            apiKeyDraft = ""
                            apiKeySaved = KeychainStore.hasKey(for: state.engineSettings.provider)
                            apiKeyStatus = ok ? "Keychain’e kaydedildi." : "Geçerli bir anahtar girin."
                        }.disabled(apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if apiKeySaved {
                            Button("Sil") {
                                KeychainStore.delete(for: state.engineSettings.provider)
                                apiKeySaved = false
                                apiKeyStatus = "Anahtar silindi."
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        Image(systemName: apiKeySaved ? "checkmark.shield" : "key")
                            .foregroundStyle(apiKeySaved ? Color.teal : .secondary)
                        Text(apiKeyStatus.isEmpty ? (apiKeySaved ? "API anahtarı Keychain’de kayıtlı." : "Henüz API anahtarı kayıtlı değil.") : apiKeyStatus)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                switch state.engineSettings.provider {
                case .apple:
                    Text("Tamamen çevrimdışı ve ücretsiz Apple dil paketleri kullanılır.")
                        .font(.caption).foregroundStyle(.secondary)
                case .deepl:
                    Toggle("DeepL Free API kullan (api-free.deepl.com)", isOn: $state.engineSettings.deeplUseFreeEndpoint)
                case .openai:
                    TextField("Model", text: $state.engineSettings.openaiModel).textFieldStyle(.roundedBorder)
                    TextField("Base URL", text: $state.engineSettings.openaiBaseURL).textFieldStyle(.roundedBorder)
                case .gemini:
                    TextField("Model", text: $state.engineSettings.geminiModel).textFieldStyle(.roundedBorder)
                case .ollama:
                    TextField("Ollama URL", text: $state.engineSettings.ollamaBaseURL).textFieldStyle(.roundedBorder)
                    TextField("Model", text: $state.engineSettings.ollamaModel).textFieldStyle(.roundedBorder)
                }
            }

            settingsSection("DİL VE OKUMA") {
                Toggle("Otomatik dil algıla", isOn: $state.autoDetectLanguage)
                if state.autoDetectLanguage {
                    Picker("Ana hedef dildeki metni şuna çevir", selection: $state.secondaryTarget) {
                        ForEach(LanguageCatalog.all) { Text($0.name).tag($0.code) }
                    }
                }
                Toggle("Kompakt okuma kartında göster", isOn: $state.compactMode)
                Toggle("PDF satır sonlarını temizle", isOn: $state.cleanPDFLineBreaks)
            }

            settingsSection("KISAYOL VE SEÇİM") {
                ShortcutRecorder(state: state).frame(height: 30)
                if state.shortcut != .standard {
                    Button("Varsayılana dön (\(Shortcut.standard.label))") {
                        state.resetShortcutToDefault()
                    }.font(.caption)
                }
                if !state.shortcutStatus.isEmpty {
                    Text(state.shortcutStatus).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Toggle("Metin seçince mini kutuyu göster", isOn: $state.selectionHelper)
                Toggle("Seçili metinde sağ tık kutusu", isOn: $state.rightClickHelper)
                Toggle("PDF seçim uyumluluğu (yalnızca Çevir’de)", isOn: $state.copyFallback)
            }

            settingsSection("HARİÇ TUTULAN UYGULAMALAR") {
                Text("Bu uygulamalarda otomatik kutu açılmaz; kısayol her yerde çalışır.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                FlowChipsView(entries: state.excludedApps) { bundleID in
                    state.removeExcludedApp(bundleID)
                }
                HStack(spacing: 10) {
                    Menu("Çalışan uygulama ekle") {
                        if runningApps.isEmpty {
                            Text("Eklenecek açık uygulama yok")
                        } else {
                            ForEach(runningApps) { app in
                                Button(app.displayName) { state.addExcludedApp(app) }
                            }
                        }
                    }
                    Button("Varsayılanlar") { state.resetExcludedApps() }
                }.font(.caption)
            }

            settingsSection("BAŞLANGIÇ") {
                Toggle("Mac açıldığında çalıştır", isOn: Binding(get: { state.launchAtLogin }, set: { state.setLaunchAtLogin($0) }))
                Text(state.loginMessage).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if state.loginNeedsApproval { Button("Giriş öğeleri ayarını aç") { SMAppService.openSystemSettingsLoginItems() } }
            }

            settingsSection("GÖRÜNÜM") {
                Picker("Tema", selection: $state.theme) { Text("Sistem").tag("system"); Text("Açık").tag("light"); Text("Koyu").tag("dark") }
                HStack { Text("Yazı boyutu").font(.callout); Slider(value: $state.fontSize, in: 13...24, step: 1); Text("\(Int(state.fontSize))").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            }

            settingsSection("ERİŞİM") {
                Label(state.accessGranted ? "Seçili metin erişimi açık" : "Seçili metin erişimi kapalı", systemImage: state.accessGranted ? "checkmark.circle" : "lock")
                    .font(.callout).foregroundStyle(state.accessGranted ? Color.teal : .secondary)
                Button("Erişim iznini kontrol et") { SelectionReader.requestPermission(); state.accessGranted = AXIsProcessTrusted() }
                if !state.accessGranted {
                    Text("Eski kaydı kaldırıp şu uygulamayı Erişilebilirlik’e ekle:\n\(Bundle.main.bundlePath)")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button("Erişilebilirlik ayarını aç") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                        Button("Finder’da göster") {
                            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        }
                    }
                }
            }
        }.toggleStyle(.switch).controlSize(.small).padding(22)
    }

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) { caption(title, trailing: ""); content() }
    }

    private func caption(_ text: String, trailing: String) -> some View {
        HStack { Text(text).tracking(1.4); Spacer(); Text(trailing).monospacedDigit() }.font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
    }

    private func tool(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary).frame(width: 28, height: 28).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(title).accessibilityLabel(title)
    }

    private func resetForLanguage() {
        state.invalidate()
        state.result = ""
        state.message = "Dil değişti. Yeniden çevirebilirsin."
    }
}

private struct FlowChipsView: View {
    let entries: [AppExclusionEntry]
    let onRemove: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(entries) { entry in
                HStack(spacing: 4) {
                    Text(entry.displayName)
                        .font(.system(size: 11))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Button { onRemove(entry.bundleID) } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                    }.buttonStyle(.plain).help("Listeden çıkar")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
            }
        }
    }
}
