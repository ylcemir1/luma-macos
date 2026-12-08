import AppKit
import ApplicationServices
import Carbon

struct SelectionReadResult {
    let text: String?
    let method: String
    let isSecureField: Bool
    let isIgnoredChrome: Bool
    let isPDFOrDocumentSurface: Bool
    let windowKey: String?
}

@MainActor enum SelectionReader {
    static let ignoredChromeRoles: Set<String> = [
        "AXScrollBar",
        "AXValueIndicator",
        "AXSlider",
        "AXSplitter",
        "AXToolbar",
        "AXTabGroup",
        "AXMenuBar",
        "AXMenuBarItem",
        "AXMenu",
        "AXMenuItem",
        "AXTitleBar",
        "AXButton",
        "AXCheckBox",
        "AXRadioButton",
        "AXPopUpButton",
        "AXGrowArea",
        "AXCloseButton",
        "AXMinimizeButton",
        "AXZoomButton",
        "AXFullScreenButton",
        "AXDockItem"
    ]

    static let deferredCopyExcludedBundleIDs: Set<String> = [
        "com.apple.finder",
        "com.apple.systempreferences",
        "com.apple.dock",
        "com.apple.Spotlight",
        "dev.local.ceviri"
    ]

    static let pdfAndBrowserBundleIDs: Set<String> = [
        "com.apple.Preview",
        "com.apple.Safari",
        "com.google.Chrome",
        "com.brave.Browser",
        "org.mozilla.firefox",
        "com.microsoft.edgemac",
        "company.thebrowser.Browser",
        "com.adobe.Reader",
        "com.adobe.Acrobat.Pro",
        "net.sourceforge.skim-app.skim",
        "com.apple.iBooksX",
        "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi"
    ]

    static func isIgnoredChromeRole(_ role: String?) -> Bool {
        guard let role else { return false }
        return ignoredChromeRoles.contains(role)
    }

    static func shouldAllowDeferredCopy(
        bundleID: String?,
        gesture: SelectionGestureKind,
        isSecureField: Bool,
        isIgnoredChrome: Bool,
        isPDFOrDocumentSurface: Bool,
        copyFallbackEnabled: Bool,
        canCopy: Bool
    ) -> Bool {
        guard copyFallbackEnabled, canCopy, !isSecureField, !isIgnoredChrome else { return false }
        if let bundleID, deferredCopyExcludedBundleIDs.contains(bundleID) { return false }

        let gestureAllowed: Bool
        switch gesture {
        case .drag(_, let distance):
            gestureAllowed = distance >= 8.0
        case .multiClick(let count):
            gestureAllowed = count >= 2
        case .shiftClick:
            gestureAllowed = false
        }
        guard gestureAllowed else { return false }

        if isPDFOrDocumentSurface { return true }
        if let bundleID, pdfAndBrowserBundleIDs.contains(bundleID) { return true }
        return false
    }

