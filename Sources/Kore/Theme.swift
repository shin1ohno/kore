import AppKit
import SwiftUI

/// The one palette for Kore's own surfaces, dark so they stand apart from the app underneath.
enum Theme {
    static let panel = color(0x1B1E26)
    static let field = color(0x0F1117)
    static let raised = color(0x2E3340)
    static let line = color(0x454B5A)
    static let muted = color(0xAEB5C4)
    static let blue = color(0x2456E6)
    static let lightBlue = color(0x8FB0FF)

    static func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension NSColor {
    var ui: Color { Color(nsColor: self) }
}

/// Corner brackets around the pointed-at element.
enum Brackets {
    static func draw(around rect: CGRect) {
        let r = rect.insetBy(dx: -5, dy: -5)
        let arm = max(6, min(20, min(r.width, r.height) / 3))
        let path = NSBezierPath()
        for (corner, dx, dy) in [(CGPoint(x: r.minX, y: r.minY), 1.0, 1.0), (CGPoint(x: r.maxX, y: r.minY), -1.0, 1.0),
                                 (CGPoint(x: r.minX, y: r.maxY), 1.0, -1.0), (CGPoint(x: r.maxX, y: r.maxY), -1.0, -1.0)] {
            path.move(to: CGPoint(x: corner.x, y: corner.y + arm * dy))
            path.line(to: corner)
            path.line(to: CGPoint(x: corner.x + arm * dx, y: corner.y))
        }
        path.lineWidth = 3
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        Theme.blue.setStroke()
        path.stroke()
    }
}
