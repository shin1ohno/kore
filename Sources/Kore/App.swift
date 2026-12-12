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
    private var active: ConversationController?
    private var pinned: [ConversationController] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        hotKey = HotKey { [weak self] in Task { @MainActor in self?.beginPointing() } }
        if hotKey == nil { statusItem?.button?.title = "Kore (!)" }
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
        if active?.isPinned == false { active?.setHidden(true) }
        let overlay = PointerOverlay()
        overlay.onConfirm = { [weak self] snap in self?.overlay = nil; self?.confirmed(snap) }
        overlay.onCancel = { [weak self] in
            self?.overlay = nil
            self?.active?.setHidden(false)
        }
        self.overlay = overlay
        overlay.show()
    }

    /// A pinned answer stays; anything else from the last element goes.
    private func retireActive() {
        pinned.filter { !$0.isPinned }.forEach { $0.close() }
        pinned.removeAll { !$0.isPinned }
        guard let active else { return }
        if active.isPinned {
            active.releaseHighlight()
            pinned.append(active)
        } else {
            active.close()
        }
        self.active = nil
    }

    private func confirmed(_ snap: ElementSnapshot) {
        var snap = snap
        var rect = snap.frame
        // Too small to capture by itself; a padded capture could take in a password field nearby.
        if rect.width < 8 || rect.height < 8 {
            snap.maskedFrames = nil
            rect = CGRect(x: rect.midX - 12, y: rect.midY - 12, width: 24, height: 24)
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let anchor = PanelPlacement.appKitRect(fromAX: rect, primaryHeight: primaryHeight)
        Task { @MainActor in
            var png: Data?
            if let masked = snap.maskedFrames {
                if Capture.hasPermission() { png = try? await Capture.png(of: rect, masking: masked) }
                else { Capture.requestPermission() }
            }
            // The user started pointing again while the capture ran.
            guard overlay == nil else { return }
            retireActive()
            let conversation = ConversationController(snapshot: snap, png: png, anchor: anchor)
            active = conversation
            conversation.showInput()
        }
    }
}
