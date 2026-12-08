import AppKit
import ApplicationServices
import Foundation

/// Runs Accessibility (AXUIElement) IPC off `@MainActor` on a dedicated serial queue
/// so slow or hung target applications never stall the UI thread.
enum BackgroundAXWorker {
    private static let queue = DispatchQueue(label: "dev.local.ceviri.ax", qos: .userInitiated)

    private static let ignoredChromeRoles: Set<String> = [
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

    // MARK: - Async APIs

    static func inspect(pid: pid_t, points: [NSPoint] = []) async -> SelectionReadResult {
        let capturedPoints = points
        return await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: inspectSync(pid: pid, points: capturedPoints))
            }
        }
    }

    static func focusedWindowInfo(pid: pid_t) async -> (key: String?, frame: CGRect?) {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: focusedWindowInfoSync(pid: pid))
            }
        }
    }

    static func canCopySelection(pid: pid_t) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: canCopySelectionSync(pid: pid))
            }
        }
    }

    // MARK: - Synchronous Queue Workers

    private static func inspectSync(pid: pid_t, points: [NSPoint]) -> SelectionReadResult {
        guard AXIsProcessTrusted() else {
            return SelectionReadResult(
                text: nil,
                method: "notTrusted",
                isSecureField: false,
                isIgnoredChrome: false,
                isPDFOrDocumentSurface: false,
                windowKey: nil
            )
        }

        let app = AXUIElementCreateApplication(pid)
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
                return SelectionReadResult(
                    text: nil,
                    method: "secureField",
                    isSecureField: true,
                    isIgnoredChrome: false,
                    isPDFOrDocumentSurface: false,
                    windowKey: windowKey
                )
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
                        return SelectionReadResult(
                            text: nil,
                            method: "ignoredChrome",
                            isSecureField: false,
                            isIgnoredChrome: true,
                            isPDFOrDocumentSurface: false,
                            windowKey: windowKey
                        )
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
                    return SelectionReadResult(
                        text: nil,
                        method: "secureField",
                        isSecureField: true,
                        isIgnoredChrome: false,
                        isPDFOrDocumentSurface: sawPDFOrDocumentSurface,
                        windowKey: windowKey
                    )
                }

                if isDocumentSurface(node: node, role: role) {
                    sawPDFOrDocumentSurface = true
                }

                // 1. WebKit marker range (supports multi-element selections in Safari/WebKit).
                if let markerText = readWebKitMarkerSelection(from: node) {
                    return SelectionReadResult(
                        text: markerText,
                        method: "markerRange",
                        isSecureField: false,
                        isIgnoredChrome: false,
                        isPDFOrDocumentSurface: sawPDFOrDocumentSurface,
                        windowKey: windowKey
                    )
                }

                // 2. Standard AXSelectedText.
                if let selectedText = nonemptySelection(axString(node, kAXSelectedTextAttribute)) {
                    return SelectionReadResult(
                        text: selectedText,
                        method: "axSelectedText",
                        isSecureField: false,
                        isIgnoredChrome: false,
                        isPDFOrDocumentSurface: sawPDFOrDocumentSurface,
                        windowKey: windowKey
                    )
                }

                // 3. AXSelectedTextRange + AXStringForRange (with safe AXValue fallback slice).
                if let rangedText = readSingleRangeSelection(from: node) {
                    return SelectionReadResult(
                        text: rangedText.text,
                        method: rangedText.method,
                        isSecureField: false,
                        isIgnoredChrome: false,
                        isPDFOrDocumentSurface: sawPDFOrDocumentSurface,
                        windowKey: windowKey
                    )
                }

                // 4. AXSelectedTextRanges (plural, used by NSTextView / PDFKit).
                if let pluralText = readMultipleRangesSelection(from: node) {
                    return SelectionReadResult(
                        text: pluralText,
                        method: "axSelectedTextRanges",
                        isSecureField: false,
                        isIgnoredChrome: false,
                        isPDFOrDocumentSurface: sawPDFOrDocumentSurface,
                        windowKey: windowKey
                    )
                }

                if role == kAXWindowRole || role == kAXApplicationRole {
                    break
                }
                current = axElement(node, kAXParentAttribute)
            }
        }

        return SelectionReadResult(
            text: nil,
            method: "none",
            isSecureField: false,
            isIgnoredChrome: false,
            isPDFOrDocumentSurface: sawPDFOrDocumentSurface,
            windowKey: windowKey
        )
    }

    private static func focusedWindowInfoSync(pid: pid_t) -> (key: String?, frame: CGRect?) {
        guard AXIsProcessTrusted() else { return (nil, nil) }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        let window = axElement(app, kAXFocusedWindowAttribute) ?? axElement(app, kAXMainWindowAttribute)
        if let window {
            AXUIElementSetMessagingTimeout(window, 0.08)
        }
        return (makeWindowKey(from: window), window.flatMap { axFrame($0) })
    }

    private static func canCopySelectionSync(pid: pid_t) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.10)
        guard let menuBar = axElement(app, kAXMenuBarAttribute) else { return false }
        AXUIElementSetMessagingTimeout(menuBar, 0.10)

        var barChildrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &barChildrenRef) == .success,
              let barChildren = barChildrenRef as? [AXUIElement] else { return false }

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
                        var enabledRef: CFTypeRef?
                        guard AXUIElementCopyAttributeValue(item, kAXEnabledAttribute as CFString, &enabledRef) == .success,
                              let enabled = enabledRef as? Bool else { return false }
                        return enabled
                    }
                }
            }
        }
        return false
    }

    // MARK: - Private AX Helpers

    private static func isIgnoredChromeRole(_ role: String?) -> Bool {
        guard let role else { return false }
        return ignoredChromeRoles.contains(role)
    }

    private static func nonemptySelection(_ text: String?) -> String? {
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
}
