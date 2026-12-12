import XCTest
@testable import Kore

private final class TextNode: ElementNode {
    let role: String?
    let subrole: String?
    private let name: String?
    private let text: String?
    let frame: CGRect? = .zero
    private(set) weak var up: TextNode?
    var children: [TextNode] = []
    private(set) var textReads = 0

    init(_ role: String?, _ title: String? = nil, value: String? = nil, subrole: String? = nil,
         _ children: [TextNode] = []) {
        self.role = role
        self.subrole = subrole
        name = title
        text = value
        self.children = children
        children.forEach { $0.up = self }
    }

    var parent: TextNode? { up }
    var title: String? { textReads += 1; return name }
    var value: String? { textReads += 1; return text }
    var selectedText: String? { nil }
}

final class ScreenTextTests: XCTestCase {
    func testPasswordFieldsAndUnknownElementsAreSkippedWithTheirContents() {
        let inside = TextNode("AXTextArea", value: "hunter2")
        let secure = TextNode("AXSecureTextField", value: "hunter2", [inside])
        let subrole = TextNode("AXTextField", value: "hunter3", subrole: "AXSecureTextField")
        let unknown = TextNode(nil, "secret", [TextNode("AXStaticText", value: "secret child")])
        let window = TextNode("AXWindow", "Plan", [secure, subrole, unknown, TextNode("AXStaticText", value: "ok")])

        XCTAssertEqual(ScreenText.read(window).lines, ["Plan", "ok"])
        XCTAssertEqual(([secure, inside, subrole, unknown] + unknown.children).map(\.textReads).reduce(0, +), 0)
    }

    func testATableRowIsOneLineAndRepeatedValuesStayInEachRow() {
        func row(_ name: String) -> TextNode {
            TextNode("AXRow", nil, [TextNode("AXCell", nil, [TextNode("AXStaticText", value: name)]),
                                    TextNode("AXCell", nil, [TextNode("AXStaticText", value: "保留")])])
        }
        let window = TextNode("AXWindow", nil, [TextNode("AXTable", nil, [row("A"), row("B")])])

        XCTAssertEqual(ScreenText.read(window).lines, ["A | 保留", "B | 保留"])
    }

    func testMultilineValuesAreSplitAndAdjacentRepeatsDropped() {
        let window = TextNode("AXWindow", "Note", [TextNode("AXStaticText", "Note", value: "one\n\n two ")])

        XCTAssertEqual(ScreenText.read(window).lines, ["Note", "one", "two"])
    }

    func testReadingStopsAtTheLimit() {
        let window = TextNode("AXWindow", nil, (1...10).map { TextNode("AXStaticText", value: "\($0)") })

        let read = ScreenText.read(window, limit: 4)
        XCTAssertEqual(read.lines, ["1", "2", "3"])
        XCTAssertTrue(read.cut)
    }

    func testAPasswordFieldInsideARowIsSkipped() {
        let secret = TextNode("AXSecureTextField", value: "hunter2")
        let row = TextNode("AXRow", nil, [TextNode("AXCell", nil, [secret]),
                                          TextNode("AXCell", nil, [TextNode("AXStaticText", value: "ok")])])

        XCTAssertEqual(ScreenText.read(TextNode("AXWindow", nil, [row])).lines, ["ok"])
        XCTAssertEqual(secret.textReads, 0)
    }

    func testKeywordPicksTheLinesAroundIt() {
        let window = ScreenText.Window(lines: (0..<10).map { "line \($0)" })

        XCTAssertEqual(ScreenText.excerpt(window, keyword: "LINE 5"), "line 3\nline 4\nline 5\nline 6\nline 7")
        XCTAssertEqual(ScreenText.excerpt(window, keyword: "absent"),
                       "No line contains \"absent\".\n" + window.lines.joined(separator: "\n"))
        XCTAssertEqual(ScreenText.excerpt(ScreenText.Window(), keyword: ""), "No readable text in this window.")
    }

    func testExcerptSurroundsThePointedLineWithinTheLimit() {
        let window = ScreenText.Window(lines: (100..<200).map { "line \($0)" }, focus: 80)

        XCTAssertEqual(ScreenText.excerpt(window, keyword: "", limit: 26), "line 179\nline 180\nline 181\n(truncated)")
        XCTAssertEqual(ScreenText.excerpt(ScreenText.Window(lines: ["abcdefghij"]), keyword: "", limit: 4),
                       "abcd\n(truncated)")
    }

    func testWindowTextComesFromTheElementsWindowAndMarksTheElement() {
        let pointed = TextNode("AXButton", "Send")
        let window = TextNode("AXWindow", "Mail", [TextNode("AXGroup", nil, [pointed])])
        let application = TextNode("AXApplication", "App", [window, TextNode("AXWindow", "Other")])

        let read = ElementNavigator(pointed, appName: "App", pid: 1).windowText()
        XCTAssertEqual(read, ScreenText.Window(lines: ["Mail", "Send"], focus: 1))
        XCTAssertEqual(ElementNavigator(application, appName: "App", pid: 1).windowText(), ScreenText.Window())
    }

    func testPasswordManagersAreNotRead() {
        XCTAssertFalse(ScreenText.mayRead(bundleID: "com.apple.Passwords"))
        XCTAssertFalse(ScreenText.mayRead(bundleID: nil))
        XCTAssertTrue(ScreenText.mayRead(bundleID: "com.apple.mail"))
    }

    func testTheWindowIsReadOnceAndNotAfterItExpires() async {
        let count = Counter()
        let cache = WindowTextCache { count.add(); return ScreenText.Window(lines: ["a"]) }
        _ = await cache.text()
        _ = await cache.text()
        XCTAssertEqual(count.value, 1)

        let unread = WindowTextCache { ScreenText.Window(lines: ["a"]) }
        await unread.expire()
        let text = await unread.text()
        XCTAssertEqual(text, ScreenText.Window())
    }
}

private final class Counter: @unchecked Sendable {
    private(set) var value = 0
    func add() { value += 1 }
}
