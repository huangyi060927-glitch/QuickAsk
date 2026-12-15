import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("usage: swift make-icon.swift <output.png>\n", stderr)
    exit(2)
}
let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])

let size: CGFloat = 1024
let canvas = NSImage(size: NSSize(width: size, height: size))
canvas.lockFocus()
NSGraphicsContext.current?.imageInterpolation = .high

let backgroundRect = NSRect(x: 68, y: 68, width: 888, height: 888)
let backgroundPath = NSBezierPath(roundedRect: backgroundRect, xRadius: 200, yRadius: 200)
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.16, green: 0.40, blue: 0.92, alpha: 1),
    NSColor(calibratedRed: 0.07, green: 0.25, blue: 0.71, alpha: 1)
])!
gradient.draw(in: backgroundPath, angle: 90)

NSColor.white.withAlphaComponent(0.16).setStroke()
let highlight = NSBezierPath(roundedRect: backgroundRect.insetBy(dx: 3, dy: 3),
                             xRadius: 197,
                             yRadius: 197)
highlight.lineWidth = 6
highlight.stroke()

// Speech bubble tail.
let tail = NSBezierPath()
tail.move(to: NSPoint(x: 320, y: 380))
tail.line(to: NSPoint(x: 245, y: 185))
tail.line(to: NSPoint(x: 470, y: 360))
tail.close()
NSColor.white.setFill()
tail.fill()

// Speech bubble body.
let bubbleRect = NSRect(x: 220, y: 350, width: 584, height: 410)
let bubble = NSBezierPath(roundedRect: bubbleRect, xRadius: 135, yRadius: 135)
bubble.fill()

let font = NSFont(name: "PingFangSC-Semibold", size: 330)
    ?? NSFont.systemFont(ofSize: 330, weight: .semibold)
let textColor = NSColor(calibratedRed: 0.10, green: 0.33, blue: 0.84, alpha: 1)
let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
let attributes: [NSAttributedString.Key: Any] = [
    .font: font,
    .foregroundColor: textColor,
    .paragraphStyle: paragraph
]
let drawing = "问" as NSString
let textSize = drawing.size(withAttributes: attributes)
let textRect = NSRect(x: bubbleRect.midX - textSize.width / 2,
                      y: bubbleRect.midY - textSize.height / 2 - 10,
                      width: textSize.width,
                      height: textSize.height)
drawing.draw(in: textRect, withAttributes: attributes)

canvas.unlockFocus()

guard let tiff = canvas.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fputs("failed to render icon\n", stderr)
    exit(1)
}
try png.write(to: outputURL)
