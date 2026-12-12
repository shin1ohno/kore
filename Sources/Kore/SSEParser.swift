import Foundation

enum StreamEvent: Equatable {
    case text(String)
    /// A web search began; its query arrives as `toolInput` pieces until `blockStop`.
    case searchStarted
    case toolInput(String)
    case blockStop
    case source(title: String, url: String)
    case searchFailed(code: String)
    case stop(reason: String?)
    case error(type: String, message: String)
}

/// Parses Anthropic Messages SSE. Each `data:` line carries one complete JSON object,
/// so events are dispatched per data line; `event:` and blank lines are ignored
/// (URLSession's `lines` may drop blank lines).
enum SSEParser {
    static func parse(line: String) -> StreamEvent? {
        guard line.hasPrefix("data:") else { return nil }
        var payload = line.dropFirst(5)
        if payload.first == " " { payload = payload.dropFirst() }
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return nil }
        switch type {
        case "content_block_start":
            let block = obj["content_block"] as? [String: Any]
            switch block?["type"] as? String {
            case "server_tool_use" where block?["name"] as? String == "web_search": return .searchStarted
            case "web_search_tool_result":
                // Results are a list; a failed search is a single error object instead.
                let error = block?["content"] as? [String: Any]
                return (error?["error_code"] as? String).map { .searchFailed(code: $0) }
            default: return nil
            }
        case "content_block_delta":
            let delta = obj["delta"] as? [String: Any]
            switch delta?["type"] as? String {
            case "text_delta": return (delta?["text"] as? String).map { .text($0) }
            case "input_json_delta": return (delta?["partial_json"] as? String).map { .toolInput($0) }
            case "citations_delta":
                let citation = delta?["citation"] as? [String: Any]
                guard let url = citation?["url"] as? String else { return nil }
                return .source(title: citation?["title"] as? String ?? url, url: url)
            default: return nil
            }
        case "content_block_stop":
            return .blockStop
        case "message_delta":
            let delta = obj["delta"] as? [String: Any]
            if let reason = delta?["stop_reason"] as? String { return .stop(reason: reason) }
            return nil
        case "error":
            let err = obj["error"] as? [String: Any]
            return .error(type: err?["type"] as? String ?? "error",
                          message: err?["message"] as? String ?? "unknown error")
        default:
            return nil
        }
    }

    /// Extracts `error.message` from a non-streaming error response body.
    static func errorMessage(fromBody body: String) -> String? {
        guard let data = body.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let err = obj["error"] as? [String: Any] else { return nil }
        return err["message"] as? String
    }
}
