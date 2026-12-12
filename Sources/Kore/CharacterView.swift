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
    var squash = 0.0 { didSet { if squash != oldValue { needsDisplay = true } } }
    var tilt = 0.0 { didSet { if tilt != oldValue { needsDisplay = true } } }

    /// Room around the art for it to stretch and lean without being cut off, as a share of its size.
    private static let margin = CGSize(width: 0.35, height: 0.5)

    /// The view's frame for art that rests in `art`.
    static func padded(_ art: CGRect) -> CGRect {
        art.insetBy(dx: -art.width * margin.width, dy: -art.height * margin.height)
    }

    private var artRect: CGRect {
        bounds.insetBy(dx: bounds.width * Self.margin.width / (1 + 2 * Self.margin.width),
                       dy: bounds.height * Self.margin.height / (1 + 2 * Self.margin.height))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let image = Self.image(pose) else { return }
        let art = artRect
        // Squashes and leans about its feet, keeping the same volume.
        let shape = NSAffineTransform()
        shape.translateX(by: art.midX, yBy: art.minY)
        shape.rotate(byRadians: tilt)
        shape.scaleX(by: (mirrored ? -1 : 1) * (1 + squash), yBy: 1 / (1 + squash))
        shape.translateX(by: -art.midX, yBy: -art.minY)
        shape.concat()
        image.draw(in: art)
    }
}

/// The character sitting on the top edge of an answer panel.
@MainActor
final class CharacterPerch {
    static let size = CGSize(width: 104, height: 92)
    /// How far its feet reach over the panel's edge.
    static let overlap: CGFloat = 3

    private let window: NSPanel
    private static let viewFrame = CharacterView.padded(CGRect(origin: .zero, size: size))
    private let view = CharacterView(frame: CGRect(origin: .zero, size: CharacterPerch.viewFrame.size))
    private var pop: Task<Void, Never>?
    private var subscriptions: Set<AnyCancellable> = []
    private var timer: Task<Void, Never>?
    private var state: Exchange.State?

    init(model: ConversationModel) {
        window = NSPanel(contentRect: CGRect(origin: .zero, size: Self.viewFrame.size),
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
        window.setFrameOrigin(CGPoint(x: top.x + Self.viewFrame.minX, y: top.y + Self.viewFrame.minY))
        panel.addChildWindow(window, ordered: .above)
    }

    func detach() {
        window.parent?.removeChildWindow(window)
        window.orderOut(nil)
    }

    private func changed(to state: Exchange.State?) {
        self.state = state
        timer?.cancel()
        show(CharacterMood.pose(state: state, idle: 0))
        timer = Task { @MainActor [weak self] in
            var waited = 0.0
            for next in [CharacterMood.stretchSeconds, CharacterMood.sleepSeconds] {
                try? await Task.sleep(nanoseconds: UInt64((next - waited) * 1_000_000_000))
                if Task.isCancelled { return }
                waited = next
                self?.show(CharacterMood.pose(state: state, idle: next))
            }
        }
    }

    /// Arms and legs come out, or go back in, with a squash that wobbles out.
    private func show(_ pose: CharacterPose) {
        let sprouts = CharacterMood.hasLimbs(pose) != CharacterMood.hasLimbs(view.pose)
        view.pose = pose
        guard sprouts, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        pop?.cancel()
        pop = Task { @MainActor [weak self] in
            let start = ProcessInfo.processInfo.systemUptime
            var t = 0.0
            while t < 0.5, !Task.isCancelled {
                self?.view.squash = 0.3 * exp(-7 * t) * cos(20 * t)
                try? await Task.sleep(nanoseconds: 16_000_000)
                t = ProcessInfo.processInfo.systemUptime - start
            }
            if !Task.isCancelled { self?.view.squash = 0 }
        }
    }

    private struct LastAnswer: Equatable {
        var id: UUID
        var state: Exchange.State
    }
}
