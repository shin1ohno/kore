import XCTest
@testable import Kore

final class ClaudeAnswerTests: XCTestCase {
    /// Lines shaped as the Messages API streams a search (web search tool and citations docs).
    private let lines = [
        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"調べます。"}}"#,
        #"data: {"type":"content_block_start","index":1,"content_block":{"type":"server_tool_use","id":"srvtoolu_1","name":"web_search"}}"#,
        #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"query\": \"sw"}}"#,
        #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"ift 6\"}"}}"#,
        #"data: {"type":"content_block_stop","index":1}"#,
        #"data: {"type":"content_block_start","index":2,"content_block":{"type":"web_search_tool_result","tool_use_id":"srvtoolu_1","content":[{"type":"web_search_result","url":"https://swift.org/a","title":"A"}]}}"#,
        #"data: {"type":"content_block_delta","index":3,"delta":{"type":"citations_delta","citation":{"type":"web_search_result_location","url":"https://swift.org/a_(1)","title":"Swift [news]","cited_text":"x","encrypted_index":"e"}}}"#,
        #"data: {"type":"content_block_delta","index":3,"delta":{"type":"text_delta","text":"出ています。"}}"#,
        #"data: {"type":"content_block_delta","index":3,"delta":{"type":"citations_delta","citation":{"type":"web_search_result_location","url":"https://swift.org/a_(1)","title":"Swift [news]","cited_text":"y","encrypted_index":"f"}}}"#,
        #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#,
    ]

    private func chunks(_ lines: [String]) throws -> [AnswerChunk] {
        var answer = ClaudeAnswer()
        var all: [AnswerChunk] = []
        for line in lines {
            if let event = SSEParser.parse(line: line) { all += try answer.chunks(for: event) }
        }
        return all + answer.ending()
    }

    func testASearchShowsItsQueryAndTheAnswerListsEachSourceOnce() throws {
        XCTAssertEqual(try chunks(lines), [
            .append("調べます。"),
            .activity("Web を検索しています…"),
            .activity("Web を検索しています: swift 6"),
            .append("\n\n出ています。"),
            .append("\n\n出典\n[Swift news](https://swift.org/a_%281%29)"),
            .notice("Web で検索した語: swift 6"),
        ])
    }

    func testAFailedSearchIsSaid() throws {
        let failed = #"data: {"type":"content_block_start","index":2,"content_block":{"type":"web_search_tool_result","tool_use_id":"s","content":{"type":"web_search_tool_result_error","error_code":"unavailable"}}}"#
        XCTAssertEqual(try chunks([failed]), [.notice("Web 検索に失敗しました（unavailable）。")])
    }

    func testTheRequestOffersWebSearch() throws {
        let body = try RequestBuilder.body(model: "m", turns: [ChatTurn(role: .user, text: "q")], pngBase64: nil)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let tool = try XCTUnwrap((json["tools"] as? [[String: Any]])?.first)
        XCTAssertEqual(tool["type"] as? String, "web_search_20260318")
        XCTAssertEqual(tool["allowed_callers"] as? [String], ["direct"])
    }
}
