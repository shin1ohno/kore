import Foundation

enum ClaudeError: LocalizedError {
    case noAPIKey
    case http(Int, String)
    case api(String)

    var errorDescription: String? {
        switch self {
        case .noAPIKey: return "No API key. Use the menu: Set API Key… (or set ANTHROPIC_API_KEY)."
        case .http(let code, let msg): return "HTTP \(code): \(msg)"
        case .api(let msg): return msg
        }
    }
}

/// Streams a Messages API answer as text chunks.
struct ClaudeClient {
    var session: URLSession = .shared

    func stream(body: Data, apiKey: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: RequestBuilder.urlRequest(body: body, apiKey: apiKey))
                    if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                        var raw = ""
                        for try await line in bytes.lines { raw += line + "\n" }
                        throw ClaudeError.http(http.statusCode, SSEParser.errorMessage(fromBody: raw) ?? String(raw.prefix(300)))
                    }
                    for try await line in bytes.lines {
                        switch SSEParser.parse(line: line) {
                        case .text(let t): continuation.yield(t)
                        case .stop(let reason):
                            if reason == "refusal" { continuation.yield("\n\n[Claude declined this request.]") }
                            if reason == "max_tokens" { continuation.yield("\n\n[Answer truncated at the token limit.]") }
                        case .error(_, let message): throw ClaudeError.api(message)
                        case nil: break
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