    static func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func nonemptySelection(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    private static func axElement(_ object: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(object, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func axString(_ object: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(object, attribute as CFString, &value) == .success else { return nil }
        if let s = value as? String { return s }
        if let a = value as? NSAttributedString { return a.string }
        return nil
    }

    private static func axFrame(_ object: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(object, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(object, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        let posVal = posRef as! AXValue
        let sizeVal = sizeRef as! AXValue
        guard AXValueGetType(posVal) == .cgPoint,
              AXValueGetType(sizeVal) == .cgSize,
              AXValueGetValue(posVal, .cgPoint, &origin),
              AXValueGetValue(sizeVal, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private static func makeWindowKey(from window: AXUIElement?) -> String? {
        guard let window else { return nil }
        let title = axString(window, kAXTitleAttribute) ?? ""
        let doc = axString(window, kAXDocumentAttribute) ?? ""
        let frameDesc: String
        if let frame = axFrame(window) {
            frameDesc = "\(Int(frame.origin.x)):\(Int(frame.origin.y)):\(Int(frame.size.width)):\(Int(frame.size.height))"
        } else {
            frameDesc = ""
        }
        let combined = "\(title)|\(doc)|\(frameDesc)"
        return combined == "||" ? nil : combined
    }

    static func focusedWindowInfo(in application: NSRunningApplication) -> (key: String?, frame: CGRect?) {
        guard AXIsProcessTrusted() else { return (nil, nil) }
        let app = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.08)
        let window = axElement(app, kAXFocusedWindowAttribute) ?? axElement(app, kAXMainWindowAttribute)
        if let window {
            AXUIElementSetMessagingTimeout(window, 0.08)
        }
        return (makeWindowKey(from: window), window.flatMap { axFrame($0) })
    }

    static func read() -> String? {
        guard let source = NSWorkspace.shared.frontmostApplication else { return nil }
        return read(in: source)
    }

    static func read(in application: NSRunningApplication, at point: NSPoint? = nil) -> String? {
        let points = point.map { [$0] } ?? []
        return inspect(in: application, points: points).text
    }

    static func inspect(in application: NSRunningApplication, points: [NSPoint] = []) -> SelectionReadResult {
        guard AXIsProcessTrusted() else {
            return SelectionReadResult(text: nil, method: "notTrusted", isSecureField: false, isIgnoredChrome: false, isPDFOrDocumentSurface: false, windowKey: nil)
        }

        let app = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.15)
        let deadline = ProcessInfo.processInfo.systemUptime + 0.45

        let focusedWindow = axElement(app, kAXFocusedWindowAttribute) ?? axElement(app, kAXMainWindowAttribute)
        if let focusedWindow {
            AXUIElementSetMessagingTimeout(focusedWindow, 0.08)
        }
        let windowKey = makeWindowKey(from: focusedWindow)

        let focused = axElement(app, kAXFocusedUIElementAttribute)
        if let focused {
            AXUIElementSetMessagingTimeout(focused, 0.12)
            if axString(focused, kAXSubroleAttribute) == kAXSecureTextFieldSubrole {
                return SelectionReadResult(text: nil, method: "secureField", isSecureField: true, isIgnoredChrome: false, isPDFOrDocumentSurface: false, windowKey: windowKey)
            }
        }

        let mainDisplayHeight = CGDisplayBounds(CGMainDisplayID()).height
        var hitElements: [AXUIElement] = []
        for (index, point) in points.prefix(2).enumerated() {
            var hit: AXUIElement?
            let axY = Float(mainDisplayHeight - point.y)
            if AXUIElementCopyElementAtPosition(app, Float(point.x), axY, &hit) == .success, let hit {
                AXUIElementSetMessagingTimeout(hit, 0.12)
                if index == 0 {
                    let role = axString(hit, kAXRoleAttribute)
                    if isIgnoredChromeRole(role) {
                        return SelectionReadResult(text: nil, method: "ignoredChrome", isSecureField: false, isIgnoredChrome: true, isPDFOrDocumentSurface: false, windowKey: windowKey)
                    }
                }
                if !hitElements.contains(where: { CFEqual($0, hit) }) {
                    hitElements.append(hit)
                }
            }
        }

        var baseCandidates: [AXUIElement] = []
        if let focused { baseCandidates.append(focused) }
        for hit in hitElements where !baseCandidates.contains(where: { CFEqual($0, hit) }) {
            baseCandidates.append(hit)
        }

        // Prepend AXWebArea ancestor of focused/hit so cross-node WebKit selections are read completely first.
        var orderedCandidates: [AXUIElement] = []
        for candidate in baseCandidates {
            if let webArea = findWebAreaAncestor(startingAt: candidate, deadline: deadline),
               !orderedCandidates.contains(where: { CFEqual($0, webArea) }) {
                orderedCandidates.append(webArea)
            }
        }
        for candidate in baseCandidates where !orderedCandidates.contains(where: { CFEqual($0, candidate) }) {
            orderedCandidates.append(candidate)
        }

        var visited: [AXUIElement] = []
        var sawPDFOrDocumentSurface = false

        for candidate in orderedCandidates {
            var current: AXUIElement? = candidate
            for _ in 0..<24 {
                guard ProcessInfo.processInfo.systemUptime < deadline, let node = current else { break }
                if visited.contains(where: { CFEqual($0, node) }) { break }
                visited.append(node)
                AXUIElementSetMessagingTimeout(node, 0.12)

                let role = axString(node, kAXRoleAttribute)
                if axString(node, kAXSubroleAttribute) == kAXSecureTextFieldSubrole {
                    return SelectionReadResult(text: nil, method: "secureField", isSecureField: true, isIgnoredChrome: false, isPDFOrDocumentSurface: sawPDFOrDocumentSurface, windowKey: windowKey)
                }

                if isDocumentSurface(node: node, role: role) {
                    sawPDFOrDocumentSurface = true
                }

                // 1. WebKit marker range (supports multi-element selections in Safari/WebKit).
                if let markerText = readWebKitMarkerSelection(from: node) {
                    return SelectionReadResult(text: markerText, method: "markerRange", isSecureField: false, isIgnoredChrome: false, isPDFOrDocumentSurface: sawPDFOrDocumentSurface, windowKey: windowKey)
                }

                // 2. Standard AXSelectedText.
                if let selectedText = nonemptySelection(axString(node, kAXSelectedTextAttribute)) {
                    return SelectionReadResult(text: selectedText, method: "axSelectedText", isSecureField: false, isIgnoredChrome: false, isPDFOrDocumentSurface: sawPDFOrDocumentSurface, windowKey: windowKey)
                }

                // 3. AXSelectedTextRange + AXStringForRange (with safe AXValue fallback slice).
                if let rangedText = readSingleRangeSelection(from: node) {
                    return SelectionReadResult(text: rangedText.text, method: rangedText.method, isSecureField: false, isIgnoredChrome: false, isPDFOrDocumentSurface: sawPDFOrDocumentSurface, windowKey: windowKey)
                }

                // 4. AXSelectedTextRanges (plural, used by NSTextView / PDFKit).
                if let pluralText = readMultipleRangesSelection(from: node) {
                    return SelectionReadResult(text: pluralText, method: "axSelectedTextRanges", isSecureField: false, isIgnoredChrome: false, isPDFOrDocumentSurface: sawPDFOrDocumentSurface, windowKey: windowKey)
                }

                if role == kAXWindowRole || role == kAXApplicationRole {
                    break
                }
                current = axElement(node, kAXParentAttribute)
            }
        }

        return SelectionReadResult(text: nil, method: "none", isSecureField: false, isIgnoredChrome: false, isPDFOrDocumentSurface: sawPDFOrDocumentSurface, windowKey: windowKey)
    }

    private static func findWebAreaAncestor(startingAt element: AXUIElement, deadline: TimeInterval) -> AXUIElement? {
        var current: AXUIElement? = element
        for _ in 0..<24 {
            guard ProcessInfo.processInfo.systemUptime < deadline, let node = current else { break }
            AXUIElementSetMessagingTimeout(node, 0.08)
            let role = axString(node, kAXRoleAttribute)
            if role == "AXWebArea" {
                return node
            }
            if role == kAXWindowRole || role == kAXApplicationRole {
                return nil
            }
            current = axElement(node, kAXParentAttribute)
        }
        return nil
    }

    private static func isDocumentSurface(node: AXUIElement, role: String?) -> Bool {
        if role == "AXWebArea" || role == "AXLayoutArea" || role == "AXDocument" {
            return true
        }
        if let desc = axString(node, kAXRoleDescriptionAttribute)?.lowercased(), desc.contains("pdf") {
            return true
        }
        if role == kAXScrollAreaRole, let subrole = axString(node, kAXSubroleAttribute)?.lowercased(), subrole.contains("pdf") {
            return true
        }
        return false
    }

    private static func readWebKitMarkerSelection(from node: AXUIElement) -> String? {
        var markerRange: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, "AXSelectedTextMarkerRange" as CFString, &markerRange) == .success,
              let markerRange else { return nil }

        var selected: CFTypeRef?
        if AXUIElementCopyParameterizedAttributeValue(node, "AXStringForTextMarkerRange" as CFString, markerRange, &selected) == .success,
           let text = nonemptySelection(selected as? String) {
            return text
        }

        var attributed: CFTypeRef?
        if AXUIElementCopyParameterizedAttributeValue(node, "AXAttributedStringForTextMarkerRange" as CFString, markerRange, &attributed) == .success {
            let text = (attributed as? NSAttributedString)?.string ?? (attributed as? String)
            if let valid = nonemptySelection(text) {
                return valid
            }
        }
        return nil
    }

    private static func readSingleRangeSelection(from node: AXUIElement) -> (text: String, method: String)? {
        var selectedRange: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, kAXSelectedTextRangeAttribute as CFString, &selectedRange) == .success,
              let selectedRange, CFGetTypeID(selectedRange) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        let axRange = selectedRange as! AXValue
        guard AXValueGetType(axRange) == .cfRange,
              AXValueGetValue(axRange, .cfRange, &range),
              range.length > 0 else { return nil }

        var selected: CFTypeRef?
        if AXUIElementCopyParameterizedAttributeValue(node, kAXStringForRangeParameterizedAttribute as CFString, selectedRange, &selected) == .success,
           let text = nonemptySelection((selected as? String) ?? (selected as? NSAttributedString)?.string) {
            return (text, "axStringForRange")
        }

        if range.location >= 0, range.length <= 12_000, let fullValue = axString(node, kAXValueAttribute) {
            let ns = fullValue as NSString
            if range.location + range.length <= ns.length {
                let slice = ns.substring(with: NSRange(location: range.location, length: range.length))
                if let text = nonemptySelection(slice) {
                    return (text, "axValueSlice")
                }
            }
        }
        return nil
    }

    private static func readMultipleRangesSelection(from node: AXUIElement) -> String? {
        var rangesRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, kAXSelectedTextRangesAttribute as CFString, &rangesRef) == .success,
              let array = rangesRef as? [AnyObject], !array.isEmpty else { return nil }

        var parts: [String] = []
        for item in array.prefix(20) {
            guard CFGetTypeID(item) == AXValueGetTypeID() else { continue }
            let axRange = item as! AXValue
            var range = CFRange()
            guard AXValueGetType(axRange) == .cfRange,
                  AXValueGetValue(axRange, .cfRange, &range),
                  range.length > 0 else { continue }
            var selected: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(node, kAXStringForRangeParameterizedAttribute as CFString, axRange, &selected) == .success,
               let text = nonemptySelection((selected as? String) ?? (selected as? NSAttributedString)?.string) {
                parts.append(text)
            }
        }
        return nonemptySelection(parts.joined(separator: "\n"))
    }

    static func copyMenuItem(in application: NSRunningApplication) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.10)
        guard let menuBar = axElement(app, kAXMenuBarAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(menuBar, 0.10)

        var barChildrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &barChildrenRef) == .success,
              let barChildren = barChildrenRef as? [AXUIElement] else { return nil }

        for barItem in barChildren.dropFirst().prefix(6) {
            AXUIElementSetMessagingTimeout(barItem, 0.08)
            var subChildrenRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(barItem, kAXChildrenAttribute as CFString, &subChildrenRef) == .success,
                  let subChildren = subChildrenRef as? [AXUIElement] else { continue }
            for sub in subChildren {
                guard axString(sub, kAXRoleAttribute) == kAXMenuRole else { continue }
                var menuItemsRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(sub, kAXChildrenAttribute as CFString, &menuItemsRef) == .success,
                      let menuItems = menuItemsRef as? [AXUIElement] else { continue }
                for item in menuItems {
                    guard let cmdChar = axString(item, kAXMenuItemCmdCharAttribute),
                          cmdChar.uppercased() == "C" else { continue }
                    var modRef: CFTypeRef?
                    let modifiers: Int
                    if AXUIElementCopyAttributeValue(item, kAXMenuItemCmdModifiersAttribute as CFString, &modRef) == .success,
                       let number = modRef as? NSNumber {
                        modifiers = number.intValue
                    } else {
                        modifiers = 0
                    }
                    if modifiers == 0 {
                        return item
                    }
                }
            }
        }
        return nil
    }

