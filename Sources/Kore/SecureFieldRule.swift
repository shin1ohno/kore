import Foundation

/// Decides which accessibility elements must never be highlighted, read or sent.
enum SecureFieldRule {
    static let secureRole = "AXSecureTextField"

    /// True when the element is a password-style field (role or subrole).
    static func isExcluded(role: String?, subrole: String?) -> Bool {
        role == secureRole || subrole == secureRole
    }
}
