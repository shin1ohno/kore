import CoreGraphics
import Foundation

/// One accessibility element. A protocol so the reading and navigation rules run without a real app.
protocol ElementNode {
    var role: String? { get }
    var subrole: String? { get }
    var title: String? { get }
    var value: String? { get }
    var selectedText: String? { get }
    var frame: CGRect? { get }
    var parent: Self? { get }
    var children: [Self] { get }
    func isSame(as other: Self) -> Bool
}

extension ElementNode where Self: AnyObject {
    func isSame(as other: Self) -> Bool { self === other }
}

enum ProbeResult: Equatable {
    case element(ElementSnapshot)
    /// A password field: only its frame is known. Its text is never read.
    case secure(CGRect)
    case none
}

enum ElementReader {
    static func describe<Node: ElementNode>(_ node: Node, appName: String, pid: Int32) -> ProbeResult {
        // Decide before touching title, value or selection.
        if isSecret(node) { return .secure(node.frame ?? .zero) }
        let role = node.role
        // An element whose role cannot be read might be a password field: take no text from it.
        let readable = role != nil
        return .element(ElementSnapshot(
            appName: appName, role: role, subrole: node.subrole,
            title: readable ? node.title : nil, value: readable ? node.value : nil,
            selectedText: readable ? node.selectedText : nil, frame: node.frame ?? .zero, pid: pid))
    }

    /// A password field, or something inside one (some apps expose an editor within the field).
    static func isSecret<Node: ElementNode>(_ node: Node) -> Bool {
        var current: Node? = node
        for _ in 0..<4 {
            guard let checked = current else { return false }
            if SecureFieldRule.isExcluded(role: checked.role, subrole: checked.subrole) { return true }
            current = checked.parent
        }
        return false
    }

    /// Frames of the password fields inside `root`, to blank out of its screenshot.
    /// Nil when that cannot be established, so no image may be sent. Reads roles only.
    static func secretFrames<Node: ElementNode>(in root: Node, limit: Int = 3000,
                                                deadline: Date = Date().addingTimeInterval(1)) -> [CGRect]? {
        var queue = [root]
        var next = 0
        var frames: [CGRect] = []
        while next < queue.count {
            if queue.count > limit || Date() > deadline { return nil }
            let node = queue[next]
            next += 1
            let role = node.role
            // An unreadable role could be a password field: blank it too.
            if role == nil || SecureFieldRule.isExcluded(role: role, subrole: node.subrole) {
                guard let frame = node.frame else { return nil }
                frames.append(frame)
            } else {
                queue.append(contentsOf: node.children)
            }
        }
        return frames
    }
}

/// Moves between an element, its parents and its children (the ↑ and ↓ keys).
/// The element itself stays private: callers only ever get what `ElementReader` or `ScreenText` allows.
struct ElementNavigator<Node: ElementNode> {
    private var current: Node
    private var descendants: [Node] = []
    private let appName: String
    private let pid: Int32

    init(_ node: Node, appName: String, pid: Int32) {
        current = node
        self.appName = appName
        self.pid = pid
    }

    var result: ProbeResult { ElementReader.describe(current, appName: appName, pid: pid) }

    /// Reads the window holding the current element, only when called. Empty outside a window.
    func windowText() -> ScreenText.Window {
        var node: Node? = current
        var row: Node?
        for _ in 0..<60 {
            guard let checked = node else { break }
            let role = checked.role
            if role == "AXRow", row == nil { row = checked }
            if role == "AXWindow" {
                let window = ScreenText.read(checked, focus: current)
                if window.focus != nil { return window }
                // The walk stopped before the element, so its row or group goes first.
                var near = ScreenText.read(row ?? current.parent?.parent ?? current, focus: current)
                near.lines += window.lines
                near.cut = true
                return near
            }
            node = checked.parent
        }
        return ScreenText.Window()
    }

    /// See `ElementReader.secretFrames`.
    func secretFrames() -> [CGRect]? { ElementReader.secretFrames(in: current) }

    /// Stops below the application element: a whole app is not something to point at.
    mutating func up() -> ProbeResult? {
        guard let parent = current.parent, let role = parent.role, role != "AXApplication" else { return nil }
        descendants.append(current)
        current = parent
        return result
    }

    /// Back down the way we came; otherwise the smallest child under `point`.
    /// Never goes inside a password field.
    mutating func down(containing point: CGPoint) -> ProbeResult? {
        if ElementReader.isSecret(current) { return nil }
        if let previous = descendants.popLast() {
            current = previous
            return result
        }
        let hit = current.children
            .compactMap { child in child.frame.map { (child, $0) } }
            .filter { $0.1.contains(point) }
            .min { $0.1.width * $0.1.height < $1.1.width * $1.1.height }
        guard let hit else { return nil }
        current = hit.0
        return result
    }
}
