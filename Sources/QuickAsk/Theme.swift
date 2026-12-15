import AppKit
import SwiftUI

enum Theme {
    /// 用于填充背景并搭配白色文字的蓝色；两种外观下保持一致以确保对比度。
    static let blue = Color(red: 0.115, green: 0.36, blue: 0.85)
    static let userBubble = blue

    /// 图标、链接、焦点边框等前景强调色；深色模式下更亮。
    static let accent = dynamic(
        light: NSColor(red: 0.115, green: 0.36, blue: 0.85, alpha: 1),
        dark: NSColor(red: 0.45, green: 0.65, blue: 1.0, alpha: 1)
    )
    static let ink = dynamic(
        light: NSColor(red: 0.10, green: 0.14, blue: 0.21, alpha: 1),
        dark: NSColor(calibratedWhite: 0.92, alpha: 1)
    )
    static let muted = dynamic(
        light: NSColor(red: 0.36, green: 0.41, blue: 0.49, alpha: 1),
        dark: NSColor(calibratedWhite: 0.64, alpha: 1)
    )
    static let line = dynamic(
        light: NSColor(red: 0.87, green: 0.89, blue: 0.92, alpha: 1),
        dark: NSColor(calibratedWhite: 0.24, alpha: 1)
    )
    static let panelBackground = dynamic(
        light: .white,
        dark: NSColor(red: 0.105, green: 0.112, blue: 0.125, alpha: 1)
    )
    static let assistantBubble = dynamic(
        light: NSColor(red: 0.965, green: 0.972, blue: 0.98, alpha: 1),
        dark: NSColor(red: 0.145, green: 0.155, blue: 0.17, alpha: 1)
    )
    static let composerBackground = dynamic(
        light: NSColor(calibratedWhite: 0.975, alpha: 1),
        dark: NSColor(red: 0.145, green: 0.152, blue: 0.165, alpha: 1)
    )
    static let cardBackground = dynamic(
        light: NSColor(calibratedWhite: 0.97, alpha: 1),
        dark: NSColor(red: 0.135, green: 0.145, blue: 0.16, alpha: 1)
    )
    static let codeBackground = dynamic(
        light: NSColor(calibratedWhite: 0.965, alpha: 1),
        dark: NSColor(red: 0.12, green: 0.13, blue: 0.145, alpha: 1)
    )
    static let codeKeyword = Color(nsColor: .systemPurple)
    static let codeString = Color(nsColor: .systemRed)
    static let codeNumber = Color(nsColor: .systemOrange)
    static let codeComment = Color(nsColor: .secondaryLabelColor)

    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}
