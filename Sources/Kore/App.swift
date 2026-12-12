import AppKit

@main
struct KoreMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?
    private var overlay: PointerOverlay?
    private let ask = AskPanelController()
    private let client = ClaudeClient()
    private let appleClient = AppleClient()
    private var streamTask: Task<Void, Never>?
    private var current: ElementSnapshot?

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        hotKey = HotKey { [weak self] in Task { @MainActor in self?.beginPointing() } }
        if hotKey == nil { statusItem?.button?.title = "Kore (!)" }
        ask.onSend = { [weak self] q in self?.send(question: q) }
        ask.onCancel = { [weak self] in self?.streamTask?.cancel() }
    }

    private func buildMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "Kore"
        let menu = NSMenu()
        menu.addItem(withTitle: "Point and ask (⌥Space)", action: #selector(menuAsk), keyEquivalent: "")
        let modelItem = NSMenuItem(title: "Model", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for m in ModelChoice.available {
            let mi = NSMenuItem(title: m.title, action: #selector(pickModel(_:)), keyEquivalent: "")
            mi.representedObject = m.rawValue
            mi.state = m == ModelChoice.current ? .on : .off
            sub.addItem(mi)
        }
        modelItem.submenu = sub
        menu.addItem(modelItem)
        menu.addItem(withTitle: "Set API Key…", action: #selector(setAPIKey), keyEquivalent: "")
        menu.addItem(withTitle: "Check Permissions", action: #selector(checkPermissions), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Kore", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.items.forEach { if $0.action != #selector(NSApplication.terminate(_:)) { $0.target = self } }
        sub.items.forEach { $0.target = self }
        item.menu = menu
        statusItem = item
    }

    @objc private func menuAsk() { beginPointing() }

    @objc private func pickModel(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let m = ModelChoice(rawValue: raw) else { return }
        ModelChoice.current = m
        sender.menu?.items.forEach { $0.state = ($0 === sender) ? .on : .off }
    }

    @objc private func setAPIKey() {
        let alert = NSAlert()
        alert.messageText = "Anthropic API key"
        alert.informativeText = "Stored in the macOS Keychain."
        let field = NSSecureTextField(frame: CGRect(x: 0, y: 0, width: 300, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty {
            _ = Keychain.save(field.stringValue)
        }
    }

    @objc private func checkPermissions() {
        _ = ElementProbe.isTrusted(prompt: true)
        if !Capture.hasPermission() { Capture.requestPermission() }
    }

    private func beginPointing() {
        guard overlay == nil else { return }
        guard ElementProbe.isTrusted(prompt: true) else { return }
        let overlay = PointerOverlay()
        overlay.onConfirm = { [weak self] snap in self?.overlay = nil; self?.confirmed(snap) }
        overlay.onCancel = { [weak self] in self?.overlay = nil }
        self.overlay = overlay
        overlay.show()
    }

    private func confirmed(_ snap: ElementSnapshot) {
        current = snap
        let cursor = CGPoint(x: snap.frame.midX, y: snap.frame.midY)
        var rect = snap.frame
        if rect.width < 8 || rect.height < 8 {
            rect = CGRect(x: cursor.x - 240, y: cursor.y - 160, width: 480, height: 320)
        }
        Task { @MainActor in
            var png: Data?
            if Capture.hasPermission() { png = try? await Capture.png(of: rect) }
            else { Capture.requestPermission() }
            pendingPNG = png
            ask.show(snapshot: snap, png: png)
        }
    }

    private var pendingPNG: Data?

    private func send(question: String) {
        guard let snap = current else { return }
        let choice = ModelChoice.current
        let text = ContextFormatter.promptText(snap, question: question)
        let png = snap.isSecure ? nil : pendingPNG
        let model = ask.model
        model.answer = ""
        model.status = ""
        model.isStreaming = true
        streamTask?.cancel()
        switch choice.provider {
        case .claude:
            guard let key = Keychain.apiKey() else {
                model.isStreaming = false
                model.status = ClaudeError.noAPIKey.localizedDescription
                return
            }
            let client = client
            streamTask = Task { @MainActor in
                do {
                    let body = try RequestBuilder.body(model: choice.rawValue, text: text, pngBase64: png?.base64EncodedString())
                    for try await chunk in client.stream(body: body, apiKey: key) { model.answer += chunk }
                } catch is CancellationError {
                } catch {
                    model.status = error.localizedDescription
                }
                model.isStreaming = false
            }
        case .apple:
            let appleClient = appleClient
            streamTask = Task { @MainActor in
                do {
                    for try await chunk in appleClient.stream(choice: choice, text: text, png: png) {
                        switch chunk {
                        case .append(let t): model.answer += t
                        case .replace(let t): model.answer = t
                        case .notice(let n): model.status = n
                        }
                    }
                } catch is CancellationError {
                } catch {
                    model.status = error.localizedDescription
                }
                model.isStreaming = false
            }
        }
    }
}
