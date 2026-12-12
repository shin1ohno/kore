import Foundation

/// Reads the window's text when a model asks for it; runs off the main thread.
typealias ScreenTextReader = @Sendable () async -> ScreenText.Window

/// The text of one window, for a model that needs more than the pointed element.
enum ScreenText {
    struct Window: Equatable, Sendable {
        var lines: [String] = []
        /// The line where the pointed element is, when the walk reached it.
        var focus: Int?
        /// The walk stopped before the whole window was read.
        var cut = false
    }

    /// The on-device model holds 8192 tokens, image and question included.
    static let maxCharacters = 2000
    private static let context = 2
    private static let rowRole = "AXRow"
    /// Some apps put an editor inside a password field, so these are checked against their parents too.
    private static let inputRoles: Set = ["AXTextField", "AXTextArea", "AXComboBox"]
    /// These show passwords as ordinary text once revealed, so their windows are never read.
    private static let passwordApps: Set = [
        "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password",
        "com.agilebits.onepassword7", "com.bitwarden.desktop", "org.keepassxc.keepassxc",
    ]

    static func mayRead(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return !passwordApps.contains(bundleID)
    }

    /// Lines in reading order. A table row is one line, so its cells stay together.
    /// Password fields and elements whose role cannot be read are skipped with everything inside.
    static func read<Node: ElementNode>(_ root: Node, focus: Node? = nil, limit: Int = 3000,
                                        deadline: Date = Date().addingTimeInterval(2)) -> Window {
        var window = Window()
        var visited = 0

        func add(_ line: String) {
            if !line.isEmpty, window.lines.last != line { window.lines.append(line) }
        }
        func walk(_ node: Node, row: inout [String]?) {
            if window.cut { return }
            visited += 1
            if visited > limit || Date() > deadline || Task.isCancelled {
                window.cut = true
                return
            }
            guard let role = node.role, !SecureFieldRule.isExcluded(role: role, subrole: node.subrole) else { return }
            if inputRoles.contains(role), ElementReader.isSecret(node) { return }
            if let focus, node.isSame(as: focus) { window.focus = window.lines.count }

            var own: [String] = []
            for text in [node.title, node.value] {
                for part in (text ?? "").split(whereSeparator: \.isNewline) {
                    let line = part.trimmingCharacters(in: .whitespaces)
                    if !line.isEmpty, own.last != line { own.append(line) }
                }
            }
            if role == rowRole, row == nil {
                var cells: [String]? = own
                for child in node.children { walk(child, row: &cells) }
                add((cells ?? []).joined(separator: " | "))
                return
            }
            if row == nil { own.forEach(add) } else { for text in own where row?.last != text { row?.append(text) } }
            for child in node.children { walk(child, row: &row) }
        }
        var row: [String]? = nil
        walk(root, row: &row)
        return window
    }

    /// The lines around `keyword`, those nearest the pointed element first, up to `limit` characters.
    /// Without a matching keyword, the lines around the pointed element.
    static func excerpt(_ window: Window, keyword: String, limit: Int = maxCharacters) -> String {
        let lines = window.lines
        guard !lines.isEmpty else { return "No readable text in this window." }
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        var near = IndexSet()
        if !key.isEmpty {
            for (index, line) in lines.enumerated() where line.localizedCaseInsensitiveContains(key) {
                near.insert(integersIn: max(0, index - context)...min(lines.count - 1, index + context))
            }
        }
        let note = !key.isEmpty && near.isEmpty ? "No line contains \"\(key)\".\n" : ""
        let focus = min(window.focus ?? 0, lines.count - 1)
        let candidates = near.isEmpty ? Array(lines.indices) : Array(near)
        let order = candidates.sorted { (abs($0 - focus), $0) < (abs($1 - focus), $1) }

        var picked = IndexSet()
        var size = 0
        for index in order {
            let next = size + (picked.isEmpty ? 0 : 1) + lines[index].count
            if next > limit { break }
            picked.insert(index)
            size = next
        }
        if picked.isEmpty { return note + String(lines[order[0]].prefix(limit)) + "\n(truncated)" }

        var shown: [String] = []
        var previous: Int?
        for index in picked {
            if let previous, index > previous + 1 { shown.append("…") }
            shown.append(lines[index])
            previous = index
        }
        if window.cut || picked.count < candidates.count { shown.append("(truncated)") }
        return note + shown.joined(separator: "\n")
    }
}

/// Reads the window at most once, so later questions see the same text as the first.
actor WindowTextCache {
    private var reader: ScreenTextReader?
    private var window: ScreenText.Window?

    init(_ reader: @escaping ScreenTextReader) { self.reader = reader }

    func text() async -> ScreenText.Window {
        if let window { return window }
        guard let reader else { return ScreenText.Window() }
        let read = await reader()
        // An interrupted read is not kept.
        if !Task.isCancelled { window = read }
        return read
    }

    /// The pointed place is no longer current: what was not read yet stays unread.
    func expire() { reader = nil }
}
