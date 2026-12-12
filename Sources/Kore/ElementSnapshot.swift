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
    /// Owning process, used for the app icon.
    var pid: Int32 = 0

    var isSecure: Bool { SecureFieldRule.isExcluded(role: role, subrole: subrole) }
}
