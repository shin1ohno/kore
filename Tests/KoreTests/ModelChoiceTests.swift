import XCTest
@testable import Kore

final class ModelChoiceTests: XCTestCase {
    private let key = ModelChoice.defaultsKey

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: key)
        super.tearDown()
    }

    func testProviders() {
        XCTAssertEqual(ModelChoice.sonnet.provider, .claude)
        XCTAssertEqual(ModelChoice.opus.provider, .claude)
        XCTAssertEqual(ModelChoice.appleOnDevice.provider, .apple)
        XCTAssertEqual(ModelChoice.applePCC.provider, .apple)
    }

    func testClaudeModelsAlwaysAvailable() {
        XCTAssertTrue(ModelChoice.available.contains(.sonnet))
        XCTAssertTrue(ModelChoice.available.contains(.opus))
    }

    func testUnknownSavedValueFallsBackToSonnet() {
        UserDefaults.standard.set("gpt-nonsense", forKey: key)
        XCTAssertEqual(ModelChoice.current, .sonnet)
    }

    func testSavedAppleChoiceFollowsAvailability() {
        UserDefaults.standard.set(ModelChoice.appleOnDevice.rawValue, forKey: key)
        XCTAssertEqual(ModelChoice.current, AppleClient.isSupported ? .appleOnDevice : .sonnet)
    }

    func testPrivateCloudTitleSaysDataLeavesTheMac() {
        XCTAssertTrue(ModelChoice.applePCC.title.contains("sent to Apple"))
        XCTAssertTrue(ModelChoice.appleOnDevice.title.contains("stays on this Mac"))
    }
}
