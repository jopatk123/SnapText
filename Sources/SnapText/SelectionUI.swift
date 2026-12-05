import AppKit

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var onCancel: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

@MainActor
final class SelectionController {
    private var panels: [KeyPanel] = []
    private var completion: ((Selection?) -> Void)?

    func begin(_ callback: @escaping (Selection?) -> Void) {
        dismiss()
        completion = callback
        let mouse = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            let window = KeyPanel(contentRect: screen.frame, styleMask: [.borderless],
                                  backing: .buffered, defer: false, screen: screen)
            window.setFrame(screen.frame, display: false)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.isReleasedWhenClosed = false
            window.onCancel = { [weak self] in self?.finish(nil) }
            let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.onCancel = window.onCancel
            view.onSelect = { [weak self] rect in
                let global = rect.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
                self?.finish(Selection(screen: screen, rect: global))
            }
            window.contentView = view
            window.orderFrontRegardless()
            if screen.frame.contains(mouse) { window.makeKey(); window.makeFirstResponder(view) }
            panels.append(window)
        }
        if panels.isEmpty { finish(nil) }
        else if !panels.contains(where: \.isKeyWindow) {
            panels.first?.makeKey()
            panels.first?.makeFirstResponder(panels.first?.contentView)
        }
    }

    func dismiss() {
        completion = nil
        let old = panels
        panels.removeAll()
        old.forEach { $0.orderOut(nil) }
    }

    private func finish(_ selection: Selection?) {
        let callback = completion
        dismiss()
        callback?(selection)
    }
}

final class SelectionView: NSView {
    private var start: CGPoint?
    private var end: CGPoint?
    var onSelect: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onCancel?() } else { super.keyDown(with: event) }
    }
    override func rightMouseDown(with event: NSEvent) { onCancel?() }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        start = point(event)
        end = start
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        end = point(event)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        end = point(event)
        if let rect = selected, rect.width >= 6, rect.height >= 6 { onSelect?(rect) }
        else { start = nil; end = nil; needsDisplay = true }
    }

    private func point(_ event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        return CGPoint(x: max(0, min(bounds.width, point.x)), y: max(0, min(bounds.height, point.y)))
    }
    private var selected: CGRect? {
        guard let a = start, let b = end else { return nil }
        return CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(a.x-b.x), height: abs(a.y-b.y))
    }
    override func draw(_ dirtyRect: NSRect) {
        let shade = NSBezierPath(rect: bounds)
        if let selected, !selected.isEmpty { shade.appendRect(selected) }
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.44).setFill()
        shade.fill()
        if let selected, !selected.isEmpty {
            NSColor.systemTeal.setStroke()
            let border = NSBezierPath(rect: selected.insetBy(dx: 0.5, dy: 0.5))
            border.lineWidth = 1
            border.stroke()
        }
        let badge = (selected == nil ? "拖动选区 · Esc 取消" : "松开完成 · Esc 取消") as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let textSize = badge.size(withAttributes: attributes)
        let label = CGRect(x: bounds.midX - (textSize.width+28)/2, y: bounds.maxY-66,
                           width: textSize.width+28, height: textSize.height+16)
        if selected?.intersects(label) != true {
            NSColor.black.withAlphaComponent(0.68).setFill()
            NSBezierPath(roundedRect: label, xRadius: 9, yRadius: 9).fill()
            badge.draw(at: CGPoint(x: label.minX+14, y: label.minY+8), withAttributes: attributes)
        }
    }
}
