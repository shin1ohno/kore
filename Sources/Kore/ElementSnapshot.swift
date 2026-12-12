import CoreGraphics
import Foundation

/// What the accessibility probe learned about the element under the cursor.
struct ElementSnapshot: Equatable {
    var appName: String
    var role: String?
    var subrole: String?
    var title: String?
    var value: String?
    var selectedText: String?
    /// Frame in global top-left-origin screen coordinates (the AX coordinate space).
    var frame: CGRect

    var isSecure: Bool { SecureFieldRule.isExcluded(role: role, subrole: subrole) }
}
