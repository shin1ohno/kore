import XCTest
@testable import Kore

final class ContextFormatterTests: XCTestCase {
    private func snap(role: String = "AXButton", subrole: String? = nil, title: String? = "Save",
                      value: String? = nil, selected: String? = nil) -> ElementSnapshot {
        ElementSnapshot(appName: "Safari", role: role, subrole: subrole, title: title, value: value,
                        selectedText: selected, frame: CGRect(x: 0, y: 0, width: 10, height: 10))
    }

    func testLabelUsesAppAndTitle() {
        XCTAssertEqual(ContextFormatter.label(snap()), "Safari / Save")
    }
    func testLabelFallsBackToRole() {
        XCTAssertEqual(ContextFormatter.label(snap(title: nil)), "Safari / Button")
    }
    func testSentLinesIncludeSelectionAndImage() {
        let lines = ContextFormatter.sentLines(snap(selected: "hello"), hasImage: true)
        XCTAssertTrue(lines.contains("Selected text: hello"))
        XCTAssertTrue(lines.contains("Name: Save"))
        XCTAssertTrue(lines.contains { $0.hasPrefix("Image:") })
    }
    func testSecureElementSendsNothing() {
        let s = snap(role: "AXSecureTextField", value: "hunter2")
        XCTAssertTrue(ContextFormatter.sentLines(s, hasImage: true).isEmpty)
        XCTAssertFalse(ContextFormatter.promptText(s, question: "why?").contains("hunter2"))
    }
    func testPromptContainsQuestionAndContext() {
        let p = ContextFormatter.promptText(snap(value: "42"), question: " what is this? ")
        XCTAssertTrue(p.contains("Value: 42"))
        XCTAssertTrue(p.hasSuffix("Question: what is this?"))
    }
    func testLongValuesAreTruncated() {
        let long = String(repeating: "a", count: 10_000)
        let lines = ContextFormatter.sentLines(snap(value: long), hasImage: false)
        XCTAssertLessThan(lines.first { $0.hasPrefix("Value:") }!.count, 4100)
    }
}
