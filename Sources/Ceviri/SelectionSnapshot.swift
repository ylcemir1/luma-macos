import Foundation
import CoreGraphics
import AppKit
import OSLog

struct SelectionSnapshot {
    private var source: Int32?
    private var windowKey: String?
    private var text: String?
    private var capturedAt: TimeInterval = 0

    mutating func store(_ text: String, source: Int32, windowKey: String? = nil, at time: TimeInterval) {
        self.source = source
        self.windowKey = windowKey
        self.text = text
        capturedAt = time
    }

    mutating func clear() {
        source = nil
        windowKey = nil
        text = nil
        capturedAt = 0
    }

    func recentText(source: Int32, windowKey: String? = nil, at time: TimeInterval) -> String? {
        guard self.source == source,
              self.windowKey == windowKey,
              time >= capturedAt,
              time - capturedAt <= 3 else { return nil }
        return text
    }
}

enum SelectionGestureKind: Equatable {
    case drag(midPoint: NSPoint, distance: CGFloat)
    case multiClick(count: Int)
    case shiftClick
}

struct PendingMouseGesture {
    let downPoint: NSPoint
    let downTime: TimeInterval
    let clickCount: Int
    let pid: Int32
    let windowFrame: CGRect?
}

struct SelectionGestureTracker {
    private var pending: PendingMouseGesture?

    mutating func recordMouseDown(at point: NSPoint, clickCount: Int, pid: Int32, windowFrame: CGRect?, at time: TimeInterval) {
        pending = PendingMouseGesture(downPoint: point, downTime: time, clickCount: clickCount, pid: pid, windowFrame: windowFrame)
    }

    mutating func reset() {
        pending = nil
    }

    mutating func resolveMouseUp(
        at point: NSPoint,
        clickCount: Int,
        modifiers: NSEvent.ModifierFlags,
        pid: Int32,
        windowFrame: CGRect?,
        at time: TimeInterval
    ) -> SelectionGestureKind? {
        let down = pending
        pending = nil

        if let down {
            if down.pid != pid {
                return clickCount >= 2 ? .multiClick(count: clickCount) : nil
            }
            if let downFrame = down.windowFrame, let upFrame = windowFrame {
                let moved = abs(downFrame.origin.x - upFrame.origin.x) > 1
                    || abs(downFrame.origin.y - upFrame.origin.y) > 1
                    || abs(downFrame.size.width - upFrame.size.width) > 1
                    || abs(downFrame.size.height - upFrame.size.height) > 1
                if moved { return nil }
            }
            let distance = hypot(point.x - down.downPoint.x, point.y - down.downPoint.y)
            let duration = time - down.downTime
            if distance >= 4.0 && duration >= 0 && duration <= 15.0 {
                let midPoint = NSPoint(x: (down.downPoint.x + point.x) / 2, y: (down.downPoint.y + point.y) / 2)
                return .drag(midPoint: midPoint, distance: distance)
            }
        }

        if clickCount >= 2 {
            return .multiClick(count: clickCount)
        }
        if modifiers.contains(.shift) && clickCount == 1 {
            return .shiftClick
        }
        return nil
    }
}

struct HelperPresentationKey: Equatable {
    let pid: Int32
    let windowKey: String?
    let textLength: Int
    let textHash: Int
    let deferredCopy: Bool

    init(pid: Int32, windowKey: String?, text: String?, deferredCopy: Bool) {
        self.pid = pid
        self.windowKey = windowKey
        self.textLength = text?.count ?? 0
        self.textHash = text?.hashValue ?? 0
        self.deferredCopy = deferredCopy
    }
}

enum SelectionDiagnostics {
    private static let logger = Logger(subsystem: "dev.local.ceviri", category: "selection")
    private static var entries: [[String: Any]] = []

    static func record(
        _ event: String,
        granted: Bool,
        appBundleID: String? = nil,
        method: String? = nil,
        length: Int? = nil,
        reason: String? = nil
    ) {
        // Never log selected text content.
        logger.info("event=\(event, privacy: .public) granted=\(granted, privacy: .public) app=\(appBundleID ?? "-", privacy: .public) method=\(method ?? "-", privacy: .public) len=\(length ?? 0, privacy: .public) reason=\(reason ?? "-", privacy: .public)")

        guard CommandLine.arguments.contains("--selection-debug") else { return }
        var entry: [String: Any] = [
            "event": event,
            "accessGranted": granted,
            "selectionLength": length ?? 0,
            "date": ISO8601DateFormatter().string(from: Date())
        ]
        if let appBundleID { entry["app"] = appBundleID }
        if let method { entry["method"] = method }
        if let reason { entry["reason"] = reason }

        entries.append(entry)
        if entries.count > 40 {
            entries.removeFirst(entries.count - 40)
        }
        let url = URL(fileURLWithPath: "/tmp/luma-selection-diagnostics.json")
        if let json = try? JSONSerialization.data(withJSONObject: entries, options: .prettyPrinted) {
            try? json.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }
}