    static func canCopySelection(in application: NSRunningApplication) -> Bool {
        guard let item = copyMenuItem(in: application) else { return false }
        var enabledRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, kAXEnabledAttribute as CFString, &enabledRef) == .success,
              let enabled = enabledRef as? Bool else { return false }
        return enabled
    }
}

@MainActor final class GlobalHotKey {
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var nextID: UInt32 = 0
    private var activeID: UInt32 = 0
    private var keyMonitor: Any?
    private var compatibilityMonitoring = false
    private var activeShortcut = Shortcut.standard
    private var lastFire = Date.distantPast

    private func fire() {
        guard Date().timeIntervalSince(lastFire) > 0.3 else { return }
        lastFire = Date()
        SelectionDiagnostics.record("hotkeyFired", granted: AXIsProcessTrusted(), method: "hotkey", reason: activeShortcut.label)
        action?()
    }

    var action: (() -> Void)?

    func register(_ shortcut: Shortcut = .standard) -> Bool {
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let pointer = Unmanaged.passUnretained(self).toOpaque()
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let context, let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let paramStatus = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard paramStatus == noErr else { return OSStatus(eventNotHandledErr) }
                return MainActor.assumeIsolated {
                    let instance = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
                    guard hotKeyID.signature == 0x43565249, hotKeyID.id == instance.activeID else {
                        return OSStatus(eventNotHandledErr)
                    }
                    instance.fire()
                    return noErr
                }
            }, 1, &type, pointer, &handler)
            guard status == noErr else {
                SelectionDiagnostics.record("hotkeyHandlerFailed", granted: AXIsProcessTrusted(), reason: "status=\(status)")
                return false
            }
        }

        nextID &+= 1
        if nextID == 0 { nextID = 1 }
        let id = EventHotKeyID(signature: 0x43565249, id: nextID)
        var next: EventHotKeyRef?
        let result = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &next)
        guard result == noErr else {
            SelectionDiagnostics.record("hotkeyFailed", granted: AXIsProcessTrusted(), reason: "status=\(result)")
            return false
        }
        if let reference { UnregisterEventHotKey(reference) }
        reference = next
        activeID = nextID
        activeShortcut = shortcut
        refreshCompatibilityMonitor()
        SelectionDiagnostics.record("hotkeyRegistered", granted: AXIsProcessTrusted(), reason: shortcut.label)
        return true
    }

    func setCompatibilityMonitoring(_ enabled: Bool) {
        compatibilityMonitoring = enabled
        refreshCompatibilityMonitor()
    }

    private func refreshCompatibilityMonitor() {
        if !compatibilityMonitoring {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
            return
        }
        if compatibilityMonitoring && keyMonitor == nil {
            keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, !event.isARepeat, self.activeShortcut.matches(event) else { return }
                    self.fire()
                }
            }
        }
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        reference = nil
        handler = nil
        activeID = 0
    }
}

