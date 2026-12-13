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
        XCTAssertTrue(ModelChoice.applePCC.title.contains("Apple に送る"))
        XCTAssertTrue(ModelChoice.appleOnDevice.title.contains("この Mac の外に出ない"))
        XCTAssertEqual(ModelChoice.sonnet.sendNotice(hasImage: true), "画像と文字を Anthropic に送ります。必要なら Web も検索します")
        XCTAssertEqual(ModelChoice.appleOnDevice.sendNotice(hasImage: false), "文字はこの Mac の外に出ません")
        XCTAssertEqual(ModelChoice.applePCC.sendNotice(hasImage: false), "文字を Apple に送ります。必要ならウィンドウの文字と予定も送ります")
    }
}
