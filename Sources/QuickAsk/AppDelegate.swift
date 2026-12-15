import AppKit
import QuickAskCore
import Carbon.HIToolbox
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var toggleHotKey: HotKey?
    private var captureHotKey: HotKey?
    private var controller: PanelController!
    private var store: ChatStore!
    private var settingsWindow: NSWindow?
    private var ball: FloatingBallController?
    private var cancellables = Set<AnyCancellable>()
    private var isRecordingHotKey = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = ChatStore()
        controller = PanelController(store: store)
        controller.onOpenSettings = { [weak self] in self?.showSettings() }
        controller.onVisibilityChange = { [weak self] visible in
            guard let self else { return }
            if visible {
                self.ball?.hide()
            } else if !self.controller.isCapturing, self.store.settings.showFloatingBall {
                self.ball?.show()
            }
        }

        setupMainMenu()
        setupStatusItem()
        store.$settings
            .map { [$0.hotKey, $0.captureHotKey] }
            .removeDuplicates()
            .sink { [weak self] _ in self?.registerHotKeys() }
            .store(in: &cancellables)
        store.$settings
            .map(\.appearance)
            .removeDuplicates()
            .sink { [weak self] appearance in
                self?.settingsWindow?.appearance = appearance.nsAppearance
            }
            .store(in: &cancellables)

        if store.settings.showFloatingBall { showBall() }
        store.$settings
            .map(\.showFloatingBall)
            .removeDuplicates()
            .sink { [weak self] show in
                guard let self else { return }
                if show {
                    if !self.controller.isVisible { self.showBall() }
                } else {
                    self.hideBall()
                }
            }
            .store(in: &cancellables)

        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--settings") {
            showSettings()
        } else if arguments.contains("--open") {
            controller.show()
        } else if !store.hasKey,
                  !UserDefaults.standard.bool(forKey: "QuickAsk.onboardingAutoShown") {
            // 第一次启动且还没有 Key 时，直接把引导浮窗打开。
            UserDefaults.standard.set(true, forKey: "QuickAsk.onboardingAutoShown")
            controller.show()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.persistNow()
    }

    // MARK: - Hot keys

    private func registerHotKeys() {
        toggleHotKey = nil
        captureHotKey = nil
        guard !isRecordingHotKey else { return }
        var errors: [String] = []
        let toggleConfig = store.settings.hotKey
        let captureConfig = store.settings.captureHotKey

        if toggleConfig.isValid {
            let hotKey = HotKey(keyCode: toggleConfig.keyCode,
                                modifiers: toggleConfig.modifiers,
                                id: 1) { [weak self] in
                self?.controller.toggle()
            }
            if hotKey.registrationStatus == noErr {
                toggleHotKey = hotKey
            } else {
                errors.append("唤起快捷键 \(toggleConfig.display) 注册失败（可能已被其他 App 占用），请换一个组合。")
            }
        } else {
            errors.append("唤起快捷键配置无效，请在设置中重新录制。")
        }

        if captureConfig.isValid {
            if captureConfig.hasSameCombination(as: toggleConfig) {
                errors.append("截图快捷键不能与唤起快捷键相同，请换一个组合。")
            } else {
                let hotKey = HotKey(keyCode: captureConfig.keyCode,
                                    modifiers: captureConfig.modifiers,
                                    id: 2) { [weak self] in
                    self?.controller.capture()
                }
                if hotKey.registrationStatus == noErr {
                    captureHotKey = hotKey
                } else {
                    errors.append("截图快捷键 \(captureConfig.display) 注册失败（可能已被其他 App 占用），请换一个组合。")
                }
            }
        } else {
            errors.append("截图快捷键配置无效，请在设置中重新录制。")
        }

        if let button = statusItem?.button {
            button.toolTip = "QuickAsk · \(toggleConfig.display)"
            button.setAccessibilityLabel("QuickAsk，唤起快捷键 \(toggleConfig.display)")
        }

        let previousError = store.shortcutError
        let message = errors.isEmpty ? nil : errors.joined(separator: "\n")
        store.shortcutError = message
        if let message {
            store.notice = message
        } else if let previousError, store.notice == previousError {
            store.notice = nil
        }
    }

    private func setHotKeyRecording(_ recording: Bool) {
        guard isRecordingHotKey != recording else { return }
        isRecordingHotKey = recording
        if recording {
            toggleHotKey = nil
            captureHotKey = nil
        } else {
            registerHotKeys()
        }
    }

    // MARK: - Menu bar

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出 QuickAsk",
                        action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "编辑")
        for (title, key, selector) in [
            ("撤销", "z", "undo:"),
            ("剪切", "x", "cut:"),
            ("复制", "c", "copy:"),
            ("粘贴", "v", "paste:"),
            ("全选", "a", "selectAll:")
        ] {
            editMenu.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        editItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: "bubble.left.and.text.bubble.right.fill",
                               accessibilityDescription: "QuickAsk")
        button.image?.isTemplate = true
        button.toolTip = "QuickAsk"
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showStatusMenu()
        } else {
            controller.toggle()
        }
    }

    private func showStatusMenu() {
        let menu = NSMenu()
        menu.addItem(menuItem("打开随手问（\(store.settings.hotKey.display)）", #selector(openAction)))
        menu.addItem(menuItem("新对话", #selector(newChatAction)))
        menu.addItem(menuItem("截图提问（\(store.settings.captureHotKey.display)）", #selector(captureAction)))
        menu.addItem(.separator())
        menu.addItem(menuItem("设置…", #selector(settingsAction)))
        menu.addItem(.separator())
        menu.addItem(menuItem("退出 QuickAsk", #selector(quitAction)))

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func menuItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openAction() {
        controller.show()
    }

    @objc private func newChatAction() {
        store.newChat()
        controller.show()
    }

    @objc private func captureAction() {
        controller.capture()
    }

    @objc private func settingsAction() {
        showSettings()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    // MARK: - Settings window

    private func showSettings() {
        if settingsWindow == nil {
            let hosting = NSHostingView(rootView: SettingsView(
                store: store,
                onHotKeyRecordingChange: { [weak self] recording in
                    self?.setHotKeyRecording(recording)
                }
            ))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 680),
                                  styleMask: [.titled, .closable, .miniaturizable],
                                  backing: .buffered,
                                  defer: false)
            window.title = "QuickAsk 设置"
            window.contentView = hosting
            window.appearance = store.settings.appearance.nsAppearance
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Floating ball

    private func showBall() {
        if ball == nil {
            ball = FloatingBallController { [weak self] in
                self?.controller.show()
            }
        }
        ball?.show()
    }

    private func hideBall() {
        ball?.hide()
    }
}
