import XCTest
@testable import Kore

final class ErrorCodeTests: XCTestCase {
    func testFollowsNestedUnderlyingErrors() {
        let inner = NSError(domain: "ModelManagerServices.ModelManagerError", code: 1046)
        let middle = NSError(domain: "FoundationModels.LanguageModelError", code: -1,
                             userInfo: [NSMultipleUnderlyingErrorsKey: [inner]])
        let outer = NSError(domain: "FoundationModels.LanguageModelError", code: -1,
                            userInfo: [NSUnderlyingErrorKey: middle])
        XCTAssertEqual(ErrorCode.innermost(outer), "ModelManagerError 1046")
    }

    func testPlainError() {
        XCTAssertEqual(ErrorCode.innermost(NSError(domain: "x.Y", code: 3)), "Y 3")
    }

    func testPrivateCloudMessageNamesAlternative() {
        let message = AppleError.failed(.applePCC, "ModelManagerError 1046").errorDescription ?? ""
        XCTAssertTrue(message.contains("1046"))
        XCTAssertTrue(message.contains("Apple on-device"))
    }
}
