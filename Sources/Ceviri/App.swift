import AppKit
import SwiftUI
import Carbon

final class TranslationPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct HelperContext {
    let source: NSRunningApplication
    let windowKey: String?
    let selectedText: String?
    let needsCopyFallback: Bool
    let openedByRightClick: Bool
    let presentationKey: HelperPresentationKey
}

public enum CeviriApp {
    @MainActor public static func main() {
        if CommandLine.arguments.contains("--self-test") { SelfCheck.run(); return }
        if let idx = CommandLine.arguments.firstIndex(of: "--render-showcase"),
           idx + 1 < CommandLine.arguments.count {
            SelfCheck.renderShowcase(to: CommandLine.arguments[idx + 1])
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let state = AppState()
    let hotkey = GlobalHotKey()
    var statusItem: NSStatusItem!
    var panel: TranslationPanel!
    var compactPanel: TranslationPanel?
    private var compactAnchorPoint: NSPoint?
    var clickMonitor: Any?
    var workspaceObserver: NSObjectProtocol?
    var helper: NSPanel?
    private var helperContext: HelperContext?
    private var lastExternalApplication: NSRunningApplication?
    var selectionTask: Task<Void, Never>?
    var mouseDownTask: Task<Void, Never>?
    var rightClickTask: Task<Void, Never>?
    var selectionSnapshot = SelectionSnapshot()
    var gestureTracker = SelectionGestureTracker()
    var captureTask: Task<Void, Never>?
    var captureGeneration = UUID()
    var screenCaptureInProgress = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        terminateDuplicateInstances()

        panel = TranslationPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 510),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.title = "Luma"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: PanelView(state: state, close: { [weak self] in self?.hide() }))

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = Brand.menuIcon
        let menu = NSMenu()
        menu.addItem(withTitle: "Luma’yı aç", action: #selector(openPanel), keyEquivalent: "")
        menu.addItem(withTitle: "Seçili metni çevir", action: #selector(captureSelection), keyEquivalent: "")
        menu.addItem(withTitle: "Ekrandan alan çevir", action: #selector(triggerScreenCapture), keyEquivalent: "")
        menu.addItem(withTitle: "Ayarlar", action: #selector(settings), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Çıkış", action: #selector(quit), keyEquivalent: "q")
        for item in menu.items { item.target = self }
        statusItem.menu = menu

        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        state.suspendShortcut = { [weak self] in self?.hotkey.unregister() }
        state.resumeShortcut = { [weak self] in
            guard let self else { return }
            if !self.hotkey.register(self.state.shortcut) {
                self.state.shortcutStatus = "Kısayol yeniden etkinleştirilemedi; başka bir birleşim seçin."
            }
        }
        state.changeShortcut = { [weak self] shortcut in self?.hotkey.register(shortcut) ?? false }
        state.captureScreen = { [weak self] in self?.translateScreen() }
        hotkey.action = { [weak self] in self?.captureSelection() }

        if !hotkey.register(state.shortcut) {
            state.message = "Genel kısayol kaydedilemedi; başka bir uygulama kullanıyor olabilir. Ayarlardan başka bir kısayol seçebilir veya menüden açabilirsiniz."
        }

        state.powerSettingsChanged = { [weak self] in self?.applyPowerSettings() }
        applyPowerSettings()

        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalApplication = front
        }

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                self?.handleActivatedApplication(app)
            }
        }

        state.accessGranted = AXIsProcessTrusted()
        SelectionDiagnostics.record("launch", granted: state.accessGranted, appBundleID: Bundle.main.bundleIdentifier, reason: state.shortcut.label)
        if !state.accessGranted { state.settingsVisible = true }

        let loginLaunch = NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?
            .forKeyword(AEKeyword(keyAELaunchedAsLogInItem))?.booleanValue ?? false
        if !loginLaunch { show() }
    }

