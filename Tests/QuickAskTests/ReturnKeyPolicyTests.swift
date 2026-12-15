import AppKit
import Testing
@testable import QuickAskCore

@Suite struct ReturnKeyPolicyTests {
    private func disposition(sendOnReturn: Bool = true,
                             keyCode: UInt16 = 36,
                             isComposing: Bool = false,
                             shift: Bool = false,
                             command: Bool = false,
                             option: Bool = false,
                             control: Bool = false,
                             hasContent: Bool = true) -> ReturnKeyDisposition {
        ReturnKeyPolicy.disposition(sendOnReturn: sendOnReturn,
                                    keyCode: keyCode,
                                    isComposing: isComposing,
                                    hasShift: shift,
                                    hasCommand: command,
                                    hasOption: option,
                                    hasControl: control,
                                    hasContent: hasContent)
    }

    @Test func defaultModeLetsReturnInsertNewline() {
        #expect(disposition(sendOnReturn: false) == .passThrough)
    }

    @Test func plainReturnAndKeypadEnterSend() {
        #expect(disposition() == .send)
        #expect(disposition(keyCode: 76) == .send)
    }

    @Test func emptyComposerConsumesReturnInsteadOfInsertingBlankLine() {
        #expect(disposition(hasContent: false) == .consume)
    }

    @Test func modifiedReturnAndComposingTextPassThrough() {
        #expect(disposition(shift: true) == .passThrough)
        #expect(disposition(command: true) == .passThrough)
        #expect(disposition(option: true) == .passThrough)
        #expect(disposition(control: true) == .passThrough)
        #expect(disposition(isComposing: true) == .passThrough)
    }

    @Test func otherKeysPassThrough() {
        #expect(disposition(keyCode: 49) == .passThrough)
    }
}
