import AppKit
import Carbon.HIToolbox

/// The saved global shortcut.
struct HotKeyPreference: Equatable, Codable {
    var keyCode: UInt32
    /// Carbon modifier mask, as `RegisterEventHotKey` takes it.
    var modifiers: UInt32
    var keyName: String

    static let defaultsKey = "kore.hotkey"
    static let standard = HotKeyPreference(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), keyName: "Space")

    /// A shortcut without ⌘, ⌥ or ⌃ would swallow ordinary typing.
    var isUsable: Bool { modifiers & UInt32(cmdKey | optionKey | controlKey) != 0 && !keyName.isEmpty }

    /// ⌘ with no other modifier: ⌘Q, ⌘C and the like, which a global shortcut would take from every app.
    var isCommandOnly: Bool {
        modifiers & UInt32(cmdKey) != 0 && modifiers & UInt32(optionKey | controlKey | shiftKey) == 0
    }

    var display: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + keyName
    }

    /// Builds a shortcut from a key press; nil when it cannot be used as one.
    /// Pass `NSEvent.charactersIgnoringModifiers`, so ⌥K reads as K.
    static func from(keyCode: UInt16, flags: NSEvent.ModifierFlags, characters: String?) -> HotKeyPreference? {
        var modifiers = 0
        if flags.contains(.control) { modifiers |= controlKey }
        if flags.contains(.option) { modifiers |= optionKey }
        if flags.contains(.shift) { modifiers |= shiftKey }
        if flags.contains(.command) { modifiers |= cmdKey }
        let named = [kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab",
                     kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                     kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
                     kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        let name = named[Int(keyCode)]
            ?? (characters ?? "").trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).uppercased()
        let preference = HotKeyPreference(keyCode: UInt32(keyCode), modifiers: UInt32(modifiers), keyName: name)
        return preference.isUsable && Int(keyCode) != kVK_Escape ? preference : nil
    }

    static func load(from defaults: UserDefaults = .standard) -> HotKeyPreference {
        guard let data = defaults.data(forKey: defaultsKey),
              let saved = try? JSONDecoder().decode(HotKeyPreference.self, from: data), saved.isUsable
        else { return .standard }
        return saved
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}
