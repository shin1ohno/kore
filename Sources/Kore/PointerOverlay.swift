import AppKit

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// One transparent overlay per display (a single window cannot span displays when
/// "Displays have separate Spaces" is on). It follows the mouse and brackets the element
/// under it; ↑ and ↓ move to its parent or child, click confirms, Esc cancels.
@MainActor
final class PointerOverlay {
    var onConfirm: ((ElementSnapshot, ScreenTextReader?) -> Void)?
    var onCancel: (() -> Void)?

    private var panels: [NSPanel] = []
    private var views: [OverlayView] = []
    private var navigator: ElementNavigator<AXNode>?
    private var current = ProbeResult.none
    /// Where the mouse was when the keyboard last moved the selection.
    private var keyboardAnchor: CGPoint?
    /// Mouse jitter below this distance does not undo a keyboard selection.
    private let jitter: CGFloat = 4
    private var motion: CharacterMotion?
    /// Was trailing the pointer on the last tick, the entrance not counted.
    private var wasTrailing = false
    private var ticker: Timer?
    private var lastTick = 0.0

    func show() {
        close()
        for screen in NSScreen.screens {
            let panel = OverlayPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false, screen: screen)
            panel.level = .screenSaver
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.acceptsMouseMovedEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let view = OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.onMove = { [weak self] in self?.mouseMoved() }
            view.onClick = { [weak self] in self?.confirm() }
            view.onStep = { [weak self] up in self?.step(up: up) }
            view.onCancel = { [weak self] in self?.close(); self?.onCancel?() }
            panel.contentView = view
            panel.setFrame(screen.frame, display: true)
            panels.append(panel)
            views.append(view)
        }
        NSApp.activate(ignoringOtherApps: true)
        let mouse = NSEvent.mouseLocation
        let keyPanel = panels.first { $0.frame.contains(mouse) } ?? panels.first
        for panel in panels where panel !== keyPanel { panel.orderFrontRegardless() }
        keyPanel?.makeKeyAndOrderFront(nil)
        if let keyPanel, let view = keyPanel.contentView { keyPanel.makeFirstResponder(view) }
        refresh()
        startCharacter()
    }

    func close() {
        ticker?.invalidate()
        ticker = nil
        motion = nil
        wasTrailing = false
        views.forEach { $0.stopCharacter() }
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        views.removeAll()
        navigator = nil
        current = .none
        keyboardAnchor = nil
    }

    private var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    private func screenFrame(at point: CGPoint) -> CGRect {
        (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.frame ?? .zero
    }

    /// The character runs in from the top of the screen, then trails the pointer.
    private func startCharacter() {
        let mouse = NSEvent.mouseLocation
        let screen = screenFrame(at: mouse)
        let notch = NSScreen.screens.first { $0.frame.contains(mouse) }?.safeAreaInsets.top ?? 0
        motion = CharacterMotion(screen: screen, notch: notch,
                                 target: CharacterMotion.target(pointer: mouse, screen: screen),
                                 reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        wake()
        tick()
    }

    /// Runs the timer only while the character has somewhere to go.
    private func wake() {
        guard motion != nil, ticker == nil else { return }
        lastTick = ProcessInfo.processInfo.systemUptime
        let ticker = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.05, now - lastTick)
        lastTick = now
        let mouse = NSEvent.mouseLocation
        let target = CharacterMotion.target(pointer: mouse, screen: screenFrame(at: mouse))
        motion?.step(dt, target: target)
        if motion?.settle(at: target) == true {
            ticker?.invalidate()
            ticker = nil
        }
        guard let motion else { return }
        // It travels with a plain face and reacts once it has arrived.
        let pose: CharacterPose
        switch current {
        case _ where motion.isMoving: pose = .wait
        case .element: pose = .point
        case .secure: pose = .hide
        case .none: pose = .wait
        }
        let stopped = wasTrailing && !motion.isMoving
        wasTrailing = motion.isMoving && !motion.isArriving
        // Its pointed corner is on the left: it trails behind while moving, and points at the pointer at rest.
        let mirrored = motion.isMoving ? motion.facingLeft : motion.position.x < mouse.x
        views.forEach { $0.place(character: pose, motion: motion, mirrored: mirrored, wobble: stopped && pose == .wait) }
    }

    /// Global AX point (top-left origin of the primary display) for the mouse position.
    private func axPoint() -> CGPoint {
        let mouse = NSEvent.mouseLocation
        return CGPoint(x: mouse.x, y: primaryHeight - mouse.y)
    }

    private var holdsKeyboardSelection: Bool {
        guard let anchor = keyboardAnchor else { return false }
        let mouse = NSEvent.mouseLocation
        return hypot(mouse.x - anchor.x, mouse.y - anchor.y) < jitter
    }

    private func mouseMoved() {
        wake()
        if holdsKeyboardSelection { return }
        refresh()
    }

    private func refresh() {
        keyboardAnchor = nil
        if let hit = ElementProbe.node(at: axPoint()) {
            let navigator = ElementNavigator(hit.node, appName: hit.appName, pid: hit.pid)
            self.navigator = navigator
            current = navigator.result
        } else {
            navigator = nil
            current = .none
        }
        redraw()
    }

    private func step(up: Bool) {
        let moved = up ? navigator?.up() : navigator?.down(containing: axPoint())
        guard let moved else { NSSound.beep(); return }
        current = moved
        keyboardAnchor = NSEvent.mouseLocation
        redraw()
    }

    private func redraw() {
        let mouse = NSEvent.mouseLocation
        views.forEach { $0.show(current, mouse: mouse, primaryHeight: primaryHeight) }
        // The standing pose depends on what is selected.
        wake()
    }

    private func confirm() {
        if !holdsKeyboardSelection { refresh() }
        guard case .element(var snapshot) = current, !snapshot.frame.isEmpty else { NSSound.beep(); return }
        snapshot.maskedFrames = navigator?.secretFrames()
        // Holds the element, not its text: nothing is read unless a model asks.
        let reader: ScreenTextReader? = navigator.map { navigator in { navigator.windowText() } }
        close()
        onConfirm?(snapshot, reader)
    }
}

