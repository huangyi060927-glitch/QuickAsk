import AppKit
import Testing
@testable import QuickAskCore

@Suite struct HotKeyConfigTests {
    @Test func defaultsDisplay() {
        #expect(HotKeyConfig.defaultToggle.display == "⌥Space")
        #expect(HotKeyConfig.defaultCapture.display == "⌥⇧Space")
        #expect(HotKeyConfig.defaultToggle.isValid)
        #expect(HotKeyConfig.defaultCapture.isValid)
    }

    @Test func commandOnlyIsRejected() {
        let commandOnly = HotKeyConfig(keyCode: 40,
                                       modifiers: HotKeyModifiers.command,
                                       keyLabel: "K")
        #expect(!commandOnly.isValid)
        let commandShift = HotKeyConfig(keyCode: 40,
                                        modifiers: HotKeyModifiers.command | HotKeyModifiers.shift,
                                        keyLabel: "K")
        #expect(commandShift.isValid)
    }

    @Test func combinationComparisonIgnoresLabel() {
        let first = HotKeyConfig(keyCode: 49, modifiers: HotKeyModifiers.option, keyLabel: "Space")
        let second = HotKeyConfig(keyCode: 49, modifiers: HotKeyModifiers.option, keyLabel: "SPACE")
        #expect(first.hasSameCombination(as: second))
        #expect(first != second)
    }

    @Test func roundTripAndDisplayWithAllModifiers() throws {
        let config = HotKeyConfig(keyCode: 40,
                                  modifiers: HotKeyModifiers.command
                                    | HotKeyModifiers.shift
                                    | HotKeyModifiers.option
                                    | HotKeyModifiers.control,
                                  keyLabel: "K")
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(HotKeyConfig.self, from: data)
        #expect(decoded == config)
        #expect(decoded.display == "⌃⌥⇧⌘K")
    }
}
