import Carbon.HIToolbox
import XCTest
@testable import Kore

final class PanelPlacementTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let size = CGSize(width: 400, height: 200)

    func testBelowWhenThereIsRoom() {
        let anchor = CGRect(x: 100, y: 500, width: 200, height: 40)
        let r = PanelPlacement.place(anchor: anchor, size: size, screen: screen, order: [.below, .above])
        XCTAssertEqual(r.frame, CGRect(x: 100, y: 276, width: 400, height: 200))
        XCTAssertEqual(r.connector, PanelPlacement.Connector(from: CGPoint(x: 200, y: 500), to: CGPoint(x: 200, y: 476)))
    }

    func testNextSideWhenTheFirstWouldCoverTheElement() {
        let anchor = CGRect(x: 100, y: 20, width: 200, height: 40)
        let r = PanelPlacement.place(anchor: anchor, size: size, screen: screen, order: [.below, .above])
        XCTAssertEqual(r.frame.minY, 84)
    }

    func testStaysOnASecondScreenWithNegativeOrigin() {
        let second = CGRect(x: -1200, y: -100, width: 1200, height: 900)
        let anchor = CGRect(x: -80, y: 400, width: 70, height: 30)
        let r = PanelPlacement.place(anchor: anchor, size: size, screen: second, order: [.right, .left])
        XCTAssertTrue(second.contains(r.frame))
        XCTAssertFalse(r.frame.intersects(anchor))
    }

    func testNoConnectorWhenNothingFits() {
        let anchor = screen.insetBy(dx: 10, dy: 10)
        let r = PanelPlacement.place(anchor: anchor, size: size, screen: screen, order: PanelPlacement.Side.allCases)
        XCTAssertNil(r.connector)
        XCTAssertTrue(screen.contains(r.frame))
    }

    func testDraggedPanelGetsALineFromItsNewSide() {
        let anchor = CGRect(x: 100, y: 100, width: 100, height: 40)
        let right = CGRect(x: 300, y: 80, width: 200, height: 200)
        XCTAssertEqual(PanelPlacement.connector(anchor: anchor, panel: right)?.from.x, 200)
        XCTAssertNil(PanelPlacement.connector(anchor: anchor, panel: anchor.offsetBy(dx: 10, dy: 10)))
    }

    func testAXConversionFlipsAroundThePrimaryDisplay() {
        let r = PanelPlacement.appKitRect(fromAX: CGRect(x: 10, y: 20, width: 30, height: 40), primaryHeight: 800)
        XCTAssertEqual(r, CGRect(x: 10, y: 740, width: 30, height: 40))
    }
}

final class HotKeyPreferenceTests: XCTestCase {
    private let suite = "kore.tests.hotkey"

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testDefaultIsOptionSpace() {
        XCTAssertEqual(HotKeyPreference.standard.display, "⌥Space")
        XCTAssertEqual(HotKeyPreference.load(from: UserDefaults(suiteName: suite)!), .standard)
    }

    func testRoundTrip() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let pref = try XCTUnwrap(HotKeyPreference.from(keyCode: UInt16(kVK_ANSI_K), flags: [.command, .shift], characters: "k"))
        pref.save(to: defaults)
        XCTAssertEqual(HotKeyPreference.load(from: defaults), pref)
        XCTAssertEqual(pref.display, "⇧⌘K")
    }

    func testRejectsShortcutsThatWouldSwallowTyping() {
        XCTAssertNil(HotKeyPreference.from(keyCode: UInt16(kVK_ANSI_K), flags: [], characters: "k"))
        XCTAssertNil(HotKeyPreference.from(keyCode: UInt16(kVK_ANSI_K), flags: [.shift], characters: "K"))
        XCTAssertNil(HotKeyPreference.from(keyCode: UInt16(kVK_Escape), flags: [.command], characters: "\u{1b}"))
    }

    func testCommandAloneIsFlagged() {
        XCTAssertEqual(HotKeyPreference.from(keyCode: 12, flags: [.command], characters: "q")?.isCommandOnly, true)
        XCTAssertEqual(HotKeyPreference.from(keyCode: 49, flags: [.command, .shift], characters: " ")?.isCommandOnly, false)
    }
}
