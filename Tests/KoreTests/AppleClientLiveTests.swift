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
}
