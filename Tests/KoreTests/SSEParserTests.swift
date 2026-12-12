import XCTest
@testable import Kore

final class SSEParserTests: XCTestCase {
    private let stream = """
    event: message_start
    data: {"type":"message_start","message":{"id":"msg_1","type":"message"}}

    event: content_block_start
    data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}

    event: ping
    data: {"type": "ping"}

    event: content_block_delta
    data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hel"}}

    event: content_block_delta
    data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"lo \\"世界\\""}}

    event: content_block_stop
    data: {"type":"content_block_stop","index":0}

    event: message_delta
    data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":12}}

    event: message_stop
    data: {"type":"message_stop"}
    """

    func testExtractsTextAndStop() {
        let events = stream.split(separator: "\n", omittingEmptySubsequences: true).compactMap { SSEParser.parse(line: String($0)) }
        XCTAssertEqual(events, [.text("Hel"), .text("lo \"世界\""), .blockStop, .stop(reason: "end_turn")])
    }
    func testIgnoresNonDataAndMalformed() {
        XCTAssertNil(SSEParser.parse(line: "event: ping"))
        XCTAssertNil(SSEParser.parse(line: ""))
        XCTAssertNil(SSEParser.parse(line: "data: {not json"))
        XCTAssertNil(SSEParser.parse(line: "data: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"signature_delta\",\"signature\":\"s\"}}"))
    }
    func testErrorEvent() {
        let line = "data: {\"type\":\"error\",\"error\":{\"type\":\"overloaded_error\",\"message\":\"Overloaded\"}}"
        XCTAssertEqual(SSEParser.parse(line: line), .error(type: "overloaded_error", message: "Overloaded"))
    }
    func testDataWithoutSpaceAfterColon() {
        XCTAssertEqual(SSEParser.parse(line: "data:{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"x\"}}"), .text("x"))
    }
    func testErrorBody() {
        XCTAssertEqual(SSEParser.errorMessage(fromBody: "{\"type\":\"error\",\"error\":{\"type\":\"authentication_error\",\"message\":\"invalid x-api-key\"}}"), "invalid x-api-key")
    }
}
