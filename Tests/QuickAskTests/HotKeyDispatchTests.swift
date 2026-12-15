import AppKit
import Carbon.HIToolbox
import Testing
@testable import QuickAskCore

@MainActor
@Suite struct HotKeyDispatchTests {
    private func makeEvent(id: UInt32,
                           signature: OSType = HotKey.signature,
                           includeParameter: Bool = true) -> EventRef? {
        var event: EventRef?
        guard CreateEvent(nil,
                          UInt32(kEventClassKeyboard),
                          UInt32(kEventHotKeyPressed),
                          0,
                          0,
                          &event) == noErr else {
            return nil
        }
        guard let event else { return nil }
        guard includeParameter else { return event }
        var hotKeyID = EventHotKeyID(signature: signature, id: id)
        let status = SetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            MemoryLayout<EventHotKeyID>.size,
            &hotKeyID
        )
        guard status == noErr else {
            ReleaseEvent(event)
            return nil
        }
        return event
    }

    @Test func carbonEventIsDispatchedOnlyToMatchingHotKey() throws {
        var firstCount = 0
        var secondCount = 0
        let first = HotKey(keyCode: 49,
                           modifiers: HotKeyModifiers.option,
                           id: 1,
                           register: false) {
            firstCount += 1
        }
        let second = HotKey(keyCode: 49,
                            modifiers: HotKeyModifiers.option | HotKeyModifiers.shift,
                            id: 2,
                            register: false) {
            secondCount += 1
        }

        let event = try #require(makeEvent(id: 1))
        defer { ReleaseEvent(event) }

        #expect(first.handle(event: event) == noErr)
        #expect(firstCount == 1)
        #expect(second.handle(event: event) == OSStatus(eventNotHandledErr))
        #expect(secondCount == 0)
    }

    @Test func wrongSignatureOrMissingParameterIsIgnored() throws {
        var count = 0
        let hotKey = HotKey(keyCode: 49,
                            modifiers: HotKeyModifiers.option,
                            id: 7,
                            register: false) {
            count += 1
        }

        let wrongSignature = try #require(makeEvent(id: 7, signature: OSType(0x12345678)))
        defer { ReleaseEvent(wrongSignature) }
        #expect(hotKey.handle(event: wrongSignature) == OSStatus(eventNotHandledErr))

        let missingParameter = try #require(makeEvent(id: 7, includeParameter: false))
        defer { ReleaseEvent(missingParameter) }
        #expect(hotKey.handle(event: missingParameter) == OSStatus(eventNotHandledErr))
        #expect(hotKey.handle(event: nil) == OSStatus(eventNotHandledErr))
        #expect(count == 0)
    }
}
