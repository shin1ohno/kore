import Foundation

enum ClaudeError: LocalizedError {
    case noAPIKey
    case http(Int, String)
    case api(String)

    var errorDescription: String? {
        switch self {
        case .noAPIKey: return "API キーがありません。"
        case .http(let code, let msg): return "HTTP \(code): \(msg)"
        case .api(let msg): return msg
        }
    }
}

/// Turns stream events into what the panel shows: the text, the search in progress, and at the
/// end the pages the answer cites, which the API requires to be shown.
struct ClaudeAnswer {
    private var query: String?
    private var queries: [String] = []
    private var sources: [(title: String, url: String)] = []
    private var hasText = false
    private var needsBreak = false

    mutating func chunks(for event: StreamEvent) throws -> [AnswerChunk] {
        switch event {
        case .text(let text):
            let prefix = needsBreak ? "\n\n" : ""
            needsBreak = false
            hasText = true
            return [.append(prefix + text)]
        case .searchStarted:
            query = ""
            needsBreak = hasText
            return [.activity("Web を検索しています…")]
        case .toolInput(let piece):
            query? += piece
        case .blockStop:
            guard let json = query else { break }
            query = nil
            let input = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
            guard let words = input?["query"] as? String else { break }
            queries.append(words)
            return [.activity("Web を検索しています: \(words)")]
        case .source(let title, let url):
            if url.hasPrefix("https://") || url.hasPrefix("http://"), !sources.contains(where: { $0.url == url }) {
                sources.append((title, url))
            }
        case .searchFailed(let code):
            return [.notice("Web 検索に失敗しました（\(code)）。")]
        case .stop(let reason):
            if reason == "refusal" { return [.refused] }
            if reason == "max_tokens" { return [.notice("回答が長さの上限で切れました。")] }
            if reason == "pause_turn" { return [.notice("検索が長くなり、途中で区切られました。")] }
        case .error(_, let message):
            throw ClaudeError.api(message)
        }
        return []
    }

    /// The cited pages under the answer, and what was searched for, since that left the Mac.
    func ending() -> [AnswerChunk] {
        var chunks: [AnswerChunk] = []
        if !sources.isEmpty {
            chunks.append(.append("\n\n出典\n" + sources.map(Self.link).joined(separator: "\n")))
        }
        if !queries.isEmpty { chunks.append(.notice("Web で検索した語: " + queries.joined(separator: "、"))) }
        return chunks
    }

    /// A page's title and address are outside text: keep them from breaking out of the link.
    private static func link(_ source: (title: String, url: String)) -> String {
        let title = source.title.filter { !"[]\n".contains($0) }
        let url = source.url.replacingOccurrences(of: "(", with: "%28")
            .replacingOccurrences(of: ")", with: "%29")
            .replacingOccurrences(of: " ", with: "%20")
        return "[\(title)](\(url))"
    }
}

/// Streams a Messages API answer.
struct ClaudeClient {
    var session: URLSession = .shared

    func stream(body: Data, apiKey: String) -> AsyncThrowingStream<AnswerChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: RequestBuilder.urlRequest(body: body, apiKey: apiKey))
                    if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                        var raw = ""
                        for try await line in bytes.lines { raw += line + "\n" }
                        throw ClaudeError.http(http.statusCode, SSEParser.errorMessage(fromBody: raw) ?? String(raw.prefix(300)))
                    }
                    var answer = ClaudeAnswer()
                    for try await line in bytes.lines {
                        guard let event = SSEParser.parse(line: line) else { continue }
                        for chunk in try answer.chunks(for: event) { continuation.yield(chunk) }
                    }
                    answer.ending().forEach { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
