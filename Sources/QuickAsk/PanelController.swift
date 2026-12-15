import AppKit
import Combine
import QuickAskCore
import CoreGraphics
import SwiftUI

final class QuickAskPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        if let controller = delegate as? PanelController {
            controller.handleEscape()
        } else {
            super.cancelOperation(sender)
        }
    }
}

@MainActor
final class PanelController: NSObject, ObservableObject, NSWindowDelegate {
    let store: ChatStore
    private let panel: QuickAskPanel

    var onOpenSettings: (() -> Void)?
    var onVisibilityChange: ((Bool) -> Void)?

    @Published var pinned = true {
        didSet { panel.level = pinned ? .floating : .normal }
    }

    @Published private(set) var panelIsVisible = false
    private(set) var isCapturing = false
    private var cancellables = Set<AnyCancellable>()
    private var returnKeyMonitor: Any?

    init(store: ChatStore) {
        self.store = store
        panel = QuickAskPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 620),
                              styleMask: [.titled, .resizable, .closable, .fullSizeContentView],
                              backing: .buffered,
                              defer: false)
        super.init()

        panel.title = "QuickAsk · 随手问"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 380, height: 500)
        panel.delegate = self
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }

        let host = NSHostingView(rootView: ChatView(controller: self))
        host.sizingOptions = []
        panel.contentView = host
        panel.setContentSize(NSSize(width: 440, height: 620))

        if !panel.setFrameUsingName("QuickAskPanel"), let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - panel.frame.width - 28,
                                               y: screen.midY + panel.frame.height / 2))
        }
        panel.setFrameAutosaveName("QuickAskPanel")

        store.$settings
            .map(\.appearance)
            .removeDuplicates()
            .sink { [weak self] appearance in
                self?.panel.appearance = appearance.nsAppearance
            }
            .store(in: &cancellables)

        returnKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consume = MainActor.assumeIsolated {
                guard let self else { return false }
                return self.handleReturnKey(event)
            }
            return consume ? nil : event
        }
    }

    deinit {
        if let returnKeyMonitor {
            NSEvent.removeMonitor(returnKeyMonitor)
        }
    }

    var isVisible: Bool { panelIsVisible }

    func show() {
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if !panelIsVisible {
            panelIsVisible = true
            onVisibilityChange?(true)
        }
    }

    func hide() {
        panel.orderOut(nil)
        if panelIsVisible {
            panelIsVisible = false
            onVisibilityChange?(false)
        }
    }

    func toggle() {
        if panelIsVisible { hide() } else { show() }
    }

    /// 设置“回车发送”时，截获输入框里的普通 Return；Shift/⌘/⌥/⌃ 组合和
    /// 中文输入法组合中的 Return 都交回系统处理。
    private func handleReturnKey(_ event: NSEvent) -> Bool {
        guard event.window === panel,
              store.settings.sendOnReturn else { return false }
        guard let textView = event.window?.firstResponder as? NSTextView else { return false }

        let hasContent = !store.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !store.attachments.isEmpty
        let flags = event.modifierFlags
        let disposition = ReturnKeyPolicy.disposition(
            sendOnReturn: store.settings.sendOnReturn,
            keyCode: event.keyCode,
            isComposing: textView.hasMarkedText(),
            hasShift: flags.contains(.shift),
            hasCommand: flags.contains(.command),
            hasOption: flags.contains(.option),
            hasControl: flags.contains(.control),
            hasContent: hasContent
        )
        switch disposition {
        case .passThrough:
            return false
        case .consume:
            return true
        case .send:
            store.send()
            return true
        }
    }

    func openSettings() {
        onOpenSettings?()
    }

    /// Esc：正在生成时先停止生成，否则收起浮窗。
    func handleEscape() {
        if store.isStreaming {
            store.stop()
        } else {
            hide()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }

    /// 先隐藏浮窗，再调系统框选截图；成功后把图放回草稿。
    func capture(mode: ScreenCaptureMode = .region) {
        guard !store.isStreaming, !isCapturing else { return }
        guard store.settings.activeModelSupportsImages else {
            store.notice = "当前模型不支持图片输入，请先在设置中切换支持图片的模型，或打开当前模型的“支持图片输入”。"
            if !panelIsVisible { show() }
            return
        }
        if !CGPreflightScreenCaptureAccess() {
            let granted = CGRequestScreenCaptureAccess()
            if !granted {
                store.notice = "需要屏幕录制权限：打开 系统设置 → 隐私与安全性 → 屏幕录制（或“屏幕与系统音频录制”），允许“随手问”后重试。"
                store.noticeKind = .screenRecordingPermission
                if !panelIsVisible { show() }
                return
            }
        }

        isCapturing = true
        hide()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.23) { [weak self] in
            guard let self else { return }
            ScreenCapture.capture(mode: mode) { data in
                DispatchQueue.main.async {
                    if let data {
                        self.store.addAttachment(data)
                    } else if !CGPreflightScreenCaptureAccess() {
                        self.store.notice = "需要屏幕录制权限：打开 系统设置 → 隐私与安全性 → 屏幕录制（或“屏幕与系统音频录制”），允许“随手问”后重试。"
                        self.store.noticeKind = .screenRecordingPermission
                    }
                    self.isCapturing = false
                    self.show()
                }
            }
        }
    }
}
