import CoreGraphics

/// How the art is deformed at one instant, on top of where the motion has put it.
struct CharacterShape: Equatable {
    /// Positive is flat and wide, negative tall and thin.
    var squash = 0.0
    var tilt = 0.0
    /// Shares of the art's width and height.
    var dx = 0.0
    var dy = 0.0

    static let neutral = CharacterShape()
}

/// Short performances, pose to pose with slow in and slow out: most gather the other way first
/// (anticipation), overshoot and settle (follow through). Each ends at rest.
enum CharacterGesture: CaseIterable {
    /// Drops onto the panel and lands.
    case drop
    /// A wobble after stopping.
    case wobble
    /// Arms and legs popping out, or back in.
    case pop
    case hop
    case cheer
    case reach
    case flinch
    case duck
    case ponder
    case breathe

    var duration: Double {
        switch self {
        case .wobble: return 0.45
        case .hop: return 0.5
        case .pop: return 0.55
        case .duck: return 0.6
        case .drop: return 0.7
        case .flinch: return 0.8
        case .cheer: return 0.9
        case .reach: return 1.6
        case .ponder: return 2.2
        case .breathe: return 2.4
        }
    }

    /// `t` runs from 0 to 1.
    func shape(at t: Double) -> CharacterShape {
        guard t < 1, let next = keys.firstIndex(where: { $0.at > t }), next > 0 else {
            return t <= 0 ? keys[0].shape : .neutral
        }
        let a = keys[next - 1], b = keys[next]
        let u = (t - a.at) / (b.at - a.at)
        let eased = u * u * (3 - 2 * u)
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * eased }
        return CharacterShape(squash: mix(a.shape.squash, b.shape.squash), tilt: mix(a.shape.tilt, b.shape.tilt),
                              dx: mix(a.shape.dx, b.shape.dx), dy: mix(a.shape.dy, b.shape.dy))
    }

    private struct Key {
        let at: Double
        let shape: CharacterShape

        init(_ at: Double, squash: Double = 0, tilt: Double = 0, dx: Double = 0, dy: Double = 0) {
            self.at = at
            shape = CharacterShape(squash: squash, tilt: tilt, dx: dx, dy: dy)
        }
    }

    private var keys: [Key] {
        switch self {
        case .drop:
            return [Key(0, squash: -0.2, dy: 0.45), Key(0.3, squash: -0.25), Key(0.45, squash: 0.32),
                    Key(0.65, squash: -0.12, dy: 0.07), Key(0.82, squash: 0.07), Key(1)]
        case .wobble:
            return [Key(0), Key(0.2, squash: 0.16), Key(0.48, squash: -0.09), Key(0.74, squash: 0.04), Key(1)]
        case .pop:
            return [Key(0), Key(0.15, squash: 0.32), Key(0.36, squash: -0.2), Key(0.6, squash: 0.09),
                    Key(0.8, squash: -0.04), Key(1)]
        case .hop:
            return [Key(0), Key(0.2, squash: 0.2), Key(0.45, squash: -0.18, dy: 0.18), Key(0.66, squash: 0.16),
                    Key(0.83, squash: -0.05), Key(1)]
        case .cheer:
            return [Key(0), Key(0.18, squash: 0.25), Key(0.4, squash: -0.22, tilt: 0.08, dy: 0.28),
                    Key(0.55, squash: -0.05, tilt: -0.08, dy: 0.3), Key(0.72, squash: 0.22),
                    Key(0.86, squash: -0.07), Key(1)]
        case .reach:
            return [Key(0), Key(0.15, squash: 0.2), Key(0.45, squash: -0.28, tilt: 0.06),
                    Key(0.7, squash: -0.26, tilt: -0.04), Key(0.85, squash: 0.12), Key(1)]
        case .flinch:
            return [Key(0), Key(0.12, squash: -0.18, dy: 0.1), Key(0.27, squash: 0.1, tilt: -0.12, dx: 0.12),
                    Key(0.42, tilt: 0.1, dx: -0.1), Key(0.57, tilt: -0.06, dx: 0.07),
                    Key(0.72, tilt: 0.03, dx: -0.04), Key(1)]
        case .duck:
            return [Key(0), Key(0.2, squash: 0.28), Key(0.36, squash: 0.26, dx: 0.04), Key(0.48, squash: 0.26, dx: -0.04),
                    Key(0.6, squash: 0.24, dx: 0.02), Key(0.8, squash: 0.18), Key(1)]
        case .ponder:
            return [Key(0), Key(0.25, squash: 0.03, tilt: 0.12), Key(0.5, tilt: 0.12),
                    Key(0.75, squash: 0.03, tilt: -0.08), Key(1)]
        case .breathe:
            return [Key(0), Key(0.45, squash: 0.055), Key(1)]
        }
    }
}

/// What the character does when it takes a pose, and what it keeps doing in it.
enum CharacterActing {
    static func entry(_ pose: CharacterPose, from old: CharacterPose) -> CharacterGesture? {
        switch pose {
        case .done: return .cheer
        case .stretch: return .reach
        case .oops: return .flinch
        case .hide: return .duck
        case .point: return .hop
        case .think: return CharacterMood.hasLimbs(old) ? nil : .pop
        case .sleep: return .wobble
        case .wait: return CharacterMood.hasLimbs(old) ? .pop : nil
        case .blink: return nil
        }
    }

    /// A gesture repeated with `rest` seconds between: a sign of life, with no redraws during the rest. A waiting one blinks instead of breathing every other time.
    static func idle(_ pose: CharacterPose) -> (gesture: CharacterGesture, rest: Double, blinks: Bool)? {
        switch pose {
        case .think: return (.ponder, 0.9, false)
        case .sleep: return (.breathe, 2.6, false)
        case .wait: return (.breathe, 2.6, true)
        case .point, .hide, .blink, .done, .stretch, .oops: return nil
        }
    }
}
