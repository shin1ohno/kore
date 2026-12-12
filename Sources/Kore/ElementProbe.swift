import AppKit
import ApplicationServices

/// Reads the accessibility element under a screen point.
enum ElementProbe {
    private static var manualAXPids = Set<pid_t>()

    static func isTrusted(prompt: Bool) -> Bool {
        let opts = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    /// Topmost normal window owner under `point` (global top-left coords), skipping our own windows.
    /// Probing that app directly keeps our full-screen overlay from hiding the real element.
    static func ownerPID(at point: CGPoint) -> pid_t? {
        let me = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"],
                  CGRect(x: x, y: y, width: width, height: height).contains(point) else { continue }
            return pid
        }
        return nil
    }

    /// Returns nil when nothing is found or the element is excluded (password fields).
    static func snapshot(at point: CGPoint) -> ElementSnapshot? {
        guard let pid = ownerPID(at: point) else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        if !manualAXPids.contains(pid) {
            // Electron / Chromium build their accessibility tree only on request.
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            manualAXPids.insert(pid)
        }
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &found) == .success,
              let el = found else { return nil }

        let role = string(el, kAXRoleAttribute)
        let subrole = string(el, kAXSubroleAttribute)
        if SecureFieldRule.isExcluded(role: role, subrole: subrole) { return nil }

        let title = string(el, kAXTitleAttribute) ?? string(el, kAXDescriptionAttribute)
            ?? string(el, kAXPlaceholderValueAttribute)
        let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "App"
        return ElementSnapshot(
            appName: name, role: role, subrole: subrole, title: title,
            value: string(el, kAXValueAttribute),
            selectedText: string(el, kAXSelectedTextAttribute),
            frame: frame(el) ?? .zero)
    }

    private static func string(_ el: AXUIElement, _ attr: String) -> String? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return nil }
        return v as? String
    }

    private static func frame(_ el: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &s) == .success,
              let pv = p, let sv = s else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(pv as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sv as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}
