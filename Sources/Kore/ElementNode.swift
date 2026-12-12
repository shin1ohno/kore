import CoreGraphics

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
        if SecureFieldRule.isExcluded(role: node.role, subrole: node.subrole) { return true }
        guard let parent = node.parent else { return false }
        return SecureFieldRule.isExcluded(role: parent.role, subrole: parent.subrole)
    }
}

/// Moves between an element, its parents and its children (the ↑ and ↓ keys).
/// The element itself stays private: callers only ever get what `ElementReader` allows.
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
