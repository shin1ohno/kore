import XCTest
@testable import Kore

final class DeltasTests: XCTestCase {
    func testAppendsNewSuffix() {
        XCTAssertEqual(Deltas.step(previous: "Hel", current: "Hello"), .append("lo"))
    }

    func testFirstSnapshotAppendsEverything() {
        XCTAssertEqual(Deltas.step(previous: "", current: "Hi"), .append("Hi"))
    }

    func testUnchangedYieldsNothing() {
        XCTAssertNil(Deltas.step(previous: "Hi", current: "Hi"))
        XCTAssertNil(Deltas.step(previous: "", current: ""))
    }

    func testRewriteReplacesWholeAnswer() {
        XCTAssertEqual(Deltas.step(previous: "Hello", current: "Help"), .replace("Help"))
    }

    func testShrinkReplaces() {
        XCTAssertEqual(Deltas.step(previous: "Hello", current: "Hel"), .replace("Hel"))
    }

    func testMultibyteSuffix() {
        XCTAssertEqual(Deltas.step(previous: "これ", current: "これは画面"), .append("は画面"))
    }
}
