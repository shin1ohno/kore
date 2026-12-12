import AppKit
import XCTest
@testable import Kore

final class CharacterTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    private func run(_ motion: inout CharacterMotion, _ seconds: Double, to target: CGPoint,
                     each: (CharacterMotion) -> Void = { _ in }) {
        for _ in 0..<Int(seconds * 60) {
            motion.step(1.0 / 60, target: target)
            each(motion)
        }
    }

    func testPeeksGathersDivesPastAndArrives() {
        let target = CGPoint(x: 300, y: 200)
        var motion = CharacterMotion(screen: screen, target: target, reduceMotion: false)
        XCTAssertEqual(motion.position, CGPoint(x: screen.midX, y: screen.maxY))
        run(&motion, 0.3, to: target)
        XCTAssertEqual(motion.position.x, screen.midX)
        XCTAssertLessThan(motion.position.y, screen.maxY - CharacterMotion.size.height / 2)
        run(&motion, 0.15, to: target)
        XCTAssertGreaterThan(motion.squash, 0.1)
        var lowest = motion.position.y, thinnest = 0.0
        run(&motion, 1.2, to: target) { lowest = min(lowest, $0.position.y); thinnest = min(thinnest, $0.squash) }
        XCTAssertLessThan(lowest, target.y - 10)
        XCTAssertLessThan(thinnest, -0.2)
        XCTAssertEqual(motion.position.x, target.x, accuracy: 0.5)
        XCTAssertEqual(motion.position.y, target.y, accuracy: 0.5)
        XCTAssertFalse(motion.isMoving)
        XCTAssertTrue(motion.facingLeft)
    }

    func testComesOutFromUnderTheNotch() {
        let target = CGPoint(x: 300, y: 200), notch: CGFloat = 38
        var motion = CharacterMotion(screen: screen, notch: notch, target: target, reduceMotion: false)
        XCTAssertEqual(motion.position.y, screen.maxY - notch)
        run(&motion, 0.3, to: target)
        // Most of it, face included, is below the notch when it peeks.
        XCTAssertLessThan(motion.position.y, screen.maxY - notch - CharacterMotion.size.height * 0.8)
    }

    func testTrailsThePointerPastTheMarkAndComesBack() {
        let start = CGPoint(x: 300, y: 200), next = CGPoint(x: 700, y: 200)
        var motion = CharacterMotion(screen: screen, target: start, reduceMotion: false)
        run(&motion, 2, to: start)
        var farthest = 0.0, lean = 0.0
        run(&motion, 1.2, to: next) { farthest = max(farthest, $0.position.x); lean = min(lean, $0.tilt) }
        XCTAssertGreaterThan(farthest, next.x + 5)
        XCTAssertLessThan(lean, -0.1)
        XCTAssertTrue(motion.settle(at: next))
        XCTAssertEqual(motion.squash, 0)
    }

    func testOnlyActionsHaveLimbs() {
        XCTAssertEqual(CharacterPose.allCases.filter { !CharacterMood.hasLimbs($0) }, [.wait, .blink, .point, .hide])
    }

    func testGesturesEndAtRest() {
        for gesture in CharacterGesture.allCases {
            let last = gesture.shape(at: 0.999)
            XCTAssertLessThan(abs(last.squash) + abs(last.tilt) + abs(last.dx) + abs(last.dy), 0.01, "\(gesture)")
            if gesture != .drop { XCTAssertEqual(gesture.shape(at: 0), .neutral, "\(gesture)") }
        }
    }

    func testAStopIsCountedOnce() {
        let start = CGPoint(x: 100, y: 200), next = CGPoint(x: 700, y: 200)
        var motion = CharacterMotion(screen: screen, target: start, reduceMotion: false)
        run(&motion, 2, to: start)
        var stops = 0, moving = motion.isMoving
        run(&motion, 2, to: next) {
            if moving && !$0.isMoving { stops += 1 }
            moving = $0.isMoving
        }
        XCTAssertEqual(stops, 1)
    }

    func testAHopGathersBeforeItJumps() {
        XCTAssertGreaterThan(CharacterGesture.hop.shape(at: 0.2).squash, 0.1)
        XCTAssertEqual(CharacterGesture.hop.shape(at: 0.2).dy, 0)
        XCTAssertGreaterThan(CharacterGesture.hop.shape(at: 0.45).dy, 0.1)
    }

    func testSettlesOnlyAfterArriving() {
        let target = CGPoint(x: 300, y: 200)
        var motion = CharacterMotion(screen: screen, target: target, reduceMotion: false)
        XCTAssertFalse(motion.settle(at: target))
        run(&motion, 2, to: target)
        XCTAssertTrue(motion.settle(at: target))
        XCTAssertEqual(motion.position, target)
        XCTAssertFalse(motion.settle(at: CGPoint(x: 500, y: 200)))
    }

    func testReducedMotionStartsAtTheTarget() {
        let target = CGPoint(x: 300, y: 200)
        XCTAssertEqual(CharacterMotion(screen: screen, target: target, reduceMotion: true).position, target)
    }

    func testStaysOnScreenAtTheEdges() {
        let corner = CharacterMotion.target(pointer: CGPoint(x: 1430, y: 10), screen: screen)
        XCTAssertLessThan(corner.x + CharacterMotion.size.width / 2, 1430)
        XCTAssertGreaterThan(corner.y, 10)
    }

    func testMoodFollowsTheAnswer() {
        XCTAssertEqual(CharacterMood.pose(state: .streaming, idle: 0), .think)
        XCTAssertEqual(CharacterMood.pose(state: .done, idle: 0), .done)
        XCTAssertEqual(CharacterMood.pose(state: .done, idle: 1.2), .stretch)
        XCTAssertEqual(CharacterMood.pose(state: .done, idle: 5), .wait)
        XCTAssertEqual(CharacterMood.pose(state: .done, idle: 60), .sleep)
        XCTAssertEqual(CharacterMood.pose(state: .stopped, idle: 0), .wait)
        XCTAssertEqual(CharacterMood.pose(state: .refused, idle: 90), .oops)
    }

    func testEveryPoseIsReadableArt() throws {
        for pose in CharacterPose.allCases {
            let image = try XCTUnwrap(NSImage(data: Data(pose.svg.utf8)), pose.rawValue)
            XCTAssertEqual(image.size, CGSize(width: 336, height: 298), pose.rawValue)
        }
    }
}
