import XCTest
@testable import Kore

final class WebSearchTests: XCTestCase {
    func testOnlyTheQueryIsSent() throws {
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: WebSearch.body(query: "kore app")) as? [String: Any])

        XCTAssertEqual(body["model"] as? String, "claude-haiku-5-5")
        XCTAssertNil(body["fallbacks"])
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0]["content"] as? String, "<query>kore app</query>")
    }

    func testTheStreamBecomesASummaryWithItsPages() {
        var result = SearchResult()
        let events: [StreamEvent] = [.searchStarted, .toolInput("{}"), .blockStop, .text("A. "), .text("B."),
                                     .source(title: "One", url: "https://a.example"),
                                     .source(title: "Again", url: "https://a.example"),
                                     .source(title: "Plain", url: "http://b.example"), .stop(reason: "end_turn")]
        events.forEach { WebSearch.collect($0, into: &result) }

        XCTAssertEqual(result, SearchResult(summary: "A. B.", sources: [WebSource(title: "One", url: "https://a.example")]))
    }
}
