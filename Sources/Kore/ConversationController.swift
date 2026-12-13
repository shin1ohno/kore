import AppKit
import Combine
import SwiftUI

/// State shared by the input panel and the answer panel of one pointed-at element.
@MainActor
final class ConversationModel: ObservableObject {
    @Published var conversation: Conversation
    @Published var draft = ""
    @Published var model: ModelChoice {
        didSet { if remembersModel { ModelChoice.current = model } }
    }
    private var remembersModel = true
    @Published var pinned = false
    /// An action a tool asks to do, and a link clicked in an answer: both wait for the user.
    @Published var pending: PendingAction?
    @Published var link: URL?
    var decide: (Bool) -> Void = { _ in }
    /// False where the pointed element belongs to a password manager.
    var mayOpenLinks = true

    let icon: NSImage?
    let thumbnail: NSImage?

    var send: (String) -> Void = { _ in }
    var stop: () -> Void = {}
    var retry: (ModelChoice) -> Void = { _ in }
    var close: () -> Void = {}
    var setAPIKey: () -> Void = {}
    /// A retry from a failure card: this panel only, the saved default stays.
    var sendAgain: (ModelChoice) -> Void = { _ in }

    func useForThisPanel(_ choice: ModelChoice) {
        remembersModel = false
        model = choice
        remembersModel = true
    }

    init(snapshot: ElementSnapshot, png: Data?) {
        let conversation = Conversation(snapshot: snapshot, png: png)
        self.conversation = conversation
        model = ModelChoice.current
        icon = NSRunningApplication(processIdentifier: snapshot.pid)?.icon
        thumbnail = conversation.png.flatMap(NSImage.init(data:))
    }

    var hasImage: Bool { conversation.png != nil }
}

private final class KorePanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Owns the panels and the request for one pointed-at element.
@MainActor
final class ConversationController {
    let model: ConversationModel

    /// The element, in AppKit screen coordinates.
    private let anchor: CGRect
    private let screen: CGRect
    private let highlight = HighlightWindow()
    private lazy var perch = CharacterPerch(model: model)
    private var panel: KorePanel?
    private var moveObserver: NSObjectProtocol?
    private var activeObservers: [NSObjectProtocol] = []
    private var task: Task<Void, Never>?
    private var streamingID: UUID?
    /// False once another element has been pointed at.
    private var highlightActive = true
    private let claude = ClaudeClient()
    private let apple = AppleClient()
    private var claudeCode: ClaudeCodeSession?
    private let windowText: WindowTextCache?
    private let actions = ActionBroker(executor: SystemExecutor())
    private var modelObserver: AnyCancellable?

