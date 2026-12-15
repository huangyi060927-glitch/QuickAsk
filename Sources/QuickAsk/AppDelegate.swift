import AppKit
import QuickAskCore
import Carbon.HIToolbox
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private var controller: PanelController!
    private var store: ChatStore!
    private var settingsWindow: NSWindow?
    private var ball: FloatingBallController?
    private var cancellables = Set<AnyCancellable>()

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
        hotKey = HotKey(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey)) { [weak self] in
            self?.controller.toggle()
        }
        if let hotKey, hotKey.registrationStatus != noErr {
            NSLog("QuickAsk hotkey registration failed: \(hotKey.registrationStatus)")
            store.notice = "全局快捷键 ⌥Space 注册失败（可能已被其他 App 占用），请先用菜单栏图标或悬浮球打开。"
        }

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
        button.toolTip = "QuickAsk · ⌥Space"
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
        menu.addItem(menuItem("打开随手问", #selector(openAction)))
        menu.addItem(menuItem("新对话", #selector(newChatAction)))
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

    @objc private func settingsAction() {
        showSettings()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    // MARK: - Settings window

    private func showSettings() {
        if settingsWindow == nil {
            let hosting = NSHostingView(rootView: SettingsView(store: store))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 620),
                                  styleMask: [.titled, .closable, .miniaturizable],
                                  backing: .buffered,
                                  defer: false)
            window.title = "QuickAsk 设置"
            window.contentView = hosting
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
