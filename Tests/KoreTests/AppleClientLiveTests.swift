import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Kore

/// Runs against the real on-device model. Opt in: KORE_LIVE_APPLE=1 swift test --filter AppleClientLiveTests
final class AppleClientLiveTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["KORE_LIVE_APPLE"] == "1", "set KORE_LIVE_APPLE=1")
        try XCTSkipUnless(AppleClient.isSupported, "needs macOS 27.2")
    }

    private func redSquarePNG() throws -> Data {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let image = try XCTUnwrap(ctx.makeImage())
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    func testOnDeviceAnswersAboutAnImage() async throws {
        var answer = ""
        var chunks = 0
        for try await chunk in AppleClient().stream(choice: .appleOnDevice, text: "What colour is this image? One word.", png: try redSquarePNG()) {
            switch chunk {
            case .append(let t): answer += t; chunks += 1
            case .replace(let t): answer = t; chunks += 1
            case .notice, .activity: break
            case .refused: XCTFail("the model declined")
            }
        }
        XCTAssertTrue(answer.lowercased().contains("red"), "answer was: \(answer)")
        XCTAssertGreaterThan(chunks, 0)
    }

    /// The status is only known to the window, so the answer shows the tool was called.
    func testOnDeviceReadsTheWindowWhileAnImageIsAttached() async throws {
        var answer = ""
        var notices = ""
        let text = "Context from the screen:\nElement: Row\nName: ログイン画面の文言確認\n\nQuestion: この行が保留になっている理由は？"
        let stream = AppleClient().stream(choice: .appleOnDevice, text: text, png: try redSquarePNG()) {
            ScreenText.Window(lines: ["ログイン画面の文言確認 | 12/15 | 保留（理由: 法務の回答待ち）"], focus: 0)
        }
        for try await chunk in stream {
            switch chunk {
            case .append(let t): answer += t
            case .replace(let t): answer = t
            case .notice(let t): notices = t
            case .activity: break
            case .refused: XCTFail("the model declined")
            }
        }
        XCTAssertEqual(notices, "ウィンドウの文字も読みました。", "answer was: \(answer)")
        XCTAssertTrue(answer.contains("法務"), "answer was: \(answer)")
    }
}
