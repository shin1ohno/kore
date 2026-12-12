import XCTest
@testable import Kore

final class ConversationTests: XCTestCase {
    private let snap = ElementSnapshot(appName: "Safari", role: "AXRow", title: "Login",
                                       frame: CGRect(x: 0, y: 0, width: 10, height: 10))

    private func answered(_ conversation: inout Conversation, _ question: String, _ answer: String) {
        let id = conversation.ask(question, model: .sonnet)!
        conversation.apply(.append(answer), to: id)
        conversation.finish(id)
    }

    func testFirstQuestionCarriesTheScreenContext() {
        var c = Conversation(snapshot: snap, png: nil)
        answered(&c, "q1", "a1")
        c.ask("q2", model: .sonnet)
        let turns = c.turns()
        XCTAssertEqual(turns.map(\.role), [.user, .assistant, .user])
        XCTAssertTrue(turns[0].text.contains("App: Safari"))
        XCTAssertTrue(turns[0].text.hasSuffix("Question: q1"))
        XCTAssertEqual(turns[2].text, "q2")
    }

    func testRefusedAndFailedAnswersAreNotReplayed() {
        var c = Conversation(snapshot: snap, png: nil)
        let refused = c.ask("refused", model: .sonnet)!
        c.apply(.append("partial"), to: refused)
        c.apply(.refused, to: refused)
        c.finish(refused)
        let failed = c.ask("failed", model: .applePCC)!
        c.fail(failed, Failure(title: "t", message: "m", detail: "boom", actions: []))
        c.ask("q", model: .sonnet)
        let turns = c.turns()
        XCTAssertEqual(turns.count, 1)
        XCTAssertTrue(turns[0].text.hasSuffix("Question: q"))
        XCTAssertEqual(c.exchanges[0].state, .refused)
    }

    func testRetryReplacesTheLastAnswer() {
        var c = Conversation(snapshot: snap, png: nil)
        answered(&c, "q1", "a1")
        c.retry(with: .opus)
        XCTAssertEqual(c.exchanges.count, 1)
        XCTAssertEqual(c.exchanges[0].model, .opus)
        XCTAssertEqual(c.exchanges[0].answer, "")
        XCTAssertEqual(c.turns().count, 1)
    }

    func testCancelledStreamCannotTouchTheRetry() {
        var c = Conversation(snapshot: snap, png: nil)
        let old = c.ask("q1", model: .sonnet)!
        c.stop(old)
        let new = c.retry(with: .opus)!
        c.apply(.append("late text"), to: old)
        c.finish(old)
        XCTAssertEqual(c.exchanges.map(\.id), [new])
        XCTAssertEqual(c.exchanges[0].answer, "")
        XCTAssertEqual(c.exchanges[0].state, .streaming)
    }

    func testBlankAnswerIsNotReplayed() {
        var c = Conversation(snapshot: snap, png: nil)
        answered(&c, "q1", " \n")
        c.ask("q2", model: .sonnet)
        XCTAssertEqual(c.turns().map(\.role), [.user])
    }

    func testNoSecondQuestionWhileStreaming() {
        var c = Conversation(snapshot: snap, png: nil)
        c.ask("q1", model: .sonnet)
        c.ask("q2", model: .sonnet)
        XCTAssertEqual(c.exchanges.map(\.question), ["q1"])
    }

    func testSecureSnapshotKeepsNoImage() {
        let secure = ElementSnapshot(appName: "App", role: "AXSecureTextField", frame: .zero)
        XCTAssertNil(Conversation(snapshot: secure, png: Data([1])).png)
    }

    func testFlattenedKeepsOrder() {
        let text = Conversation.flattened([ChatTurn(role: .user, text: "q1"), ChatTurn(role: .assistant, text: "a1"),
                                           ChatTurn(role: .user, text: "q2")])
        XCTAssertTrue(text.contains("User: q1\n\nAssistant: a1"))
        XCTAssertTrue(text.hasSuffix("q2"))
    }

    func testMaskRectsAreInBitmapCoordinates() {
        let region = CGRect(x: 100, y: 100, width: 200, height: 100)
        let rects = Capture.maskRects([CGRect(x: 110, y: 110, width: 20, height: 10),
                                       CGRect(x: 900, y: 900, width: 5, height: 5)],
                                      region: region, width: 400, height: 200)
        XCTAssertEqual(rects, [CGRect(x: 16, y: 156, width: 48, height: 28)])
    }

    func testPreviewSaysWhenNoImageCanBeSent() {
        var unverifiable = snap
        unverifiable.maskedFrames = nil
        XCTAssertTrue(ContextFormatter.previewRows(unverifiable, hasImage: false).contains { $0.text.hasPrefix("送りません") })
    }

    func testPreviewRowsCoverEverySentLine() {
        let full = ElementSnapshot(appName: "A", role: "AXRow", title: "t", value: "v", selectedText: "s", frame: .zero)
        let rows = ContextFormatter.previewRows(full, hasImage: true)
        XCTAssertEqual(rows.count, ContextFormatter.sentLines(full, hasImage: true).count)
        for field in ContextFormatter.fields(full) where field.key != .element {
            XCTAssertTrue(rows.contains { $0.text == field.text })
        }
    }
}
