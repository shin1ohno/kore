import AppKit
import SwiftUI

/// Sits behind a panel's content so that dragging any empty part of it moves the window.
/// `isMovableByWindowBackground` does not reach through a hosting view.
struct DragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> DragHandleView { DragHandleView() }
    func updateNSView(_ view: DragHandleView, context: Context) {}
}

final class DragHandleView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}
