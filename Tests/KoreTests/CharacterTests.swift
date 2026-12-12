import AppKit
import XCTest
@testable import Kore

final class CharacterTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    func testRunsInFromTheTopMiddleAndArrives() {
        let target = CGPoint(x: 300, y: 200)
        var motion = CharacterMotion(screen: screen, target: target, reduceMotion: false)
        XCTAssertEqual(motion.position.x, screen.midX)
        XCTAssertGreaterThan(motion.position.y, 800)
        for _ in 0..<60 { motion.step(1.0 / 60, target: target) }
        XCTAssertEqual(motion.position.x, target.x, accuracy: 0.5)
        XCTAssertEqual(motion.position.y, target.y, accuracy: 0.5)
        XCTAssertFalse(motion.isMoving)
        XCTAssertTrue(motion.facingLeft)
    }

    func testSettlesOnlyAfterArriving() {
        let target = CGPoint(x: 300, y: 200)
        var motion = CharacterMotion(screen: screen, target: target, reduceMotion: false)
        XCTAssertFalse(motion.settle(at: target))
        for _ in 0..<90 { motion.step(1.0 / 60, target: target) }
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
        XCTAssertEqual(CharacterMood.pose(state: .done, idle: 0), .stretch)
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
