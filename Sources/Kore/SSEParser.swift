import Foundation

enum StreamEvent: Equatable {
    case text(String)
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
        case "content_block_delta":
            if let delta = obj["delta"] as? [String: Any],
               delta["type"] as? String == "text_delta",
               let text = delta["text"] as? String { return .text(text) }
            return nil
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
