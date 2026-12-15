import AppKit

@MainActor
final class FloatingBallController {
    private let panel: NSPanel
    private let defaults = UserDefaults.standard
    private let size: CGFloat = 52
    private static let xKey = "QuickAsk.ball.x"
    private static let yKey = "QuickAsk.ball.y"

    init(onTap: @escaping () -> Void) {
        let view = BallView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        view.onClick = onTap

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: size, height: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = false
        self.panel = panel

        view.onDragEnd = { [weak self] in self?.savePosition() }
        restorePosition()
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    private func restorePosition() {
        if let x = defaults.object(forKey: Self.xKey) as? Double,
           let y = defaults.object(forKey: Self.yKey) as? Double {
            let frame = NSRect(x: x, y: y, width: size, height: size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) {
                panel.setFrameOrigin(NSPoint(x: x, y: y))
                return
            }
        }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.maxX - size - 20, y: visible.minY + 160))
    }

    private func savePosition() {
        defaults.set(Double(panel.frame.origin.x), forKey: Self.xKey)
        defaults.set(Double(panel.frame.origin.y), forKey: Self.yKey)
    }
}

final class PassthroughImageView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

final class BallView: NSView {
    var onClick: (() -> Void)?
    var onDragEnd: (() -> Void)?

    private let imageView = PassthroughImageView()
    private var startMouse: NSPoint?
    private var startOrigin: NSPoint?
    private var moved = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor(red: 0.115, green: 0.36, blue: 0.85, alpha: 1).cgColor
        layer?.cornerRadius = frameRect.width / 2
        layer?.masksToBounds = true

        imageView.image = NSImage(systemSymbolName: "bubble.left.and.text.bubble.right.fill",
                                  accessibilityDescription: "QuickAsk")
        imageView.contentTintColor = .white
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.setAccessibilityElement(false)
        addSubview(imageView)
        toolTip = "打开随手问"
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("打开随手问")
        setAccessibilityHelp("点击打开或收起浮窗")
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func layout() {
        super.layout()
        imageView.frame = bounds.insetBy(dx: 13, dy: 13)
        layer?.cornerRadius = min(bounds.width, bounds.height) / 2
    }

    override func mouseDown(with event: NSEvent) {
        startMouse = NSEvent.mouseLocation
        startOrigin = window?.frame.origin
        moved = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startMouse, let startOrigin, let window else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - startMouse.x
        let dy = now.y - startMouse.y
        if abs(dx) > 2 || abs(dy) > 2 { moved = true }
        window.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        if moved {
            onDragEnd?()
        } else {
            onClick?()
        }
        startMouse = nil
        startOrigin = nil
        moved = false
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }
}
