import Foundation

/// Builds the JSON body for POST /v1/messages (streaming, one user turn: image then text).
enum RequestBuilder {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let apiVersion = "2023-06-01"
    static let systemPrompt = """
        You are Kore, a concise assistant. The user pointed at one element on their screen and asks about it. \
        You receive a screenshot of that element and some accessibility text. Answer directly and briefly.
        """

    static func body(model: String, text: String, pngBase64: String?, maxTokens: Int = 2048) throws -> Data {
        var content: [[String: Any]] = []
        if let pngBase64 {
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": "image/png", "data": pngBase64],
            ])
        }
        content.append(["type": "text", "text": text])
        let body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "stream": true,
            "system": systemPrompt,
            "messages": [["role": "user", "content": content]],
        ]
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    static func urlRequest(body: Data, apiKey: String) -> URLRequest {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        return req
    }
}
