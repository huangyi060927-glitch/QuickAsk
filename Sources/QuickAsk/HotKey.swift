import Carbon.HIToolbox
import Foundation

/// 使用 Carbon RegisterEventHotKey 注册系统级快捷键，不需要辅助功能权限。
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let onPressed: () -> Void
    private let id: EventHotKeyID
    private(set) var registrationStatus: OSStatus = noErr

    init(keyCode: UInt32, modifiers: UInt32, id: UInt32 = 1, onPressed: @escaping () -> Void) {
        self.onPressed = onPressed
        self.id = EventHotKeyID(signature: OSType(0x51554153), id: id)
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(),
                            hotKeyCallback,
                            1,
                            &eventType,
                            pointer,
                            &handlerRef)
        registrationStatus = RegisterEventHotKey(keyCode,
                                                 modifiers,
                                                 self.id,
                                                 GetApplicationEventTarget(),
                                                 0,
                                                 &hotKeyRef)
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }

    fileprivate func handlePressed() {
        if Thread.isMainThread {
            onPressed()
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.onPressed()
            }
        }
    }
}

private func hotKeyCallback(_ nextHandler: EventHandlerCallRef?,
                            _ event: EventRef?,
                            _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let userData else { return noErr }
    let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
    hotKey.handlePressed()
    return noErr
}
