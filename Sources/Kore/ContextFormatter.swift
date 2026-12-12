import Foundation

/// Builds the text shown to the user before sending, and the text actually sent.
/// Both come from the same lines so the preview matches the payload.
enum ContextFormatter {
    static let maxFieldLength = 4000

    static func truncated(_ text: String) -> String {
        text.count > maxFieldLength ? String(text.prefix(maxFieldLength)) + "…" : text
    }

    private static func clean(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return truncated(text)
    }

    /// Short name for the overlay label: "App / element".
    static func label(_ s: ElementSnapshot) -> String {
        let name = clean(s.title) ?? clean(s.value).map { String($0.prefix(40)) } ?? friendlyRole(s.role)
        return "\(s.appName) / \(name)"
    }

    static func friendlyRole(_ role: String?) -> String {
        guard let role, !role.isEmpty else { return "element" }
        return role.hasPrefix("AX") ? String(role.dropFirst(2)) : role
    }

    /// Labeled lines describing everything that will be sent. Secure elements yield nothing.
    static func sentLines(_ s: ElementSnapshot, hasImage: Bool) -> [String] {
        guard !s.isSecure else { return [] }
        var lines = ["App: \(s.appName)", "Element: \(friendlyRole(s.role))"]
        if let title = clean(s.title) { lines.append("Name: \(title)") }
        if let value = clean(s.value) { lines.append("Value: \(value)") }
        if let selected = clean(s.selectedText) { lines.append("Selected text: \(selected)") }
        if hasImage { lines.append("Image: screenshot of the element") }
        return lines
    }

    /// The text block sent to Claude: context lines followed by the question.
    static func promptText(_ s: ElementSnapshot, question: String) -> String {
        let context = sentLines(s, hasImage: false).joined(separator: "\n")
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        return context.isEmpty ? q : "Context from the screen:\n\(context)\n\nQuestion: \(q)"
    }
}