struct Shortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let label: String

    static let standard = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), label: "⌥Space")

    static let modifierOnlyKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
    private static let forbiddenKeyCodes: Set<UInt16> = [
        UInt16(kVK_Escape),
        UInt16(kVK_Return),
        UInt16(kVK_ANSI_KeypadEnter),
        UInt16(kVK_Tab)
    ]

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        let relevant = flags.intersection([.control, .option, .shift, .command])
        var carbon: UInt32 = 0
        if relevant.contains(.control) { carbon |= UInt32(controlKey) }
        if relevant.contains(.option) { carbon |= UInt32(optionKey) }
        if relevant.contains(.shift) { carbon |= UInt32(shiftKey) }
        if relevant.contains(.command) { carbon |= UInt32(cmdKey) }
        return carbon
    }

    static func modifierLabel(from flags: NSEvent.ModifierFlags) -> String {
        let relevant = flags.intersection([.control, .option, .shift, .command])
        var label = ""
        if relevant.contains(.control) { label += "⌃" }
        if relevant.contains(.option) { label += "⌥" }
        if relevant.contains(.shift) { label += "⇧" }
        if relevant.contains(.command) { label += "⌘" }
        return label
    }

    static func keyLabel(for event: NSEvent) -> String? {
        switch Int(event.keyCode) {
        case kVK_Space: return "Space"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        default:
            guard let raw = event.charactersIgnoringModifiers?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else { return nil }
            let scalars = raw.unicodeScalars
            if scalars.contains(where: { $0.value < 0x20 || ($0.value >= 0xF700 && $0.value <= 0xF8FF) }) {
                return nil
            }
            return raw.uppercased(with: .current)
        }
    }

    static func from(_ event: NSEvent) -> Shortcut? {
        guard !modifierOnlyKeyCodes.contains(event.keyCode),
              !forbiddenKeyCodes.contains(event.keyCode) else { return nil }
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        guard flags.contains(.option) || flags.contains(.control) || (flags.contains(.command) && flags.contains(.shift)) else {
            return nil
        }
        guard let key = keyLabel(for: event) else { return nil }
        return Shortcut(
            keyCode: UInt32(event.keyCode),
            modifiers: carbonModifiers(from: flags),
            label: modifierLabel(from: flags) + key
        )
    }

    func matches(_ event: NSEvent) -> Bool {
        UInt32(event.keyCode) == keyCode && Shortcut.carbonModifiers(from: event.modifierFlags) == modifiers
    }
}

