import AppKit
import Combine

/// Draws one pose. Never takes mouse events, so clicks reach what is under it.
final class CharacterView: NSView {
    private static var cache: [CharacterPose: NSImage] = [:]

    static func image(_ pose: CharacterPose) -> NSImage? {
        if let cached = cache[pose] { return cached }
        let image = NSImage(data: Data(pose.svg.utf8))
        cache[pose] = image
        return image
    }

    var pose = CharacterPose.wait { didSet { if pose != oldValue { needsDisplay = true } } }
    var mirrored = false { didSet { if mirrored != oldValue { needsDisplay = true } } }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let image = Self.image(pose) else { return }
        if mirrored {
            let flip = NSAffineTransform()
            flip.translateX(by: bounds.width, yBy: 0)
            flip.scaleX(by: -1, yBy: 1)
            flip.concat()
        }
        image.draw(in: bounds)
    }
}

/// The character sitting on the top edge of an answer panel.
@MainActor
final class CharacterPerch {
    static let size = CGSize(width: 104, height: 92)
    /// How far its feet reach over the panel's edge.
    static let overlap: CGFloat = 3

    private let window: NSPanel
    private let view = CharacterView(frame: CGRect(origin: .zero, size: CharacterPerch.size))
    private var subscriptions: Set<AnyCancellable> = []
    private var timer: Task<Void, Never>?
    private var state: Exchange.State?

    init(model: ConversationModel) {
        window = NSPanel(contentRect: CGRect(origin: .zero, size: Self.size),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = view

        model.$conversation
            .map { $0.exchanges.last.map { LastAnswer(id: $0.id, state: $0.state) } }
            .removeDuplicates()
            .sink { [weak self] in self?.changed(to: $0?.state) }
            .store(in: &subscriptions)
        // Typing wakes it up.
        model.$draft
            .sink { [weak self] draft in
                guard let self, !draft.isEmpty, self.view.pose == .sleep else { return }
                self.changed(to: self.state)
            }
            .store(in: &subscriptions)
    }

    func attach(to panel: NSWindow) {
        let top = CGPoint(x: panel.frame.maxX - Self.size.width - 36, y: panel.frame.maxY - Self.overlap)
        window.setFrameOrigin(top)
        panel.addChildWindow(window, ordered: .above)
    }

    func detach() {
        window.parent?.removeChildWindow(window)
        window.orderOut(nil)
    }

    private func changed(to state: Exchange.State?) {
        self.state = state
        timer?.cancel()
        view.pose = CharacterMood.pose(state: state, idle: 0)
        timer = Task { @MainActor [weak self] in
            var waited = 0.0
            for next in [CharacterMood.stretchSeconds, CharacterMood.sleepSeconds] {
                try? await Task.sleep(nanoseconds: UInt64((next - waited) * 1_000_000_000))
                if Task.isCancelled { return }
                waited = next
                self?.view.pose = CharacterMood.pose(state: state, idle: next)
            }
        }
    }

    private struct LastAnswer: Equatable {
        var id: UUID
        var state: Exchange.State
    }
}
