import AppKit
import Combine
import QuickAskCore
import SwiftUI

struct HotKeyRecorder: View {
    let title: String
    @Binding var config: HotKeyConfig
    let otherConfig: HotKeyConfig
    let defaults: HotKeyConfig
    let onError: (String?) -> Void
    let onRecordingChanged: (Bool) -> Void

    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .frame(width: 76, alignment: .leading)
            Text(config.display)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .frame(minWidth: 92, alignment: .leading)
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(Color(nsColor: .controlBackgroundColor),
                            in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(recording ? Theme.accent : Theme.line))
                .accessibilityLabel("\(title)：\(config.display)")
            Button(recording ? "按键中…" : "录制") {
                toggleRecording()
            }
            .accessibilityLabel(recording ? "正在录制\(title)快捷键，按 Esc 取消" : "录制\(title)快捷键")
            Button("恢复默认") {
                stopRecording()
                config = defaults
                onError(nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(Theme.muted)
            .accessibilityLabel("恢复默认\(title)快捷键")
            Spacer(minLength: 0)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            stopRecording()
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func toggleRecording() {
        if recording {
            stopRecording()
            return
        }
        onError(nil)
        recording = true
        onRecordingChanged(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            handle(event)
        }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard recording else { return event }
        if event.keyCode == 53 {
            stopRecording()
            onError(nil)
            return nil
        }

        let modifiers = Self.carbonModifiers(from: event.modifierFlags)
        let candidate = HotKeyConfig(keyCode: UInt32(event.keyCode),
                                     modifiers: modifiers,
                                     keyLabel: Self.keyLabel(for: event))
        guard candidate.isValid else {
            onError("快捷键至少需要 ⌥、⌃ 或 ⇧（避免只使用 ⌘，以免遮挡系统快捷键）。")
            stopRecording()
            return nil
        }
        guard !candidate.hasSameCombination(as: otherConfig) else {
            onError("与另一个快捷键冲突，请换一个组合。")
            stopRecording()
            return nil
        }
        config = candidate
        onError(nil)
        stopRecording()
        return nil
    }

    private func stopRecording() {
        let wasRecording = recording
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        recording = false
        if wasRecording {
            onRecordingChanged(false)
        }
    }

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= HotKeyModifiers.command }
        if flags.contains(.shift) { modifiers |= HotKeyModifiers.shift }
        if flags.contains(.option) { modifiers |= HotKeyModifiers.option }
        if flags.contains(.control) { modifiers |= HotKeyModifiers.control }
        return modifiers
    }

    private static func keyLabel(for event: NSEvent) -> String {
        switch event.keyCode {
        case 49: return "Space"
        case 36: return "↩"
        case 48: return "⇥"
        case 51: return "⌫"
        case 117: return "⌦"
        case 115: return "↖"
        case 119: return "↘"
        case 116: return "⇞"
        case 121: return "⇟"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        case 105: return "F13"
        case 107: return "F14"
        case 113: return "F15"
        case 106: return "F16"
        case 64: return "F17"
        case 79: return "F18"
        case 80: return "F19"
        case 90: return "F20"
        default:
            if let characters = event.charactersIgnoringModifiers,
               !characters.isEmpty {
                return characters.uppercased()
            }
            return "Key \(event.keyCode)"
        }
    }
}
