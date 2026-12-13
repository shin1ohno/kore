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
        XCTAssertEqual(ModelChoice.applePCC.destination(canSearch: false), "Apple に送る")
        XCTAssertEqual(ModelChoice.appleOnDevice.destination(canSearch: false), "この Mac の外に出ない")
        XCTAssertTrue(ModelChoice.appleOnDevice.destination(canSearch: true).contains("Anthropic"))
        XCTAssertEqual(ModelChoice.sonnet.sendNotice(hasImage: true), "画像と文字を Anthropic に送ります。必要なら Web も検索します")
        XCTAssertEqual(ModelChoice.appleOnDevice.sendNotice(hasImage: false, canSearch: false), "文字はこの Mac の外に出ません")
        XCTAssertEqual(ModelChoice.applePCC.sendNotice(hasImage: false, canSearch: false), "文字を Apple に送ります。必要ならウィンドウの文字と予定も送ります")
    }
}
