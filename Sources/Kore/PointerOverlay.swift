import AppKit

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Full-screen transparent overlay: follows the mouse, outlines the element under it,
/// click confirms, Esc cancels.
@MainActor
final class PointerOverlay {
    var onConfirm: ((ElementSnapshot) -> Void)?
    var onCancel: (() -> Void)?

    private var panel: NSPanel?
    private var view: OverlayView?

    func show() {
        let union = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
        let panel = OverlayPanel(contentRect: union, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let view = OverlayView(frame: CGRect(origin: .zero, size: union.size))
        view.onConfirm = { [weak self] snap in self?.close(); self?.onConfirm?(snap) }
        view.onCancel = { [weak self] in self?.close(); self?.onCancel?() }
        panel.contentView = view
        self.panel = panel
        self.view = view
        panel.setFrame(union, display: true)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeFirstResponder(view)
        view.refresh()
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
        view = nil
    }
}

private final class OverlayView: NSView {
    var onConfirm: ((ElementSnapshot) -> Void)?
    var onCancel: (() -> Void)?
    private var current: ElementSnapshot?

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    /// Global AX point (top-left origin) for the current mouse position.
    private func axPoint() -> CGPoint {
        let ns = NSEvent.mouseLocation
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: ns.x, y: primaryHeight - ns.y)
    }

    func refresh() {
        current = ElementProbe.snapshot(at: axPoint())
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) { refresh() }
    override func mouseDown(with event: NSEvent) {
        refresh()
        if let current { onConfirm?(current) } else { NSSound.beep() }
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onCancel?() } else { super.keyDown(with: event) }
    }

    override func draw(_ dirtyRect: NSRect) {
        // Near-invisible fill so the window still receives mouse events.
        NSColor(white: 0, alpha: 0.01).setFill()
        bounds.fill()
        guard let snap = current, snap.frame.width > 0, let window else { return }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let globalNS = CGRect(x: snap.frame.minX, y: primaryHeight - snap.frame.maxY,
                              width: snap.frame.width, height: snap.frame.height)
        let rect = globalNS.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY)

        NSColor.systemBlue.withAlphaComponent(0.15).setFill()
        rect.fill()
        let path = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
        path.lineWidth = 2
        NSColor.systemBlue.setStroke()
        path.stroke()

        let text = ContextFormatter.label(snap) as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white]
        let size = text.size(withAttributes: attrs)
        var box = CGRect(x: rect.minX, y: rect.maxY + 4, width: size.width + 12, height: size.height + 6)
        if box.maxY > bounds.maxY { box.origin.y = rect.minY - box.height - 4 }
        NSColor.systemBlue.setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        text.draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3), withAttributes: attrs)
    }
}
