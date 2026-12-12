import SwiftUI
import XCTest
@testable import Kore

@MainActor
final class DragHandleTests: XCTestCase {
    func testEmptyPartsOfAPanelDragAndControlsDoNot() throws {
        let view = NSHostingView(rootView: VStack(spacing: 0) {
            Color.clear.frame(width: 200, height: 100)
            TextField("", text: .constant("")).frame(width: 200, height: 40)
        }.modifier(PanelBackground()))
        view.frame = CGRect(x: 0, y: 0, width: 200, height: 140)
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        func hit(y fromTop: CGFloat) -> NSView? {
            // `hitTest` takes the superview's coordinates, which count from the bottom.
            view.hitTest(CGPoint(x: 100, y: view.bounds.height - fromTop))
        }
        XCTAssertTrue(hit(y: 50) is DragHandleView, "\(String(describing: hit(y: 50)))")
        XCTAssertFalse(hit(y: 120) is DragHandleView)
    }
}
