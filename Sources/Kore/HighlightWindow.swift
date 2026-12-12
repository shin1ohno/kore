import AppKit

/// Click-through window that keeps the brackets and the line to the panel on screen.
@MainActor
final class HighlightWindow {
    private var panel: NSPanel?

    /// `anchor` and `connector` are global AppKit coordinates.
    func show(anchor: CGRect, connector: PanelPlacement.Connector?, on screen: CGRect) {
        let panel = self.panel ?? Self.make()
        self.panel = panel
        panel.setFrame(screen, display: false)
        let view = HighlightView(frame: CGRect(origin: .zero, size: screen.size))
        view.anchor = anchor.offsetBy(dx: -screen.minX, dy: -screen.minY)
        view.connector = connector.map {
            PanelPlacement.Connector(from: CGPoint(x: $0.from.x - screen.minX, y: $0.from.y - screen.minY),
                                     to: CGPoint(x: $0.to.x - screen.minX, y: $0.to.y - screen.minY))
        }
        panel.contentView = view
        panel.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }

    private static func make() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        // Below the panels, so the line never covers one while it is dragged.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }
}

final class HighlightView: NSView {
    var anchor = CGRect.zero
    var connector: PanelPlacement.Connector?

    override func draw(_ dirtyRect: NSRect) {
        Brackets.draw(around: anchor)
        guard let connector else { return }
        let line = NSBezierPath()
        line.move(to: connector.from)
        line.line(to: connector.to)
        line.lineWidth = 2
        Theme.blue.setStroke()
        line.stroke()
        Theme.blue.setFill()
        NSBezierPath(ovalIn: CGRect(x: connector.from.x - 4, y: connector.from.y - 4, width: 8, height: 8)).fill()
    }
}
