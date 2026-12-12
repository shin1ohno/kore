import XCTest
@testable import Kore

final class RequestBuilderTests: XCTestCase {
    private func json(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testBodyShapeWithImage() throws {
        let obj = try json(RequestBuilder.body(model: "claude-sonnet-5-5", turns: [ChatTurn(role: .user, text: "hi")], pngBase64: "QUJD"))
        XCTAssertEqual(obj["model"] as? String, "claude-sonnet-5-5")
        XCTAssertEqual(obj["stream"] as? Bool, true)
        XCTAssertEqual(obj["max_tokens"] as? Int, 8192)
        XCTAssertEqual((obj["output_config"] as? [String: Any])?["effort"] as? String, "low")
        XCTAssertEqual(obj["fallbacks"] as? String, "default")
        for banned in ["temperature", "top_p", "top_k", "thinking"] { XCTAssertNil(obj[banned], banned) }
        let messages = try XCTUnwrap(obj["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0]["role"] as? String, "user")
        let content = try XCTUnwrap(messages[0]["content"] as? [[String: Any]])
        XCTAssertEqual(content.count, 2)
        XCTAssertEqual(content[0]["type"] as? String, "image")
        let source = try XCTUnwrap(content[0]["source"] as? [String: Any])
        XCTAssertEqual(source["type"] as? String, "base64")
        XCTAssertEqual(source["media_type"] as? String, "image/png")
        XCTAssertEqual(source["data"] as? String, "QUJD")
        XCTAssertEqual(content[1]["type"] as? String, "text")
        XCTAssertEqual(content[1]["text"] as? String, "hi")
    }

    func testBodyWithoutImageHasOnlyText() throws {
        let obj = try json(RequestBuilder.body(model: "claude-opus-5-5", turns: [ChatTurn(role: .user, text: "hi")], pngBase64: nil))
        let content = try XCTUnwrap((obj["messages"] as? [[String: Any]])?[0]["content"] as? [[String: Any]])
        XCTAssertEqual(content.map { $0["type"] as? String }, ["text"])
    }

    func testFollowUpKeepsImageOnFirstUserTurnOnly() throws {
        let turns = [ChatTurn(role: .user, text: "q1"), ChatTurn(role: .assistant, text: "a1"),
                     ChatTurn(role: .user, text: "q2")]
        let obj = try json(RequestBuilder.body(model: "claude-sonnet-5-5", turns: turns, pngBase64: "QUJD"))
        let messages = try XCTUnwrap(obj["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.map { $0["role"] as? String }, ["user", "assistant", "user"])
        let types = messages.map { ($0["content"] as? [[String: Any]] ?? []).compactMap { $0["type"] as? String } }
        XCTAssertEqual(types, [["image", "text"], ["text"], ["text"]])
    }

    func testHeaders() {
        let req = RequestBuilder.urlRequest(body: Data(), apiKey: "k")
        XCTAssertEqual(req.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.value(forHTTPHeaderField: "x-api-key"), "k")
        XCTAssertEqual(req.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
        XCTAssertEqual(req.value(forHTTPHeaderField: "anthropic-beta"), "server-side-fallback-2026-07-01")
    }

    func testModelChoiceIds() {
        XCTAssertEqual(ModelChoice.sonnet.rawValue, "claude-sonnet-5-5")
        XCTAssertEqual(ModelChoice.opus.rawValue, "claude-opus-5-5")
    }
}
