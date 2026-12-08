import SwiftUI
import AppKit
import Carbon

struct ShortcutRecorder: NSViewRepresentable {
    @ObservedObject var state: AppState

    func makeNSView(context: Context) -> RecorderButton {
        let button = RecorderButton()
        button.bezelStyle = .rounded
        button.stateModel = state
        button.target = button
        button.action = #selector(RecorderButton.begin)
        return button
    }

    func updateNSView(_ button: RecorderButton, context: Context) {
        if !state.isRecordingShortcut && button.recording {
            button.stopRecording(resume: true)
        }
        if !button.recording {
            button.title = "Kısayolu değiştir: \(state.shortcut.label)"
        }
    }
}

final class RecorderButton: NSButton {
    var stateModel: AppState?
    var recording = false
    private var localKeyMonitor: Any?

    override var acceptsFirstResponder: Bool { true }

    deinit {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil && recording {
            stopRecording(resume: true)
        }
    }

    @objc func begin() {
        if recording {
            stopRecording(resume: true)
            return
        }
        stateModel?.suspendShortcut?()
        recording = true
        stateModel?.isRecordingShortcut = true
        stateModel?.shortcutStatus = ""
        title = "Tuşlara basın… (Esc: vazgeç)"
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        installMonitor()
    }

    private func installMonitor() {
        removeMonitor()
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording else { return event }
            return self.handleRecordedKeyEvent(event) ? nil : event
        }
    }

    private func removeMonitor() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }

    func stopRecording(resume: Bool) {
        removeMonitor()
        let wasRecording = recording
        recording = false
        stateModel?.isRecordingShortcut = false
        title = "Kısayolu değiştir: \(stateModel?.shortcut.label ?? "")"
        if resume && wasRecording {
            stateModel?.resumeShortcut?()
        }
    }

    private func handleRecordedKeyEvent(_ event: NSEvent) -> Bool {
        if event.isARepeat { return true }
        if event.keyCode == UInt16(kVK_Escape) {
            stopRecording(resume: true)
            return true
        }
        if Shortcut.modifierOnlyKeyCodes.contains(event.keyCode) {
            return true
        }
        guard let shortcut = Shortcut.from(event) else {
            stateModel?.shortcutStatus = "⌥, ⌃ veya ⇧⌘ ile birlikte bir tuş kullanın."
            return true
        }
        stopRecording(resume: false)
        stateModel?.saveShortcut(shortcut)
        title = "Kısayolu değiştir: \(stateModel?.shortcut.label ?? "")"
        return true
    }

    override func resignFirstResponder() -> Bool {
        if recording {
            stopRecording(resume: true)
        }
        return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        if recording {
            _ = handleRecordedKeyEvent(event)
        } else {
            super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if recording {
            return handleRecordedKeyEvent(event)
        }
        return super.performKeyEquivalent(with: event)
    }
}
