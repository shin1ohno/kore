import AppKit

@MainActor
enum APIKeyPrompt {
    /// Returns true when a key was saved.
    static func run() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Anthropic の API キー"
        alert.informativeText = "macOS のキーチェーンに保存します。api.anthropic.com にだけ送ります。"
        let field = NSSecureTextField(frame: CGRect(x: 0, y: 0, width: 300, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "キャンセル")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return false }
        return Keychain.save(field.stringValue)
    }
}
