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

    /// The element under `point` with its owning app, or nil when nothing is there.
    static func node(at point: CGPoint) -> (node: AXNode, appName: String, pid: pid_t)? {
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
        let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "App"
        return (AXNode(element: el), name, pid)
    }

    static func probe(at point: CGPoint) -> ProbeResult {
        guard let hit = node(at: point) else { return .none }
        return ElementReader.describe(hit.node, appName: hit.appName, pid: hit.pid)
    }
}

/// `ElementNode` backed by the Accessibility API.
struct AXNode: ElementNode {
    let element: AXUIElement

    init(element: AXUIElement) {
        // The timeout is per element; without it a hung app holds each read for seconds.
        AXUIElementSetMessagingTimeout(element, 0.3)
        self.element = element
    }

    func isSame(as other: AXNode) -> Bool { CFEqual(element, other.element) }

    var role: String? { string(kAXRoleAttribute) }
    var subrole: String? { string(kAXSubroleAttribute) }
    var title: String? {
        string(kAXTitleAttribute) ?? string(kAXDescriptionAttribute) ?? string(kAXPlaceholderValueAttribute)
    }
    var value: String? { string(kAXValueAttribute) }
    var selectedText: String? { string(kAXSelectedTextAttribute) }

    var frame: CGRect? {
        guard let pv = copy(kAXPositionAttribute), let sv = copy(kAXSizeAttribute) else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(pv as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sv as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    var parent: AXNode? {
        guard let v = copy(kAXParentAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return AXNode(element: v as! AXUIElement)
    }

    var children: [AXNode] {
        let list = copy(kAXChildrenAttribute) as? [AXUIElement] ?? []
        // More than the search limit, so a cut-off list is never mistaken for a complete one.
        return list.prefix(3001).map { AXNode(element: $0) }
    }

    private func copy(_ attribute: String) -> CFTypeRef? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &v) == .success else { return nil }
        return v
    }

    private func string(_ attribute: String) -> String? { copy(attribute) as? String }
}