    init(snapshot: ElementSnapshot, png: Data?, anchor: CGRect, readWindow: ScreenTextReader? = nil) {
        windowText = readWindow.map(WindowTextCache.init)
        model = ConversationModel(snapshot: snapshot, png: png)
        self.anchor = anchor
        let middle = CGPoint(x: anchor.midX, y: anchor.midY)
        let found = NSScreen.screens.first { $0.frame.contains(middle) } ?? NSScreen.main
        screen = found?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        model.send = { [weak self] in self?.send($0) }
        model.stop = { [weak self] in self?.stop() }
        model.retry = { [weak self] in
            self?.model.model = $0
            self?.retry(with: $0)
        }
        model.sendAgain = { [weak self] in
            self?.model.useForThisPanel($0)
            self?.retry(with: $0)
        }
        // The brackets mark a place in another app, which may have changed once the user goes there.
        activeObservers = [
            (NSApplication.didResignActiveNotification, false),
            (NSApplication.didBecomeActiveNotification, true),
        ].map { name, active in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if active { self?.redrawConnector() } else { self?.highlight.hide() }
                }
            }
        }
        model.close = { [weak self] in self?.close() }
        model.decide = { [weak self] in self?.actions.answer($0) }
        let owner = NSRunningApplication(processIdentifier: model.conversation.snapshot.pid)?.bundleIdentifier
        model.mayOpenLinks = ScreenText.mayRead(bundleID: owner)
        actions.onPending = { [weak self] in self?.model.pending = $0 }
        actions.onRecord = { [weak self] in self?.model.conversation.record($0) }
        actions.onDraft = { [weak self] in self?.model.conversation.addDraft($0) }
        actions.onSources = { [weak self] in self?.model.conversation.addSources($0) }
        model.setAPIKey = { [weak self] in
            guard let self, APIKeyPrompt.run() else { return }
            self.retry(with: self.model.model)
        }
    }

    func showInput() {
        present(AskView(model: model), size: nil, order: [.below, .above, .right, .left])
        // Claude Code takes a few seconds to start, so it starts while the question is typed.
        modelObserver = model.$model.sink { [weak self] in self?.warmUp($0) }
    }

    func close() {
        task?.cancel()
        actions.cancel()
        model.link = nil
        endClaudeCode()
        removePanel()
        highlight.hide()
        activeObservers.forEach(NotificationCenter.default.removeObserver)
        activeObservers = []
    }

    /// Keeps a pinned answer on screen once the user points at something else.
    func releaseHighlight() {
        highlightActive = false
        highlight.hide()
        if let windowText { Task { await windowText.expire() } }
    }

    var isPinned: Bool { model.pinned && panel != nil }

    /// Out of the way while the user points at something else.
    func setHidden(_ hidden: Bool) {
        if hidden {
            if isAnswering { perch.detach() }
            panel?.orderOut(nil)
            highlight.hide()
        } else if let panel {
            panel.makeKeyAndOrderFront(nil)
            if isAnswering { perch.attach(to: panel) }
            redrawConnector()
        }
    }

    private func send(_ question: String) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let isFirst = model.conversation.exchanges.isEmpty
        guard !question.isEmpty, let id = model.conversation.ask(question, model: model.model) else { return }
        model.draft = ""
        if isFirst {
            let height = min(620, screen.height - 2 * PanelPlacement.margin - CharacterPerch.size.height)
            present(AnswerView(model: model), size: CGSize(width: 420, height: height),
                    order: [.right, .left, .below, .above])
        }
        run(id, choice: model.model)
    }

    private func retry(with choice: ModelChoice) {
        guard let id = model.conversation.retry(with: choice) else { return }
        run(id, choice: choice)
    }

    private func stop() {
        task?.cancel()
        actions.cancel()
        model.link = nil
        endClaudeCode()
        if let streamingID { model.conversation.stop(streamingID) }
    }

    private func run(_ id: UUID, choice: ModelChoice) {
        task?.cancel()
        actions.beginQuestion(model.conversation.exchanges.last?.question ?? "")
        model.link = nil
        streamingID = id
        let turns = model.conversation.turns()
        let png = model.conversation.png
        let model = model
        let claude = claude, apple = apple
        let readWindow: ScreenTextReader? = windowText.map { cache in { await cache.text() } }
        // The previous question too, so that answering "10時で" still has the tool.
        let asked = model.conversation.exchanges.suffix(2).map(\.question)
        let context = AssistantContext(readWindow: readWindow, actions: actions,
                                       intents: asked.reduce(into: []) { $0.formUnion(ActionIntent.detect($1)) },
                                       question: asked.last ?? "",
                                       // Only what the user and the screen said: an earlier answer's address is the model's.
                                       shown: Conversation.flattened(turns.filter { $0.role == .user }),
                                       // A password manager's window may hold secrets, so nothing there can send the user elsewhere.
                                       mayOpenURLs: model.mayOpenLinks)
        var search: (@Sendable (String) async throws -> SearchResult)?
        if choice.provider == .apple, model.mayOpenLinks, Keychain.hasKey() {
            search = { query in
                guard let key = Keychain.apiKey() else { throw ClaudeError.noAPIKey }
                return try await WebSearch(apiKey: key).search(query)
            }
        }
        let ticket = actions.ticket
        let history = model.conversation.exchanges.dropLast().filter(\.isHistory).map(\.id)
        // Another model's answer is one the process never saw, so it could not be used again.
        if choice.provider != .claudeCode { endClaudeCode() }
        task = Task { @MainActor in
            do {
                let stream: AsyncThrowingStream<AnswerChunk, Error>
                switch choice.provider {
                case .claude:
                    guard let key = Keychain.apiKey() else { throw ClaudeError.noAPIKey }
                    let body = try RequestBuilder.body(model: choice.rawValue, turns: turns,
                                                       pngBase64: png?.base64EncodedString())
                    stream = claude.stream(body: body, apiKey: key)
                case .claudeCode:
                    stream = try claudeCodeStream(turns: turns, png: png, history: history, id: id)
                case .apple:
                    stream = apple.stream(choice: choice, text: Conversation.flattened(turns), png: png,
                                          context: context.with(search: search, ticket: ticket))
                }
                for try await chunk in stream { model.conversation.apply(chunk, to: id) }
                model.conversation.finish(id)
            } catch is CancellationError {
                model.conversation.stop(id)
            } catch {
                if choice.provider == .claudeCode { endClaudeCode() }
                model.conversation.fail(id, Failure.of(error, model: choice))
            }
        }
    }

    /// Keeps using the process only while it remembers exactly the history; otherwise a new one
    /// gets the whole conversation again.
    private func claudeCodeStream(turns: [ChatTurn], png: Data?, history: [UUID],
                                  id: UUID) throws -> AsyncThrowingStream<AnswerChunk, Error> {
        let remembers = claudeCode?.isAlive == true && claudeCode?.answered == history
        if !remembers { endClaudeCode() }
        let session = try claudeCode ?? ClaudeCodeSession()
        claudeCode = session
        let followUp = remembers && !history.isEmpty
        let text = followUp ? turns.last?.text ?? "" : Conversation.flattened(turns)
        return session.send(try ClaudeCodeCommand.message(text: text, png: followUp ? nil : png),
                            history: history, id: id)
    }

    private func warmUp(_ choice: ModelChoice) {
        guard model.conversation.exchanges.isEmpty else { return }
        if choice != .claudeCode {
            endClaudeCode()
        } else if claudeCode?.isAlive != true {
            claudeCode = try? ClaudeCodeSession()
        }
    }

    private func endClaudeCode() {
        claudeCode?.terminate()
        claudeCode = nil
    }

    /// The answer panel, as opposed to the input panel, has the character on it.
    private var isAnswering: Bool { !model.conversation.exchanges.isEmpty }

    private func removePanel() {
        if isAnswering { perch.detach() }
        if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
        moveObserver = nil
        panel?.orderOut(nil)
        panel = nil
    }

    private func present(_ view: some View, size: CGSize?, order: [PanelPlacement.Side]) {
        removePanel()
        let host = NSHostingView(rootView: view)
        let size = size ?? host.fittingSize
        let panel = KorePanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // A panel hides with its app by default; the chat stays until it is closed.
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = host
        panel.onCancel = { [weak self] in self?.close() }
        // Placed as one box with the character on top, so neither covers the element.
        let headroom = isAnswering ? CharacterPerch.size.height - CharacterPerch.overlap : 0
        let box = PanelPlacement.place(anchor: anchor, size: CGSize(width: size.width, height: size.height + headroom),
                                       screen: screen, order: order).frame
        let frame = CGRect(origin: box.origin, size: size)
        panel.setFrame(frame, display: false)
        self.panel = panel
        if highlightActive { highlight.show(anchor: anchor, connector: PanelPlacement.connector(anchor: anchor, panel: frame), on: fullScreen()) }
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.redrawConnector() }
        }
        panel.makeKeyAndOrderFront(nil)
        if isAnswering { perch.attach(to: panel) }
        NSApp.activate(ignoringOtherApps: true)
    }

    private func fullScreen() -> CGRect {
        let middle = CGPoint(x: anchor.midX, y: anchor.midY)
        return (NSScreen.screens.first { $0.frame.contains(middle) } ?? NSScreen.main)?.frame ?? screen
    }

    private func redrawConnector() {
        guard let panel, panel.isVisible, highlightActive else { return }
        highlight.show(anchor: anchor, connector: PanelPlacement.connector(anchor: anchor, panel: panel.frame),
                       on: fullScreen())
    }
}
