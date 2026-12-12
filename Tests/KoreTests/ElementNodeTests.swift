import XCTest
@testable import Kore

private final class FakeNode: ElementNode {
    let role: String?
    let subrole: String?
    let frame: CGRect?
    private(set) weak var up: FakeNode?
    var children: [FakeNode] = []
    private(set) var textReads = 0

    init(_ role: String?, subrole: String? = nil, frame: CGRect = CGRect(x: 0, y: 0, width: 100, height: 100),
         children: [FakeNode] = []) {
        self.role = role
        self.subrole = subrole
        self.frame = frame
        self.children = children
        children.forEach { $0.up = self }
    }

    var parent: FakeNode? { up }
    var title: String? { textReads += 1; return "title" }
    var value: String? { textReads += 1; return "hunter2" }
    var selectedText: String? { textReads += 1; return nil }
}

final class ElementNodeTests: XCTestCase {
    func testPasswordFieldTextIsNeverRead() {
        for node in [FakeNode("AXSecureTextField"), FakeNode("AXTextField", subrole: "AXSecureTextField")] {
            XCTAssertEqual(ElementReader.describe(node, appName: "App", pid: 1), .secure(node.frame!))
            XCTAssertEqual(node.textReads, 0)
        }
    }

    func testOrdinaryElementIsRead() {
        guard case .element(let snap) = ElementReader.describe(FakeNode("AXButton"), appName: "App", pid: 7) else {
            return XCTFail("expected an element")
        }
        XCTAssertEqual(snap.title, "title")
        XCTAssertEqual(snap.pid, 7)
    }

    private func navigator(_ node: FakeNode) -> ElementNavigator<FakeNode> {
        ElementNavigator(node, appName: "App", pid: 1)
    }

    private func role(_ result: ProbeResult?) -> String? {
        if case .element(let snap) = result { return snap.role }
        return nil
    }

    func testNoTextFromAnElementWithoutARole() {
        let node = FakeNode(nil)
        _ = ElementReader.describe(node, appName: "App", pid: 1)
        XCTAssertEqual(node.textReads, 0)
    }

    func testMovingUpToOrDownFromAPasswordFieldReadsNoText() {
        let inner = FakeNode("AXStaticText")
        let field = FakeNode("AXSecureTextField", children: [inner])
        let window = FakeNode("AXWindow", children: [field])
        var fromInner = navigator(inner)
        XCTAssertEqual(fromInner.result, .secure(inner.frame!))
        XCTAssertEqual(fromInner.up(), .secure(field.frame!))
        var fromField = navigator(field)
        XCTAssertNil(fromField.down(containing: CGPoint(x: 5, y: 5)))
        XCTAssertEqual(inner.textReads + field.textReads, 0)
        _ = window
    }

    func testDeepChildOfAPasswordFieldIsSecret() {
        let leaf = FakeNode("AXStaticText")
        let field = FakeNode("AXSecureTextField", children: [FakeNode("AXGroup", children: [leaf])])
        XCTAssertTrue(ElementReader.isSecret(leaf))
        XCTAssertEqual(leaf.textReads, 0)
        _ = field
    }

    func testPasswordFieldsInsideAContainerAreFoundWithoutReadingText() {
        let field = FakeNode("AXSecureTextField", frame: CGRect(x: 10, y: 20, width: 30, height: 10))
        let form = FakeNode("AXGroup", children: [FakeNode("AXGroup", children: [field])])
        XCTAssertEqual(ElementReader.secretFrames(in: form), [field.frame!])
        XCTAssertEqual(field.textReads, 0)
        XCTAssertNil(ElementReader.secretFrames(in: form, limit: 2))
        XCTAssertNil(ElementReader.secretFrames(in: form, deadline: .distantPast))
    }

    func testUpStopsBelowTheApplicationAndDownReturnsTheSameWay() {
        let button = FakeNode("AXButton", frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        let row = FakeNode("AXRow", children: [button])
        let app = FakeNode("AXApplication", children: [row])
        var moving = navigator(button)
        XCTAssertEqual(role(moving.up()), "AXRow")
        XCTAssertNil(moving.up())
        XCTAssertEqual(role(moving.down(containing: CGPoint(x: 90, y: 90))), "AXButton")
        _ = app
    }

    func testDownPicksTheSmallestChildUnderThePointer() {
        let big = FakeNode("AXGroup", frame: CGRect(x: 0, y: 0, width: 80, height: 80))
        let small = FakeNode("AXButton", frame: CGRect(x: 0, y: 0, width: 20, height: 20))
        var moving = navigator(FakeNode("AXWindow", children: [big, small]))
        XCTAssertEqual(role(moving.down(containing: CGPoint(x: 5, y: 5))), "AXButton")
        XCTAssertNil(moving.down(containing: CGPoint(x: 5, y: 5)))
    }
}
