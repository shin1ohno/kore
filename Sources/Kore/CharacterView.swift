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

    var pose = CharacterPose.wait {
        didSet {
            guard pose != oldValue else { return }
            needsDisplay = true
            act(CharacterActing.entry(pose, from: oldValue))
        }
    }
    var mirrored = false { didSet { if mirrored != oldValue { needsDisplay = true } } }
    var squash = 0.0 { didSet { if squash != oldValue { needsDisplay = true } } }
    var tilt = 0.0 { didSet { if tilt != oldValue { needsDisplay = true } } }

    /// Off until an owner turns it on: then the character performs and keeps showing signs of life.
    var isAnimated = false { didSet { if isAnimated != oldValue { act(nil) } } }
    private var performance = CharacterShape.neutral { didSet { if performance != oldValue { needsDisplay = true } } }
    private var blinking = false { didSet { if blinking != oldValue { needsDisplay = true } } }
    private var acting: Task<Void, Never>?

    /// Plays `gesture`, then carries on with what the pose does while idle.
    func act(_ gesture: CharacterGesture?) {
        acting?.cancel()
        performance = .neutral
        blinking = false
        guard isAnimated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let idle = CharacterActing.idle(pose)
        acting = Task { @MainActor [weak self] in
            if let gesture { await self?.perform(gesture) }
            guard let idle else { return }
            var turn = 0
            while !Task.isCancelled, self != nil {
                try? await Task.sleep(nanoseconds: UInt64(idle.rest * 1_000_000_000))
                if Task.isCancelled { return }
                // Nothing to show while it cannot be seen, or once Reduce Motion is turned on.
                guard self?.window?.occlusionState.contains(.visible) == true,
                      !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { continue }
                turn += 1
                if idle.blinks, turn % 2 == 1 {
                    self?.blinking = true
                    try? await Task.sleep(nanoseconds: 130_000_000)
                    if Task.isCancelled { return }
                    self?.blinking = false
                } else {
                    // Slow enough that half the frame rate looks the same.
                    await self?.perform(idle.gesture, frame: 1.0 / 30)
                }
            }
        }
    }

    private func perform(_ gesture: CharacterGesture, frame: Double = 1.0 / 60) async {
        let start = ProcessInfo.processInfo.systemUptime
        var t = 0.0
        while t < 1, !Task.isCancelled {
            performance = gesture.shape(at: t)
            try? await Task.sleep(nanoseconds: UInt64(frame * 1_000_000_000))
            t = (ProcessInfo.processInfo.systemUptime - start) / gesture.duration
        }
        if !Task.isCancelled { performance = .neutral }
    }

    /// Room around the art for it to stretch and lean without being cut off, as a share of its size.
    private static let margin = CGSize(width: 0.35, height: 0.75)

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
        guard let image = Self.image(blinking && pose == .wait ? .blink : pose) else { return }
        let art = artRect
        // Squashes and leans about its feet, keeping the same volume.
        let shape = NSAffineTransform()
        shape.translateX(by: art.midX + performance.dx * art.width, yBy: art.minY + performance.dy * art.height)
        shape.rotate(byRadians: tilt + performance.tilt)
        let flat = squash + performance.squash
        shape.scaleX(by: (mirrored ? -1 : 1) * (1 + flat), yBy: 1 / (1 + flat))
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
                // Picks up after the cheer: the answer it was for is old news.
                self.changed(to: self.state, idle: CharacterMood.cheerSeconds)
            }
            .store(in: &subscriptions)
    }

    func attach(to panel: NSWindow) {
        let top = CGPoint(x: panel.frame.maxX - Self.size.width - 36, y: panel.frame.maxY - Self.overlap)
        window.setFrameOrigin(CGPoint(x: top.x + Self.viewFrame.minX, y: top.y + Self.viewFrame.minY))
        panel.addChildWindow(window, ordered: .above)
        view.isAnimated = true
        view.act(.drop)
    }

    func detach() {
        view.isAnimated = false
        window.parent?.removeChildWindow(window)
        window.orderOut(nil)
    }

    private func changed(to state: Exchange.State?, idle start: Double = 0) {
        self.state = state
        timer?.cancel()
        view.pose = CharacterMood.pose(state: state, idle: start)
        timer = Task { @MainActor [weak self] in
            var waited = start
            for next in [CharacterMood.cheerSeconds, CharacterMood.stretchSeconds, CharacterMood.sleepSeconds]
            where next > start {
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
