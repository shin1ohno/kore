import AppKit

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// One transparent overlay per display (a single window cannot span displays when
/// "Displays have separate Spaces" is on). It follows the mouse, outlines the element
/// under it, click confirms, Esc cancels.
@MainActor
final class PointerOverlay {
    var onConfirm: ((ElementSnapshot) -> Void)?
    var onCancel: (() -> Void)?

    private var panels: [NSPanel] = []
    private var views: [OverlayView] = []
    private var current: ElementSnapshot? {
        didSet { views.forEach { $0.current = current } }
    }

    func show() {
        close()
        for screen in NSScreen.screens {
            let panel = OverlayPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false, screen: screen)
            panel.level = .screenSaver
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.acceptsMouseMovedEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let view = OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.onMove = { [weak self] in self?.refresh() }
            view.onClick = { [weak self] in self?.confirm() }
            view.onCancel = { [weak self] in self?.close(); self?.onCancel?() }
            panel.contentView = view
            panel.setFrame(screen.frame, display: true)
            panels.append(panel)
            views.append(view)
        }
        NSApp.activate(ignoringOtherApps: true)
        let mouse = NSEvent.mouseLocation
        let keyPanel = panels.first { $0.frame.contains(mouse) } ?? panels.first
        for panel in panels where panel !== keyPanel { panel.orderFrontRegardless() }
        keyPanel?.makeKeyAndOrderFront(nil)
        if let keyPanel, let view = keyPanel.contentView { keyPanel.makeFirstResponder(view) }
        refresh()
    }

    func close() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        views.removeAll()
        current = nil
    }

    /// Global AX point (top-left origin of the primary display) for the mouse position.
    private func axPoint() -> CGPoint {
        let ns = NSEvent.mouseLocation
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: ns.x, y: primaryHeight - ns.y)
    }

    private func refresh() {
        if case .element(let snap) = ElementProbe.probe(at: axPoint()) { current = snap } else { current = nil }
    }

    private func confirm() {
        refresh()
        if let snap = current {
            close()
            onConfirm?(snap)
        } else {
            NSSound.beep()
        }
    }
}

private final class OverlayView: NSView {
    var onMove: (() -> Void)?
    var onClick: (() -> Void)?
    var onCancel: (() -> Void)?
    var current: ElementSnapshot? { didSet { needsDisplay = true } }

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) { onMove?() }
    override func mouseDown(with event: NSEvent) { onClick?() }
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
        guard rect.intersects(bounds) else { return }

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
