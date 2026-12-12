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

    func testPrivateCloudFailureOffersOtherModels() {
        let failure = Failure.of(AppleError.failed(.applePCC, "ModelManagerError 1046"), model: .applePCC,
                                 available: ModelChoice.allCases)
        XCTAssertEqual(failure.detail, "ModelManagerError 1046")
        XCTAssertEqual(failure.actions, [.send(.appleOnDevice), .send(.sonnet)])
    }

    func testUnavailableModelsAreNotOffered() {
        let failure = Failure.of(ClaudeError.api("overloaded"), model: .opus, available: [.sonnet, .opus])
        XCTAssertEqual(failure.actions, [.send(.opus)])
        XCTAssertEqual(failure.actions[0].label(after: .opus), "もう一度送る")
    }

    func testMissingKeyAsksForOne() {
        let failure = Failure.of(ClaudeError.noAPIKey, model: .sonnet, available: ModelChoice.allCases)
        XCTAssertEqual(failure.actions, [.setAPIKey, .send(.appleOnDevice)])
        XCTAssertEqual(failure.detail, "")
    }
}
