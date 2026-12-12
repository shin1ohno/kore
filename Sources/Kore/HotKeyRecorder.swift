import AppKit
import Carbon.HIToolbox

private final class RecorderView: NSView {
    var onKey: (NSEvent) -> Void = { _ in }
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }
    override func keyDown(with event: NSEvent) { onKey(event) }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onKey(event)
        return true
    }
}

/// A small window that takes the next key press as the new shortcut.
@MainActor
final class HotKeyRecorder: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let note = NSTextField(wrappingLabelWithString: "")
    /// Registers and saves the shortcut; false when it cannot be registered.
    private let apply: (HotKeyPreference) -> Bool
    private let closed: () -> Void

    init(apply: @escaping (HotKeyPreference) -> Bool, closed: @escaping () -> Void) {
        self.apply = apply
        self.closed = closed
    }

    func show(current: HotKeyPreference) {
        let view = RecorderView(frame: CGRect(x: 0, y: 0, width: 340, height: 120))
        view.onKey = { [weak self] in self?.pressed($0) }
        note.stringValue = "新しいキーを押してください。⌘ ⌥ ⌃ のどれかを含めます。esc でやめます。\n今のキー: \(current.display)"
        note.frame = view.bounds.insetBy(dx: 20, dy: 20)
        // A selectable label would take the key presses once clicked.
        note.isSelectable = false
        view.addSubview(note)
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = "ホットキーを変える"
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.delegate = self
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
    }

    func focus() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func pressed(_ event: NSEvent) {
        let closes = event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "w"
        if Int(event.keyCode) == kVK_Escape || closes {
            window?.close()
            return
        }
        guard let preference = HotKeyPreference.from(keyCode: event.keyCode, flags: event.modifierFlags,
                                                     characters: event.charactersIgnoringModifiers) else {
            note.stringValue = "⌘ ⌥ ⌃ のどれかと一緒に押してください。"
            return
        }
        if preference.isCommandOnly {
            note.stringValue = "\(preference.display) はアプリの操作とぶつかります。⌥ か ⌃ か ⇧ も一緒に押してください。"
        } else if apply(preference) {
            window?.close()
        } else {
            note.stringValue = "\(preference.display) は登録できませんでした。別の組み合わせを押してください。"
        }
    }

    /// The old shortcut is released while recording, so give up as soon as the user looks away.
    func windowDidResignKey(_ notification: Notification) {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        closed()
    }
}
