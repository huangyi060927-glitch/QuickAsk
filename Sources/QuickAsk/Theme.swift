import AppKit
import SwiftUI

enum Theme {
    static let blue = Color(red: 0.115, green: 0.36, blue: 0.85)
    static let ink = Color(red: 0.10, green: 0.14, blue: 0.21)
    static let muted = Color(red: 0.36, green: 0.41, blue: 0.49)
    static let line = Color(red: 0.87, green: 0.89, blue: 0.92)
    static let assistantBubble = Color(red: 0.965, green: 0.972, blue: 0.98)
    static let codeBackground = Color(nsColor: .controlBackgroundColor)
    static let codeKeyword = Color(nsColor: .systemPurple)
    static let codeString = Color(nsColor: .systemRed)
    static let codeNumber = Color(nsColor: .systemOrange)
    static let codeComment = Color(nsColor: .secondaryLabelColor)
}
