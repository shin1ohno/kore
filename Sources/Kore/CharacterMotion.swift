import CoreGraphics
import Foundation

/// Where the character is while it follows the pointer. Global AppKit coordinates (y up);
/// `position` is the middle of the image's bottom edge.
struct CharacterMotion {
    static let entryDuration = 0.6
    static let size = CGSize(width: 84, height: 74.5)

    private(set) var position: CGPoint
    private(set) var facingLeft = false
    private(set) var isMoving = false
    private let start: CGPoint
    private var elapsed: Double

    /// Runs in from the top middle of `screen`; with reduced motion it is simply there.
    init(screen: CGRect, target: CGPoint, reduceMotion: Bool) {
        start = CGPoint(x: screen.midX, y: screen.maxY - Self.size.height)
        position = reduceMotion ? target : start
        elapsed = reduceMotion ? Self.entryDuration : 0
    }

    /// Below and right of the pointer, under its label; flipped at the screen's edges.
    static func target(pointer: CGPoint, screen: CGRect) -> CGPoint {
        var x = pointer.x + 20 + size.width / 2
        var y = pointer.y - 34 - size.height
        if x + size.width / 2 > screen.maxX { x = pointer.x - 16 - size.width / 2 }
        if y < screen.minY { y = pointer.y + 16 }
        return CGPoint(x: x, y: y)
    }

    mutating func step(_ dt: Double, target: CGPoint) {
        guard dt > 0 else { return }
        let old = position
        if elapsed < Self.entryDuration {
            elapsed += dt
            let t = min(1, elapsed / Self.entryDuration)
            let eased = 1 - pow(1 - t, 3)
            // Three hops that get smaller on the way.
            let hop = abs(sin(t * .pi * 3)) * 26 * (1 - t)
            position = CGPoint(x: start.x + (target.x - start.x) * eased,
                               y: start.y + (target.y - start.y) * eased + hop)
        } else {
            let share = 1 - exp(-dt * 12)
            position = CGPoint(x: old.x + (target.x - old.x) * share, y: old.y + (target.y - old.y) * share)
        }
        let dx = position.x - old.x
        isMoving = elapsed < Self.entryDuration || hypot(dx, position.y - old.y) / dt > 60
        if dx < -0.5 { facingLeft = true } else if dx > 0.5 { facingLeft = false }
    }

    /// Snaps onto the target once it is as good as there, so the caller can stop its timer.
    mutating func settle(at target: CGPoint) -> Bool {
        guard elapsed >= Self.entryDuration, hypot(target.x - position.x, target.y - position.y) < 0.5 else {
            return false
        }
        position = target
        isMoving = false
        return true
    }

    var frame: CGRect {
        CGRect(x: position.x - Self.size.width / 2, y: position.y, width: Self.size.width, height: Self.size.height)
    }
}

/// Which pose the character takes on the answer panel.
enum CharacterMood {
    static let stretchSeconds = 4.0
    static let sleepSeconds = 60.0

    /// `idle` is how long the last answer has been in `state`.
    static func pose(state: Exchange.State?, idle: Double) -> CharacterPose {
        switch state {
        case .streaming: return .think
        case .failed, .refused: return .oops
        case .done where idle < stretchSeconds: return .stretch
        case .done, .stopped, nil: return idle < sleepSeconds ? .wait : .sleep
        }
    }
}
