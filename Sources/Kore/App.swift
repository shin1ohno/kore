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
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?
    private var overlay: PointerOverlay?
    private var active: ConversationController?
    private var pinned: [ConversationController] = []
    private lazy var onboarding = Onboarding()
    private var recorder: HotKeyRecorder?

    func applicationWillTerminate(_ notification: Notification) {
        ClaudeCodeSession.terminateAll()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildEditMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        statusItem = item
        hotKey = makeHotKey(HotKeyPreference.load())
        updateTitle()
        if !PermissionState.current().allGranted { onboarding.show() }
    }

    /// Without an Edit menu, ⌘C and ⌘V do nothing in an accessory app's text fields.
    private func buildEditMenu() {
        let edit = NSMenu(title: "編集")
        edit.addItem(withTitle: "取り消す", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "カット", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "コピー", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "ペースト", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "すべてを選択", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        let main = NSMenu()
        main.addItem(item)
        NSApp.mainMenu = main
    }

    private func makeHotKey(_ preference: HotKeyPreference) -> HotKey? {
        HotKey(keyCode: preference.keyCode, modifiers: preference.modifiers) { [weak self] in
            Task { @MainActor in self?.beginPointing() }
        }
    }

    private func updateTitle() {
        statusItem?.button?.title = hotKey == nil ? "Kore (!)" : "Kore"
    }

    /// Rebuilt each time it opens, so the model and shortcut shown are current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        @discardableResult func add(_ title: String, _ action: Selector?) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = action != nil
            return item
        }
        add("指して聞く　\(HotKeyPreference.load().display)", #selector(menuAsk))
        menu.addItem(.separator())
        add("モデル", nil)
        for choice in ModelChoice.available {
            let item = add(choice.name, #selector(pickModel(_:)))
            if #available(macOS 14.4, *) { item.subtitle = choice.destination } else { item.title = choice.title }
            item.representedObject = choice.rawValue
            item.state = choice == ModelChoice.current ? .on : .off
        }
        menu.addItem(.separator())
        add("ホットキーを変える…", #selector(changeHotKey))
        add("API キー…", #selector(setAPIKey))
        add("許可を確認", #selector(checkPermissions))
        menu.addItem(.separator())
        add("Kore を終了", #selector(quit))
    }

    @objc private func menuAsk() { beginPointing() }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func pickModel(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let m = ModelChoice(rawValue: raw) else { return }
        ModelChoice.current = m
    }

    @objc private func setAPIKey() { _ = APIKeyPrompt.run() }

    @objc private func checkPermissions() { onboarding.show() }

    @objc private func changeHotKey() {
        if let recorder {
            recorder.focus()
            return
        }
        // Released while recording, so the current keys can be pressed again.
        hotKey = nil
        let recorder = HotKeyRecorder(
            apply: { [weak self] preference in
                guard let self, let new = self.makeHotKey(preference) else { return false }
                self.hotKey = new
                preference.save()
                return true
            },
            closed: { [weak self] in
                guard let self else { return }
                if self.hotKey == nil { self.hotKey = self.makeHotKey(HotKeyPreference.load()) }
                self.recorder = nil
                self.updateTitle()
            })
        self.recorder = recorder
        recorder.show(current: HotKeyPreference.load())
    }

    private func beginPointing() {
        guard overlay == nil else { return }
        guard ElementProbe.isTrusted(prompt: false) else {
            onboarding.show()
            return
        }
        if active?.isPinned == false { active?.setHidden(true) }
        let overlay = PointerOverlay()
        overlay.onConfirm = { [weak self] snap, readWindow in self?.overlay = nil; self?.confirmed(snap, readWindow: readWindow) }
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

    private func confirmed(_ snap: ElementSnapshot, readWindow: ScreenTextReader?) {
        let bundleID = NSRunningApplication(processIdentifier: snap.pid)?.bundleIdentifier
        let readWindow = ScreenText.mayRead(bundleID: bundleID) ? readWindow : nil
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
            let conversation = ConversationController(snapshot: snap, png: png, anchor: anchor,
                                                      readWindow: readWindow)
            active = conversation
            conversation.showInput()
        }
    }
}
