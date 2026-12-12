import AppKit
import SwiftUI
import XCTest
@testable import Kore

/// Writes PNGs of the panels and overlay for design review. Runs only with KORE_SNAPSHOT=<dir>.
@MainActor
final class SnapshotTests: XCTestCase {
    func testRenderSurfaces() throws {
        guard let dir = ProcessInfo.processInfo.environment["KORE_SNAPSHOT"] else {
            throw XCTSkip("set KORE_SNAPSHOT to a directory to render")
        }
        _ = NSApplication.shared
        let snapshot = ElementSnapshot(appName: "表", role: "AXRow", title: "ログイン画面の文言確認",
                                       value: "12/15、保留", frame: CGRect(x: 120, y: 200, width: 640, height: 46))
        let model = ConversationModel(snapshot: snapshot, png: nil)
        model.draft = "これ、何が保留の原因？"
        try write(NSHostingView(rootView: AskView(model: model)), to: "\(dir)/ask.png")

        let first = try XCTUnwrap(model.conversation.ask("これ、何が保留の原因？", model: .sonnet))
        model.conversation.apply(.append("この行だけでは原因は書かれていません。\n**期限 12/15** で「保留」の状態です。"), to: first)
        model.conversation.finish(first)
        let second = try XCTUnwrap(model.conversation.ask("次にやることは？", model: .applePCC))
        model.conversation.fail(second, Failure.of(AppleError.failed(.applePCC, "ModelManagerError 1046"),
                                                  model: .applePCC, available: ModelChoice.allCases))
        model.draft = ""
        let answer = NSHostingView(rootView: AnswerView(model: model))
        answer.frame = CGRect(x: 0, y: 0, width: 420, height: 620)
        try write(answer, to: "\(dir)/answer.png")

        let permissions = PermissionState(screen: true, accessibility: false)
        try write(NSHostingView(rootView: OnboardingView(state: permissions, openSettings: {}, relaunch: {}, close: {})),
                  to: "\(dir)/onboarding.png")

        let overlay = OverlayView(frame: CGRect(x: 0, y: 0, width: 900, height: 420))
        overlay.show(.element(snapshot), mouse: CGPoint(x: 520, y: 175), primaryHeight: 420)
        overlay.place(character: .point, frame: CharacterMotion.size.rect(at: CGPoint(x: 540, y: 70)), mirrored: false)
        try write(overlay, to: "\(dir)/overlay.png")

        let sheet = NSView(frame: CGRect(x: 0, y: 0, width: 640, height: 260))
        for (index, pose) in CharacterPose.allCases.enumerated() {
            let view = CharacterView(frame: CGRect(x: (index % 5) * 128, y: 130 - (index / 5) * 120,
                                                   width: 104, height: 92))
            view.pose = pose
            sheet.addSubview(view)
        }
        try write(sheet, to: "\(dir)/character.png")
    }

    private func write(_ view: NSView, to path: String) throws {
        if view.frame.isEmpty { view.frame = CGRect(origin: .zero, size: view.fittingSize) }
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.backgroundColor = Theme.color(0xB7C2D0)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: path))
    }
}

private extension CGSize {
    func rect(at origin: CGPoint) -> CGRect { CGRect(origin: origin, size: self) }
}
