import Carbon.HIToolbox
import Foundation

/// 使用 Carbon RegisterEventHotKey 注册系统级快捷键，不需要辅助功能权限。
public final class HotKey {
    static let signature: OSType = OSType(0x51554153)

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let onPressed: () -> Void
    private let id: EventHotKeyID
    public private(set) var registrationStatus: OSStatus = noErr

    /// `register == false` 只用于测试事件分发，不会向系统注册快捷键。
    public init(keyCode: UInt32,
                modifiers: UInt32,
                id: UInt32 = 1,
                register: Bool = true,
                onPressed: @escaping () -> Void) {
        self.onPressed = onPressed
        self.id = EventHotKeyID(signature: Self.signature, id: id)
        guard register else { return }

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

    /// 所有快捷键共用同一个 Carbon 事件类型；每个 handler 必须核对事件里的
    /// EventHotKeyID，否则先收到事件的 handler 会把所有快捷键都当成自己的。
    func handle(event: EventRef?) -> OSStatus {
        guard let event else { return OSStatus(eventNotHandledErr) }
        var pressedID = EventHotKeyID(signature: 0, id: 0)
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &pressedID
        )
        guard status == noErr,
              pressedID.signature == id.signature,
              pressedID.id == id.id else {
            return OSStatus(eventNotHandledErr)
        }
        handlePressed()
        return noErr
    }
}

private func hotKeyCallback(_ nextHandler: EventHandlerCallRef?,
                            _ event: EventRef?,
                            _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let userData else { return OSStatus(eventNotHandledErr) }
    let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
    return hotKey.handle(event: event)
}