final class OverlayView: NSView {
    var onMove: (() -> Void)?
    var onClick: (() -> Void)?
    var onStep: ((_ up: Bool) -> Void)?
    var onCancel: (() -> Void)?

    private var result = ProbeResult.none
    private var mouse = CGPoint.zero
    private var primaryHeight: CGFloat = 0
    private let character = CharacterView(frame: .zero)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // A layer of its own lets the character move without redrawing the overlay.
        wantsLayer = true
        character.wantsLayer = true
        character.isHidden = true
        addSubview(character)
    }

    required init?(coder: NSCoder) { nil }

    /// `frame` is in global AppKit coordinates.
    func stopCharacter() {
        character.isAnimated = false
    }

    func place(character pose: CharacterPose, motion: CharacterMotion, mirrored: Bool, wobble: Bool = false) {
        let origin = window?.frame.origin ?? .zero
        character.frame = CharacterView.padded(motion.frame.offsetBy(dx: -origin.x, dy: -origin.y))
        character.squash = motion.squash
        character.tilt = motion.tilt
        // Only the display it is on performs; set first, so the pose's own gesture is not lost.
        character.isAnimated = bounds.intersects(motion.frame.offsetBy(dx: -origin.x, dy: -origin.y))
        character.pose = pose
        if wobble { character.act(.wobble) }
        character.mirrored = mirrored
        character.isHidden = false
    }

    /// `mouse` and the window frame are global AppKit coordinates.
    func show(_ result: ProbeResult, mouse: CGPoint, primaryHeight: CGFloat) {
        self.result = result
        self.mouse = mouse
        self.primaryHeight = primaryHeight
        needsDisplay = true
    }

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) { onMove?() }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onCancel?()
        case 126: onStep?(true)
        case 125: onStep?(false)
        default: super.keyDown(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        // Near-invisible fill so the window still receives mouse events.
        NSColor(white: 0, alpha: 0.01).setFill()
        bounds.fill()
        let origin = window?.frame.origin ?? .zero
        let pointer = CGPoint(x: mouse.x - origin.x, y: mouse.y - origin.y)

        switch result {
        case .element(let snapshot):
            guard let rect = local(snapshot.frame, origin: origin) else { break }
            Theme.blue.withAlphaComponent(0.08).setFill()
            rect.fill()
            Brackets.draw(around: rect)
            chip(icon: NSRunningApplication(processIdentifier: snapshot.pid)?.icon,
                 title: snapshot.appName, detail: ContextFormatter.shortName(snapshot), over: rect)
        case .secure(let frame):
            guard let rect = local(frame, origin: origin) else { break }
            Brackets.draw(around: rect)
            chip(icon: nil, title: "パスワードの欄は読みません", detail: "別の場所を指してください", over: rect)
        case .none:
            break
        }

        guard bounds.contains(pointer) else { return }
        if case .element = result {
            pill("これ？", at: CGPoint(x: pointer.x + 16, y: pointer.y - 36), fill: Theme.blue, bold: true)
        }
        let hint = "クリックで決定　　↑ ↓ 親や子の要素へ　　esc やめる"
        let width = size(of: hint, bold: false).width + 40
        pill(hint, at: CGPoint(x: bounds.midX - width / 2, y: 40), fill: Theme.panel, bold: false)
    }

    private func local(_ axFrame: CGRect, origin: CGPoint) -> CGRect? {
        guard axFrame.width > 0 else { return nil }
        let rect = PanelPlacement.appKitRect(fromAX: axFrame, primaryHeight: primaryHeight)
            .offsetBy(dx: -origin.x, dy: -origin.y)
        return rect.intersects(bounds) ? rect : nil
    }

    private func attributes(bold: Bool, color: NSColor = .white) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: 13, weight: bold ? .bold : .regular), .foregroundColor: color]
    }

    private func size(of text: String, bold: Bool) -> CGSize {
        (text as NSString).size(withAttributes: attributes(bold: bold))
    }

    private func pill(_ text: String, at point: CGPoint, fill: NSColor, bold: Bool) {
        let textSize = size(of: text, bold: bold)
        var box = CGRect(x: point.x, y: point.y, width: textSize.width + 40, height: textSize.height + 14)
        box.origin.x = min(box.minX, bounds.maxX - box.width - 4)
        fill.setFill()
        NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2).fill()
        (text as NSString).draw(at: CGPoint(x: box.minX + 20, y: box.minY + 7), withAttributes: attributes(bold: bold))
    }

    private func chip(icon: NSImage?, title: String, detail: String, over rect: CGRect) {
        let titleSize = size(of: title, bold: true)
        let detailSize = size(of: detail, bold: false)
        let iconWidth: CGFloat = icon == nil ? 0 : 24
        var box = CGRect(x: rect.minX, y: rect.maxY + 12,
                         width: 20 + iconWidth + titleSize.width + 8 + detailSize.width, height: 30)
        if box.maxY > bounds.maxY { box.origin.y = rect.minY - box.height - 12 }
        box.origin.x = max(4, min(box.minX, bounds.maxX - box.width - 4))
        Theme.panel.setFill()
        NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8).fill()
        var x = box.minX + 10
        if let icon {
            icon.draw(in: CGRect(x: x, y: box.midY - 9, width: 18, height: 18))
            x += iconWidth
        }
        let y = box.midY - titleSize.height / 2
        (title as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: attributes(bold: true))
        (detail as NSString).draw(at: CGPoint(x: x + titleSize.width + 8, y: y),
                                  withAttributes: attributes(bold: false, color: Theme.muted))
    }
}
