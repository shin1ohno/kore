import XCTest
@testable import Kore

final class SecureFieldRuleTests: XCTestCase {
    func testExcludesSecureRole() {
        XCTAssertTrue(SecureFieldRule.isExcluded(role: "AXSecureTextField", subrole: nil))
    }
    func testExcludesSecureSubrole() {
        XCTAssertTrue(SecureFieldRule.isExcluded(role: "AXTextField", subrole: "AXSecureTextField"))
    }
    func testAllowsNormalFields() {
        XCTAssertFalse(SecureFieldRule.isExcluded(role: "AXTextField", subrole: nil))
        XCTAssertFalse(SecureFieldRule.isExcluded(role: nil, subrole: nil))
    }
}
