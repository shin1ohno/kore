import Foundation

struct ChatTurn: Equatable {
    enum Role: String { case user, assistant }
    var role: Role
    var text: String
}

/// One question and its answer.
struct Exchange: Equatable, Identifiable {
    enum State: Equatable {
        case streaming, done, stopped, refused
        case failed(Failure)
    }

    let id = UUID()
    var question: String
    var model: ModelChoice
    var answer = ""
    var notice = ""
    var activity = ""
    /// What tools did for this question. Only ever added to.
    var records: [String] = []
    var drafts: [String] = []
    var sources: [WebSource] = []
    var state = State.streaming

    /// Whether this exchange is replayed to the model with later questions.
    var isHistory: Bool {
        (state == .done || state == .stopped)
            && !(records.isEmpty && answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

/// The questions about one pointed-at element.
struct Conversation {
    let snapshot: ElementSnapshot
    let png: Data?
    private(set) var exchanges: [Exchange] = []

    init(snapshot: ElementSnapshot, png: Data?) {
        self.snapshot = snapshot
        // A password field is never captured, but never send an image for one either.
        self.png = snapshot.isSecure ? nil : png
    }

    var isStreaming: Bool { exchanges.last?.state == .streaming }

    /// Starts an exchange and returns its id; nil while another answer is streaming.
    /// Every later update names that id, so a cancelled stream cannot touch a newer answer.
    @discardableResult
    mutating func ask(_ question: String, model: ModelChoice) -> UUID? {
        guard !isStreaming else { return nil }
        let exchange = Exchange(question: question, model: model)
        exchanges.append(exchange)
        return exchange.id
    }

    /// Asks the last question again, replacing its answer.
    @discardableResult
    mutating func retry(with model: ModelChoice) -> UUID? {
        guard !isStreaming, let last = exchanges.popLast() else { return nil }
        let id = ask(last.question, model: model)
        // Asking again does not undo what was already done.
        exchanges[exchanges.count - 1].records = last.records
        return id
    }

    mutating func apply(_ chunk: AnswerChunk, to id: UUID) {
        updateStreaming(id) { exchange in
            switch chunk {
            case .append(let text):
                exchange.answer += text
                exchange.activity = ""
            case .replace(let text): exchange.answer = text
            case .activity(let what): exchange.activity = what
            case .notice(let note): exchange.notice = note
            case .refused: exchange.state = .refused
            }
        }
    }

    /// Kept even when the answer was stopped, since it happened.
    mutating func record(_ line: String) {
        if !exchanges.isEmpty { exchanges[exchanges.count - 1].records.append(line) }
    }

    mutating func addSources(_ sources: [WebSource]) {
        guard !exchanges.isEmpty else { return }
        for source in sources where !exchanges[exchanges.count - 1].sources.contains(where: { $0.url == source.url }) {
            exchanges[exchanges.count - 1].sources.append(source)
        }
    }

    mutating func addDraft(_ text: String) {
        if !exchanges.isEmpty { exchanges[exchanges.count - 1].drafts.append(text) }
    }

    mutating func finish(_ id: UUID) { updateStreaming(id) { $0.state = .done } }
    mutating func stop(_ id: UUID) { updateStreaming(id) { $0.state = .stopped } }
    mutating func fail(_ id: UUID, _ failure: Failure) { updateStreaming(id) { $0.state = .failed(failure) } }

    private mutating func updateStreaming(_ id: UUID, _ change: (inout Exchange) -> Void) {
        guard let index = exchanges.indices.last, exchanges[index].id == id,
              exchanges[index].state == .streaming else { return }
        change(&exchanges[index])
    }

    /// Turns for the next request: the usable history, then the question being asked.
    /// The screen context goes with whichever question is sent first.
    func turns() -> [ChatTurn] {
        var turns: [ChatTurn] = []
        for (index, exchange) in exchanges.enumerated() {
            let isCurrent = index == exchanges.count - 1 && exchange.state == .streaming
            guard isCurrent || exchange.isHistory else { continue }
            let question = turns.isEmpty
                ? ContextFormatter.promptText(snapshot, question: exchange.question)
                : exchange.question
            turns.append(ChatTurn(role: .user, text: question))
            if !isCurrent {
                let done = exchange.records.map { "（\($0)）" }
                let answer = ([exchange.answer] + exchange.drafts + done).filter { !$0.isEmpty }
                turns.append(ChatTurn(role: .assistant, text: answer.joined(separator: "\n")))
            }
        }
        return turns
    }

    /// The turns as one prompt, for models that take a single request.
    static func flattened(_ turns: [ChatTurn]) -> String {
        guard turns.count > 1 else { return turns.first?.text ?? "" }
        let earlier = turns.dropLast().map { ($0.role == .user ? "User: " : "Assistant: ") + $0.text }
        return "Conversation so far:\n" + earlier.joined(separator: "\n\n")
            + "\n\nAnswer this next question:\n" + (turns.last?.text ?? "")
    }
}
