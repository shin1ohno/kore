import CoreGraphics
import Foundation

/// Where the character is while it follows the pointer. Global AppKit coordinates (y up);
/// `position` is the middle of the image's bottom edge.
///
/// It arrives in four beats: peeks over the top edge, gathers itself, dives past the spot and
/// wobbles to rest. After that it trails the pointer on a loose spring.
struct CharacterMotion {
    static let peekEnd = 0.3
    static let gatherEnd = 0.48
    static let diveEnd = 0.96
    static let entryDuration = 1.36
    static let size = CGSize(width: 84, height: 74.5)

    private(set) var position: CGPoint
    /// Positive is flat and wide, negative tall and thin.
    private(set) var squash = 0.0
    /// Radians, anticlockwise.
    private(set) var tilt = 0.0
    private(set) var facingLeft = false
    private(set) var isMoving = false
    private var velocity = CGVector.zero
    private var elapsed = 0.0
    /// Seconds it has been nearly still, so that the dip after an overshoot does not count as a stop.
    private var quiet = 0.0
    private let screen: CGRect
    /// Where it comes out from: the top of the screen, or the lower edge of the camera notch,
    /// which would otherwise hide the first beats. Everything above it is not visible.
    private let ceiling: CGFloat
    private let reduceMotion: Bool

    /// Comes out at the top middle of `screen`, `notch` points down; with reduced motion it is
    /// simply at the target.
    init(screen: CGRect, notch: CGFloat = 0, target: CGPoint, reduceMotion: Bool) {
        self.screen = screen
        ceiling = screen.maxY - notch
        self.reduceMotion = reduceMotion
        position = reduceMotion ? target : CGPoint(x: screen.midX, y: ceiling)
        if reduceMotion { elapsed = Self.entryDuration }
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
        if reduceMotion {
            position = target
        } else {
            elapsed += dt
            if elapsed < Self.diveEnd {
                enter(target: target)
            } else {
                follow(dt, target: target)
            }
        }
        let dx = position.x - old.x
        quiet = speed < 20 ? quiet + dt : 0
        isMoving = !reduceMotion && (isArriving || speed > 60 || (isMoving && quiet < 0.1))
        if dx < -0.5 { facingLeft = true } else if dx > 0.5 { facingLeft = false }
    }

    /// Still in the entrance, landing included.
    var isArriving: Bool { !reduceMotion && elapsed < Self.entryDuration }

    private var speed: Double { hypot(velocity.dx, velocity.dy) }

    private mutating func enter(target: CGPoint) {
        let peek = ceiling - Self.size.height * 0.85
        let gathered = ceiling - Self.size.height * 0.6
        tilt = 0
        if elapsed < Self.peekEnd {
            let t = elapsed / Self.peekEnd
            position = CGPoint(x: screen.midX, y: ceiling + (peek - ceiling) * Self.easeOut(t))
            squash = 0
            // A curious tilt of the head as it looks out.
            tilt = 0.14 * sin(.pi * t)
        } else if elapsed < Self.gatherEnd {
            let t = Self.easeOut((elapsed - Self.peekEnd) / (Self.gatherEnd - Self.peekEnd))
            position = CGPoint(x: screen.midX, y: peek + (gathered - peek) * t)
            squash = 0.22 * t
        } else {
            let t = (elapsed - Self.gatherEnd) / (Self.diveEnd - Self.gatherEnd)
            // Across slowly in and out, down with a spring that passes the mark: an arc, not a line.
            position = CGPoint(x: screen.midX + (target.x - screen.midX) * t * t * (3 - 2 * t),
                               y: gathered + (target.y - gathered) * Self.backOut(t))
            squash = 0.22 * max(0, 1 - t * 4) - 0.3 * sin(.pi * t)
        }
    }

    private mutating func follow(_ dt: Double, target: CGPoint) {
        velocity.dx += (170 * (target.x - position.x) - 17 * velocity.dx) * dt
        velocity.dy += (170 * (target.y - position.y) - 17 * velocity.dy) * dt
        position.x += velocity.dx * dt
        position.y += velocity.dy * dt
        let stretch = min(0.22, speed / 3500)
        squash = abs(velocity.dy) > abs(velocity.dx) ? -stretch : stretch
        let landed = elapsed - Self.diveEnd
        if elapsed < Self.entryDuration { squash += 0.34 * exp(-8 * landed) * sin(20 * landed) }
        tilt = max(-0.2, min(0.2, -velocity.dx / 4000))
    }

    private static func easeOut(_ t: Double) -> Double { 1 - pow(1 - t, 3) }

    private static func backOut(_ t: Double) -> Double {
        let back = 1.3
        return 1 + (back + 1) * pow(t - 1, 3) + back * pow(t - 1, 2)
    }

    /// Snaps onto the target once it is as good as there, so the caller can stop its timer.
    mutating func settle(at target: CGPoint) -> Bool {
        guard elapsed >= Self.entryDuration, speed < 8,
              hypot(target.x - position.x, target.y - position.y) < 0.5 else { return false }
        position = target
        velocity = .zero
        squash = 0
        tilt = 0
        isMoving = false
        return true
    }

    var frame: CGRect {
        CGRect(x: position.x - Self.size.width / 2, y: position.y, width: Self.size.width, height: Self.size.height)
    }
}

/// Which pose the character takes on the answer panel.
enum CharacterMood {
    static let cheerSeconds = 1.2
    static let stretchSeconds = 5.0
    static let sleepSeconds = 60.0

    /// `idle` is how long the last answer has been in `state`.
    static func pose(state: Exchange.State?, idle: Double) -> CharacterPose {
        switch state {
        case .streaming: return .think
        case .failed, .refused: return .oops
        case .done where idle < cheerSeconds: return .done
        case .done where idle < stretchSeconds: return .stretch
        case .done, .stopped, nil: return idle < sleepSeconds ? .wait : .sleep
        }
    }

    /// The bean it is while following or waiting; arms and legs come out to do something.
    static func hasLimbs(_ pose: CharacterPose) -> Bool {
        switch pose {
        case .wait, .blink, .point, .hide: return false
        case .think, .done, .oops, .stretch, .sleep: return true
        }
    }
}