    private func terminateDuplicateInstances() {
        let bundleID = Bundle.main.bundleIdentifier ?? "dev.local.ceviri"
        let myPID = ProcessInfo.processInfo.processIdentifier
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) where running.processIdentifier != myPID {
            running.terminate()
        }
    }

    private func handleActivatedApplication(_ application: NSRunningApplication?) {
        selectionTask?.cancel()
        selectionTask = nil
        mouseDownTask?.cancel()
        mouseDownTask = nil
        rightClickTask?.cancel()
        rightClickTask = nil
        gestureTracker.reset()
        selectionSnapshot.clear()

        if let application, application.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalApplication = application
            dismissHelper()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    func show() {
        compactPanel?.orderOut(nil)
        state.activeTranslationSurface = .full
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(
                x: max(frame.minX, min(mouse.x + 14, frame.maxX - size.width)),
                y: max(frame.minY, min(mouse.y - size.height - 12, frame.maxY - size.height))
            ))
        }
        panel.makeKeyAndOrderFront(nil)
        refreshMouseMonitoring()
    }

    func hide() {
        if state.isRecordingShortcut {
            state.isRecordingShortcut = false
            state.resumeShortcut?()
        }
        if state.busy || state.pending != nil { state.invalidate() }
        state.speechPlayer.stop()
        panel.orderOut(nil)
        refreshMouseMonitoring()
    }

    func showCompact(near anchorPoint: NSPoint? = nil) {
        if state.busy || state.pending != nil { state.invalidate() }
        panel.orderOut(nil)
        state.activeTranslationSurface = .compact
        compactAnchorPoint = anchorPoint ?? NSEvent.mouseLocation
        if compactPanel == nil {
            let compact = TranslationPanel(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 110),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            compact.isOpaque = false
            compact.backgroundColor = .clear
            compact.hasShadow = true
            compact.title = "Luma"
            compact.titleVisibility = .hidden
            compact.titlebarAppearsTransparent = true
            compact.isFloatingPanel = true
            compact.level = .floating
            compact.hidesOnDeactivate = false
            compact.isMovableByWindowBackground = true
            compact.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let hosting = NSHostingView(rootView: CompactResultView(
                state: state,
                expand: { [weak self] in self?.expandCompactToFull() },
                close: { [weak self] in self?.hideCompact() },
                onResize: { [weak self] in self?.resizeCompactPanel() }
            ))
            hosting.sizingOptions = [.intrinsicContentSize]
            compact.contentView = hosting
            compactPanel = compact
        }
        guard let compact = compactPanel else { return }
        compact.orderFrontRegardless()
        resizeCompactPanel()
        refreshMouseMonitoring()
    }

    func resizeCompactPanel() {
        guard let compact = compactPanel, compact.isVisible, let content = compact.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let fitted = content.fittingSize
        let point = compactAnchorPoint ?? NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }

        let targetWidth = max(420, fitted.width)
        let targetHeight = min(max(84, fitted.height), frame.height - 24)
        let x = max(frame.minX + 8, min(point.x - targetWidth / 2, frame.maxX - targetWidth - 8))
        let aboveY = point.y + 22
        let y = (aboveY + targetHeight <= frame.maxY - 8)
            ? aboveY
            : max(frame.minY + 8, point.y - targetHeight - 16)
        compact.setFrame(NSRect(x: x, y: y, width: targetWidth, height: targetHeight), display: true, animate: false)
    }

    func hideCompact() {
        if state.busy || state.pending != nil { state.invalidate() }
        state.speechPlayer.stop()
        compactPanel?.orderOut(nil)
        refreshMouseMonitoring()
    }

    func expandCompactToFull() {
        compactPanel?.orderOut(nil)
        state.activeTranslationSurface = .full
        show()
    }

    func dismissHelper() {
        helperContext = nil
        if helper?.isVisible == true {
            helper?.orderOut(nil)
        }
        refreshMouseMonitoring()
    }

    func applyPowerSettings() {
        selectionTask?.cancel()
        selectionTask = nil
        hotkey.setCompatibilityMonitoring(!state.energySaving)
        refreshMouseMonitoring()
    }

    func refreshMouseMonitoring() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        var mask: NSEvent.EventTypeMask = []
        if state.rightClickHelper { mask.insert(.rightMouseDown) }
        if state.selectionHelper { mask.formUnion([.leftMouseDown, .leftMouseUp]) }
        if panel.isVisible || compactPanel?.isVisible == true { mask.formUnion([.leftMouseDown, .rightMouseDown]) }
        if helper?.isVisible == true { mask.formUnion([.leftMouseDown, .rightMouseDown, .scrollWheel]) }
        guard !mask.isEmpty else { return }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handleMouseEvent(event) }
        }
    }

    func handleMouseEvent(_ event: NSEvent) {
        guard !screenCaptureInProgress else { return }

        if event.type == .scrollWheel {
            if helper?.isVisible == true { dismissHelper() }
            return
        }

        let point = NSEvent.mouseLocation
        if panel.isVisible && panel.frame.contains(point) { return }
        if let compact = compactPanel, compact.isVisible && compact.frame.contains(point) { return }
        if let helper, helper.isVisible && helper.frame.contains(point) { return }

        selectionTask?.cancel()
        selectionTask = nil

        if event.type == .leftMouseDown {
            mouseDownTask?.cancel()
            mouseDownTask = nil
            rightClickTask?.cancel()
            rightClickTask = nil
            selectionSnapshot.clear()
            dismissHelper()
            if panel.isVisible && !state.pinned && !state.busy { hide() }
            if compactPanel?.isVisible == true && !state.busy { hideCompact() }

            if state.selectionHelper,
               let source = NSWorkspace.shared.frontmostApplication,
               source.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                lastExternalApplication = source
                let pid = source.processIdentifier
                let clickCount = event.clickCount
                let downTime = ProcessInfo.processInfo.systemUptime
                gestureTracker.recordMouseDown(at: point, clickCount: clickCount, pid: pid, windowFrame: nil, at: downTime)
                mouseDownTask = Task { @MainActor [weak self] in
                    let info = await BackgroundAXWorker.focusedWindowInfo(pid: pid)
                    guard let self, !Task.isCancelled,
                          NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                    self.gestureTracker.recordMouseDown(at: point, clickCount: clickCount, pid: pid, windowFrame: info.frame, at: downTime)
                }
            } else {
                gestureTracker.reset()
            }
            return
        }

        if event.type == .leftMouseUp {
            mouseDownTask?.cancel()
            mouseDownTask = nil

            guard state.selectionHelper,
                  let source = NSWorkspace.shared.frontmostApplication,
                  source.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
                gestureTracker.reset()
                return
            }

            if AppExclusionStore.isExcluded(bundleID: source.bundleIdentifier, entries: state.excludedApps) {
                gestureTracker.reset()
                SelectionDiagnostics.record("selectionExcludedApp", granted: AXIsProcessTrusted(), appBundleID: source.bundleIdentifier)
                return
            }

            let pid = source.processIdentifier
            let clickCount = event.clickCount
            let modifiers = event.modifierFlags
            let now = ProcessInfo.processInfo.systemUptime

            selectionTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let windowInfo = await BackgroundAXWorker.focusedWindowInfo(pid: pid)
                guard !Task.isCancelled,
                      self.state.selectionHelper,
                      !self.screenCaptureInProgress,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }

                guard let gesture = self.gestureTracker.resolveMouseUp(
                    at: point,
                    clickCount: clickCount,
                    modifiers: modifiers,
                    pid: pid,
                    windowFrame: windowInfo.frame,
                    at: now
                ) else {
                    return
                }

                await self.runSelectionCheck(source: source, point: point, gesture: gesture, attempt: 1, delayMs: 80)
            }
            return
        }

        dismissHelper()
        if panel.isVisible && !state.pinned && !state.busy { hide() }
        if compactPanel?.isVisible == true && !state.busy { hideCompact() }

        if event.type == .rightMouseDown && state.rightClickHelper,
           let source = NSWorkspace.shared.frontmostApplication,
           source.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalApplication = source
            rightClickTask?.cancel()
            let pid = source.processIdentifier
            rightClickTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let result = await BackgroundAXWorker.inspect(pid: pid, points: [point])
                guard !Task.isCancelled,
                      self.state.rightClickHelper,
                      !self.screenCaptureInProgress,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }

                if result.isSecureField || result.isIgnoredChrome {
                    SelectionDiagnostics.record("rightClickIgnored", granted: AXIsProcessTrusted(), appBundleID: source.bundleIdentifier, method: result.method)
                    return
                }

                let now = ProcessInfo.processInfo.systemUptime
                if let text = result.text ?? self.selectionSnapshot.recentText(source: pid, windowKey: result.windowKey, at: now) {
                    SelectionDiagnostics.record("rightClick", granted: AXIsProcessTrusted(), appBundleID: source.bundleIdentifier, method: result.text != nil ? result.method : "snapshot", length: text.count)
                    self.showQuickAction(source: source, windowKey: result.windowKey, selectedText: text, needsCopyFallback: false, openedByRightClick: true, at: point)
                    return
                }

                let bundleID = source.bundleIdentifier
                let excluded = bundleID.map { SelectionReader.deferredCopyExcludedBundleIDs.contains($0) } ?? false
                let allowedSurface = result.isPDFOrDocumentSurface || (bundleID.map { SelectionReader.pdfAndBrowserBundleIDs.contains($0) } ?? false)
                if self.state.copyFallback, !excluded, allowedSurface, await BackgroundAXWorker.canCopySelection(pid: pid) {
                    guard !Task.isCancelled else { return }
                    SelectionDiagnostics.record("rightClickDeferredCopy", granted: AXIsProcessTrusted(), appBundleID: bundleID, method: "canCopyMenu")
                    self.showQuickAction(source: source, windowKey: result.windowKey, selectedText: nil, needsCopyFallback: true, openedByRightClick: true, at: point)
                } else {
                    SelectionDiagnostics.record("rightClickNoSelection", granted: AXIsProcessTrusted(), appBundleID: bundleID, method: result.method)
                }
            }
        }
    }

    private func runSelectionCheck(source: NSRunningApplication, point: NSPoint, gesture: SelectionGestureKind, attempt: Int, delayMs: Int) async {
        try? await Task.sleep(for: .milliseconds(delayMs))
        guard !Task.isCancelled,
              state.selectionHelper,
              !screenCaptureInProgress,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == source.processIdentifier else { return }

        var points = [point]
        if case .drag(let midPoint, _) = gesture {
            points.append(midPoint)
        }

        let result = await BackgroundAXWorker.inspect(pid: source.processIdentifier, points: points)
        guard !Task.isCancelled,
              state.selectionHelper,
              !screenCaptureInProgress,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == source.processIdentifier else { return }

        if result.isSecureField || result.isIgnoredChrome {
            selectionSnapshot.clear()
            SelectionDiagnostics.record("selectionIgnored", granted: AXIsProcessTrusted(), appBundleID: source.bundleIdentifier, method: result.method)
            return
        }

        if let text = result.text {
            let now = ProcessInfo.processInfo.systemUptime
            selectionSnapshot.store(text, source: source.processIdentifier, windowKey: result.windowKey, at: now)
            SelectionDiagnostics.record("selectionReleased", granted: AXIsProcessTrusted(), appBundleID: source.bundleIdentifier, method: result.method, length: text.count)
            showQuickAction(source: source, windowKey: result.windowKey, selectedText: text, needsCopyFallback: false, openedByRightClick: false, at: point)
            return
        }

        if attempt == 1 {
            await runSelectionCheck(source: source, point: point, gesture: gesture, attempt: 2, delayMs: 140)
            return
        }

        let canCopy = state.copyFallback ? await BackgroundAXWorker.canCopySelection(pid: source.processIdentifier) : false
        guard !Task.isCancelled else { return }
        if SelectionReader.shouldAllowDeferredCopy(
            bundleID: source.bundleIdentifier,
            gesture: gesture,
            isSecureField: result.isSecureField,
            isIgnoredChrome: result.isIgnoredChrome,
            isPDFOrDocumentSurface: result.isPDFOrDocumentSurface,
            copyFallbackEnabled: state.copyFallback,
            canCopy: canCopy
        ) {
            SelectionDiagnostics.record("selectionDeferredCopy", granted: AXIsProcessTrusted(), appBundleID: source.bundleIdentifier, method: "canCopyMenu")
            showQuickAction(source: source, windowKey: result.windowKey, selectedText: nil, needsCopyFallback: true, openedByRightClick: false, at: point)
        } else {
            selectionSnapshot.clear()
            SelectionDiagnostics.record("selectionEmpty", granted: AXIsProcessTrusted(), appBundleID: source.bundleIdentifier, method: result.method)
        }
    }

    @objc func openPanel() { show() }
    @objc func settings() { state.settingsVisible = true; state.historyVisible = false; show() }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func triggerScreenCapture() { translateScreen() }

    @objc func captureSelection() {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let front = NSWorkspace.shared.frontmostApplication
        let source = (front != nil && front?.processIdentifier != myPID) ? front : lastExternalApplication
        guard let source, source.processIdentifier != myPID else {
            state.text = ""
            state.message = "Çevrilecek harici bir uygulama penceresi bulunamadı."
            show()
            return
        }
        capture(from: source, selectedText: nil, expectedWindowKey: nil, openedByRightClick: false)
    }

    private func triggerHelperTranslation() {
        guard let context = helperContext else { return }
        dismissHelper()

        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == context.source.processIdentifier else {
            selectionSnapshot.clear()
            state.text = ""
            state.result = ""
            state.settingsVisible = false
            state.message = "Etkin uygulama değiştiği için eski seçim kullanılmadı. Metni yeniden seçip deneyin."
            show()
            return
        }

        capture(
            from: context.source,
            selectedText: context.selectedText,
            expectedWindowKey: context.windowKey,
            openedByRightClick: context.openedByRightClick
        )
    }

    func capture(
        from source: NSRunningApplication,
        selectedText: String? = nil,
        expectedWindowKey: String? = nil,
        openedByRightClick: Bool = false
    ) {
        guard !screenCaptureInProgress else { return }
        captureTask?.cancel()
        let generation = UUID()
        captureGeneration = generation
        dismissHelper()

        let fallbackEnabled = state.copyFallback
        captureTask = Task { @MainActor [weak self] in
            guard let self else { return }

            if let expectedWindowKey {
                let currentWindow = await BackgroundAXWorker.focusedWindowInfo(pid: source.processIdentifier).key
                guard !Task.isCancelled, self.captureGeneration == generation else { return }
                if currentWindow != nil && currentWindow != expectedWindowKey {
                    self.selectionSnapshot.clear()
                    self.state.invalidate()
                    self.state.result = ""
                    self.state.settingsVisible = false
                    self.state.text = ""
                    self.state.message = "Pencere veya sekme değiştiği için eski seçim kullanılmadı. Metni yeniden seçip deneyin."
                    self.show()
                    return
                }
            }

            let inspectResult: SelectionReadResult?
            var text: String?
            var method = "helper"
            if let selectedText {
                inspectResult = nil
                text = selectedText
            } else {
                let inspected = await BackgroundAXWorker.inspect(pid: source.processIdentifier)
                guard !Task.isCancelled, self.captureGeneration == generation else { return }
                inspectResult = inspected
                text = inspected.isSecureField ? nil : inspected.text
                method = inspected.method
            }

            let isSecure = inspectResult?.isSecureField ?? false
            if text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false, fallbackEnabled, !isSecure {
                let copied = await CopySelection.read(from: source, sendEscapeFirst: openedByRightClick)
                text = copied.text
                method = copied.method
            }

            guard !Task.isCancelled, self.captureGeneration == generation else { return }

            if let expectedWindowKey,
               let currentWindow = await BackgroundAXWorker.focusedWindowInfo(pid: source.processIdentifier).key,
               currentWindow != expectedWindowKey {
                self.selectionSnapshot.clear()
                self.state.invalidate()
                self.state.result = ""
                self.state.settingsVisible = false
                self.state.text = ""
                self.state.message = "Pencere veya sekme değiştiği için eski seçim kullanılmadı. Metni yeniden seçip deneyin."
                self.show()
                return
            }

            guard !Task.isCancelled, self.captureGeneration == generation else { return }

            self.selectionSnapshot.clear()
            self.state.invalidate()
            self.state.result = ""
            self.state.settingsVisible = false
            self.state.historyVisible = false

            if let text = SelectionReader.nonemptySelection(text) {
                SelectionDiagnostics.record("captureSuccess", granted: AXIsProcessTrusted(), appBundleID: source.bundleIdentifier, method: method, length: text.count)
                self.state.text = text
                if self.state.compactMode && !self.panel.isVisible {
                    self.showCompact()
                } else {
                    self.show()
                }
                self.state.start()
            } else {
                let trusted = AXIsProcessTrusted()
                SelectionDiagnostics.record("captureFailed", granted: trusted, appBundleID: source.bundleIdentifier, method: method, reason: isSecure ? "secureField" : nil)
                self.state.text = ""
                if !trusted {
                    self.state.message = "Seçili metin erişimi kapalı. Ayarlar → Erişim bölümünden \(Bundle.main.bundlePath) dosyasını Erişilebilirlik’e ekleyin."
                    self.state.settingsVisible = true
                } else if isSecure {
                    self.state.message = "Parola veya korumalı alandaki metin okunamaz."
                } else {
                    self.state.message = "Seçili metin okunamadı. Taranmış PDF veya görseller için Ekrandan alan çevir’i kullanın."
                }
                self.show()
            }
        }
    }

    private func showQuickAction(
        source: NSRunningApplication,
        windowKey: String?,
        selectedText: String?,
        needsCopyFallback: Bool,
        openedByRightClick: Bool,
        at point: NSPoint
    ) {
        let key = HelperPresentationKey(
            pid: source.processIdentifier,
            windowKey: windowKey,
            text: selectedText,
            deferredCopy: needsCopyFallback
        )
        if helper?.isVisible == true, helperContext?.presentationKey == key {
            return
        }

        helperContext = HelperContext(
            source: source,
            windowKey: windowKey,
            selectedText: selectedText,
            needsCopyFallback: needsCopyFallback,
            openedByRightClick: openedByRightClick,
            presentationKey: key
        )

        if helper == nil {
            let view = QuickActionView(state: state, translate: { [weak self] in self?.triggerHelperTranslation() })
            let hosting = NSHostingView(rootView: view)
            let size = hosting.fittingSize
            let bar = NSPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            bar.isOpaque = false
            bar.backgroundColor = .clear
            bar.hasShadow = true
            bar.level = .popUpMenu
            bar.isFloatingPanel = true
            bar.hidesOnDeactivate = false
            bar.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            bar.contentView = hosting
            helper = bar
        }

        guard let bar = helper,
              let frame = NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
        if let hosting = bar.contentView {
            bar.setContentSize(hosting.fittingSize)
        }
        let size = bar.frame.size
        bar.setFrameOrigin(NSPoint(
            x: max(frame.minX, min(point.x, frame.maxX - size.width)),
            y: max(frame.minY, min(point.y + 18, frame.maxY - size.height))
        ))
        bar.orderFrontRegardless()
        refreshMouseMonitoring()
    }

    func translateScreen() {
        guard !screenCaptureInProgress else { return }
        screenCaptureInProgress = true
        selectionTask?.cancel()
        selectionTask = nil
        mouseDownTask?.cancel()
        mouseDownTask = nil
        rightClickTask?.cancel()
        rightClickTask = nil
        gestureTracker.reset()
        selectionSnapshot.clear()
        captureTask?.cancel()
        captureGeneration = UUID()
        let generation = captureGeneration
        dismissHelper()
        compactPanel?.orderOut(nil)
        panel.orderOut(nil)

        captureTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.screenCaptureInProgress = false }
            do {
                let text = try await ScreenTextReader.read()
                guard !Task.isCancelled, self.captureGeneration == generation else { return }
                guard let text = SelectionReader.nonemptySelection(text) else {
                    self.state.message = "Alan seçimi iptal edildi veya metin bulunamadı."
                    self.show()
                    return
                }
                self.state.invalidate()
                self.state.text = text
                self.state.settingsVisible = false
                self.state.historyVisible = false
                self.show()
                self.state.start()
            } catch {
                guard !Task.isCancelled, self.captureGeneration == generation else { return }
                self.state.message = error.localizedDescription
                self.show()
            }
        }
    }

    @objc func translateSelection(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = SelectionReader.nonemptySelection(pasteboard.string(forType: .string)) else {
            error.pointee = "Seçili metin bulunamadı."
            return
        }
        captureTask?.cancel()
        captureGeneration = UUID()
        dismissHelper()
        state.invalidate()
        state.text = text
        state.result = ""
        state.settingsVisible = false
        state.historyVisible = false
        show()
        state.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        selectionTask?.cancel()
        mouseDownTask?.cancel()
        rightClickTask?.cancel()
        hotkey.unregister()
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
    }
}
