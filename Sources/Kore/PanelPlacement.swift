import CoreGraphics

/// Where a panel goes next to the pointed-at element. All rects are AppKit screen
/// coordinates (origin bottom-left) unless a name says otherwise.
enum PanelPlacement {
    enum Side: CaseIterable { case below, right, left, above }

    struct Result: Equatable {
        var frame: CGRect
        /// Line from the element to the panel; nil when the panel had to cover the element.
        var connector: Connector?
    }

    struct Connector: Equatable {
        var from: CGPoint
        var to: CGPoint
    }

    static let gap: CGFloat = 24
    static let margin: CGFloat = 8

    /// Accessibility frames have a top-left origin on the primary display.
    static func appKitRect(fromAX rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Tries each side in order and takes the first where the panel fits without covering the element.
    static func place(anchor: CGRect, size: CGSize, screen: CGRect, order: [Side]) -> Result {
        let area = screen.insetBy(dx: margin, dy: margin)
        for side in order {
            let frame = clamped(candidate(side, anchor: anchor, size: size), into: area)
            if !frame.intersects(anchor) {
                return Result(frame: frame, connector: connector(side, anchor: anchor, panel: frame))
            }
        }
        let fallback = clamped(candidate(order.first ?? .below, anchor: anchor, size: size), into: area)
        return Result(frame: fallback, connector: nil)
    }

    /// The line for a panel the user has dragged: which side it is on now.
    static func connector(anchor: CGRect, panel: CGRect) -> Connector? {
        let side: Side
        if panel.maxY <= anchor.minY { side = .below }
        else if panel.minY >= anchor.maxY { side = .above }
        else if panel.minX >= anchor.maxX { side = .right }
        else if panel.maxX <= anchor.minX { side = .left }
        else { return nil }
        return connector(side, anchor: anchor, panel: panel)
    }

    private static func candidate(_ side: Side, anchor: CGRect, size: CGSize) -> CGRect {
        let origin: CGPoint
        switch side {
        case .below: origin = CGPoint(x: anchor.minX, y: anchor.minY - gap - size.height)
        case .above: origin = CGPoint(x: anchor.minX, y: anchor.maxY + gap)
        case .right: origin = CGPoint(x: anchor.maxX + gap, y: anchor.maxY - size.height)
        case .left: origin = CGPoint(x: anchor.minX - gap - size.width, y: anchor.maxY - size.height)
        }
        return CGRect(origin: origin, size: size)
    }

    private static func clamped(_ rect: CGRect, into area: CGRect) -> CGRect {
        var r = rect
        r.origin.x = max(area.minX, min(r.origin.x, area.maxX - r.width))
        r.origin.y = max(area.minY, min(r.origin.y, area.maxY - r.height))
        return r
    }

    private static func connector(_ side: Side, anchor: CGRect, panel: CGRect) -> Connector {
        func overlapMid(_ a0: CGFloat, _ a1: CGFloat, _ b0: CGFloat, _ b1: CGFloat) -> CGFloat {
            let low = max(a0, b0), high = min(a1, b1)
            return low <= high ? (low + high) / 2 : (a0 + a1) / 2
        }
        switch side {
        case .below, .above:
            let x = overlapMid(anchor.minX, anchor.maxX, panel.minX, panel.maxX)
            return side == .below
                ? Connector(from: CGPoint(x: x, y: anchor.minY), to: CGPoint(x: x, y: panel.maxY))
                : Connector(from: CGPoint(x: x, y: anchor.maxY), to: CGPoint(x: x, y: panel.minY))
        case .right, .left:
            let y = overlapMid(anchor.minY, anchor.maxY, panel.minY, panel.maxY)
            return side == .right
                ? Connector(from: CGPoint(x: anchor.maxX, y: y), to: CGPoint(x: panel.minX, y: y))
                : Connector(from: CGPoint(x: anchor.minX, y: y), to: CGPoint(x: panel.maxX, y: y))
        }
    }
}
