import AppKit
import Testing
@testable import QuickAskCore

@MainActor
@Suite struct ReturnKeyIntegrationTests {
    private func disposition(for event: NSEvent,
                             sendOnReturn: Bool = true,
                             isComposing: Bool = false,
                             hasContent: Bool = true) -> ReturnKeyDisposition {
        let flags = event.modifierFlags
        return ReturnKeyPolicy.disposition(
            sendOnReturn: sendOnReturn,
            keyCode: event.keyCode,
            isComposing: isComposing,
            hasShift: flags.contains(.shift),
            hasCommand: flags.contains(.command),
            hasOption: flags.contains(.option),
            hasControl: flags.contains(.control),
            hasContent: hasContent
        )
    }

    private func keyEvent(keyCode: UInt16,
                          modifiers: NSEvent.ModifierFlags = [],
                          characters: String = "\r") throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        ))
    }

    @Test func inputMethodMarkedTextKeepsReturnOutOfSendPath() throws {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))

        textView.string = ""
        textView.setMarkedText("ni",
                               selectedRange: NSRange(location: 2, length: 0),
                               replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(textView.hasMarkedText())
        let returnEvent = try keyEvent(keyCode: 36)
        #expect(disposition(for: returnEvent, isComposing: textView.hasMarkedText()) == .passThrough)

        textView.unmarkText()
        #expect(!textView.hasMarkedText())
        #expect(disposition(for: returnEvent, isComposing: textView.hasMarkedText()) == .send)
    }

    @Test func returnKeyEventModifiersAndKeyCodes() throws {
        let plainReturn = try keyEvent(keyCode: 36)
        #expect(disposition(for: plainReturn) == .send)
        #expect(disposition(for: plainReturn, hasContent: false) == .consume)
        #expect(disposition(for: plainReturn, sendOnReturn: false) == .passThrough)

        let keypadEnter = try keyEvent(keyCode: 76)
        #expect(disposition(for: keypadEnter) == .send)

        let shiftedReturn = try keyEvent(keyCode: 36, modifiers: [.shift])
        #expect(disposition(for: shiftedReturn) == .passThrough)

        let commandReturn = try keyEvent(keyCode: 36, modifiers: [.command])
        #expect(disposition(for: commandReturn) == .passThrough)

        let optionReturn = try keyEvent(keyCode: 36, modifiers: [.option])
        #expect(disposition(for: optionReturn) == .passThrough)

        let space = try keyEvent(keyCode: 49, characters: " ")
        #expect(disposition(for: space) == .passThrough)
    }
}
