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

    /// The element's own name, for panel headers and the pointer chip.
    static func shortName(_ s: ElementSnapshot) -> String {
        clean(s.title) ?? clean(s.value).map { String($0.prefix(40)) } ?? roleName(s.role)
    }

    static func friendlyRole(_ role: String?) -> String {
        guard let role, !role.isEmpty else { return "element" }
        return role.hasPrefix("AX") ? String(role.dropFirst(2)) : role
    }

    enum Key: CaseIterable {
        case app, element, name, value, selection

        /// Label in the text that is sent.
        var sent: String {
            switch self {
            case .app: return "App"
            case .element: return "Element"
            case .name: return "Name"
            case .value: return "Value"
            case .selection: return "Selected text"
            }
        }

        /// Label in the preview shown to the user.
        var shown: String {
            switch self {
            case .app: return "アプリ"
            case .element: return "要素"
            case .name: return "名前"
            case .value: return "文字"
            case .selection: return "選択中"
            }
        }
    }

    struct Field: Equatable {
        var key: Key
        var text: String
    }

    /// Everything about the element that will be sent. Secure elements yield nothing.
    /// The preview and the request are both built from this list.
    static func fields(_ s: ElementSnapshot) -> [Field] {
        guard !s.isSecure else { return [] }
        var fields = [Field(key: .app, text: s.appName), Field(key: .element, text: friendlyRole(s.role))]
        if let title = clean(s.title) { fields.append(Field(key: .name, text: title)) }
        if let value = clean(s.value) { fields.append(Field(key: .value, text: value)) }
        if let selected = clean(s.selectedText) { fields.append(Field(key: .selection, text: selected)) }
        return fields
    }

    static func sentLines(_ s: ElementSnapshot, hasImage: Bool) -> [String] {
        guard !s.isSecure else { return [] }
        var lines = fields(s).map { "\($0.key.sent): \($0.text)" }
        if hasImage { lines.append("Image: screenshot of the element") }
        return lines
    }

    struct Row: Equatable {
        var label: String
        var text: String
    }

    static func previewRows(_ s: ElementSnapshot, hasImage: Bool) -> [Row] {
        guard !s.isSecure else { return [] }
        var rows = fields(s).map { field in
            Row(label: field.key.shown, text: field.key == .element ? roleName(s.role) : field.text)
        }
        if hasImage {
            let masked = s.maskedFrames?.isEmpty == false ? "（パスワード欄は塗りつぶし）" : ""
            rows.append(Row(label: "画像", text: "指した部分の切り抜き 1 枚" + masked))
        } else if s.maskedFrames == nil {
            rows.append(Row(label: "画像", text: "送りません（パスワード欄が写らないと確認できないため）"))
        }
        return rows
    }

    /// Role name shown to the user.
    static func roleName(_ role: String?) -> String {
        switch role {
        case "AXButton": return "ボタン"
        case "AXRow": return "行"
        case "AXCell": return "セル"
        case "AXTable": return "表"
        case "AXStaticText": return "テキスト"
        case "AXTextField": return "入力欄"
        case "AXTextArea": return "テキスト欄"
        case "AXLink": return "リンク"
        case "AXImage": return "画像"
        case "AXGroup": return "まとまり"
        case "AXWindow": return "ウィンドウ"
        case "AXMenuItem": return "メニュー項目"
        case "AXCheckBox": return "チェックボックス"
        case nil, "": return "要素"
        default: return friendlyRole(role)
        }
    }

    /// The text block sent with the first question: context lines followed by the question.
    static func promptText(_ s: ElementSnapshot, question: String) -> String {
        let context = sentLines(s, hasImage: false).joined(separator: "\n")
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        return context.isEmpty ? q : "Context from the screen:\n\(context)\n\nQuestion: \(q)"
    }
}