@MainActor enum CopySelection {
    // Only called after an explicit user translation action; never watches the clipboard.
    static func read(from application: NSRunningApplication, sendEscapeFirst: Bool = false) async -> (text: String?, method: String) {
        guard AXIsProcessTrusted(),
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return (nil, "copyNotTrusted")
        }

        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.10)
        var focus: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focus) == .success,
           let focus, CFGetTypeID(focus) == AXUIElementGetTypeID() {
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(focus as! AXUIElement, kAXSubroleAttribute as CFString, &role)
            if role as? String == kAXSecureTextFieldSubrole { return (nil, "copySecureField") }
        }

        let pasteboard = NSPasteboard.general
        let saved: [[(NSPasteboard.PasteboardType, Data)]] = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type -> (NSPasteboard.PasteboardType, Data)? in
                guard let data = item.data(forType: type) else { return nil }
                return (type, data)
            }
        }

        func restorePasteboard(ifUnchangedFrom copiedCount: Int) {
            guard pasteboard.changeCount == copiedCount else { return }
            pasteboard.clearContents()
            let items = saved.compactMap { values -> NSPasteboardItem? in
                guard !values.isEmpty else { return nil }
                let item = NSPasteboardItem()
                for (type, data) in values { item.setData(data, forType: type) }
                return item
            }
            if !items.isEmpty { pasteboard.writeObjects(items) }
        }

        if NSWorkspace.shared.frontmostApplication?.processIdentifier != application.processIdentifier {
            application.activate()
            try? await Task.sleep(for: .milliseconds(80))
        }
        guard !Task.isCancelled,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier else {
            return (nil, "copyAppInactive")
        }

        let cleanSource = CGEventSource(stateID: .privateState)
        func postKey(_ code: CGKeyCode, flags: CGEventFlags = []) {
            let down = CGEvent(keyboardEventSource: cleanSource, virtualKey: code, keyDown: true)
            let up = CGEvent(keyboardEventSource: cleanSource, virtualKey: code, keyDown: false)
            down?.flags = flags
            up?.flags = flags
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }

        if sendEscapeFirst {
            postKey(CGKeyCode(kVK_Escape))
            try? await Task.sleep(for: .milliseconds(70))
            guard !Task.isCancelled,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier else {
                return (nil, "copyAppInactive")
            }
        }

        let before = pasteboard.changeCount

        // Attempt 1: Trigger Edit -> Copy via Accessibility action (avoids hotkey modifier interference).
        if let copyItem = SelectionReader.copyMenuItem(in: application) {
            var enabledRef: CFTypeRef?
            let isEnabled = AXUIElementCopyAttributeValue(copyItem, kAXEnabledAttribute as CFString, &enabledRef) == .success
                && (enabledRef as? Bool == true)
            if isEnabled, AXUIElementPerformAction(copyItem, kAXPressAction as CFString) == .success {
                for _ in 0..<8 {
                    try? await Task.sleep(for: .milliseconds(20))
                    if Task.isCancelled { return (nil, "copyCancelled") }
                    if pasteboard.changeCount != before {
                        let copiedCount = pasteboard.changeCount
                        let text = SelectionReader.nonemptySelection(pasteboard.string(forType: .string))
                        restorePasteboard(ifUnchangedFrom: copiedCount)
                        return (text, "copyAXPress")
                    }
                }
            }
        }

        // Attempt 2: Clean private-state synthetic Cmd+C.
        postKey(CGKeyCode(kVK_ANSI_C), flags: .maskCommand)
        for _ in 0..<16 {
            try? await Task.sleep(for: .milliseconds(25))
            if Task.isCancelled { return (nil, "copyCancelled") }
            if pasteboard.changeCount != before {
                let copiedCount = pasteboard.changeCount
                let text = SelectionReader.nonemptySelection(pasteboard.string(forType: .string))
                restorePasteboard(ifUnchangedFrom: copiedCount)
                return (text, "copyCmdC")
            }
        }

        return (nil, "copyFailed")
    }
}
