import Foundation

/// One step of a streamed answer.
enum AnswerChunk: Equatable {
    case append(String)
    /// The model rewrote text already shown; replace the whole answer.
    case replace(String)
    /// What the model is doing before the answer goes on, such as using a tool.
    case activity(String)
    /// A note for the status line, not part of the answer.
    case notice(String)
    /// The model declined; the answer is not part of the conversation.
    case refused
}

enum Deltas {
    /// Foundation Models streams cumulative snapshots. Turn one into the step that takes
    /// the shown text from `previous` to `current`; nil when nothing changed.
    static func step(previous: String, current: String) -> AnswerChunk? {
        if current == previous { return nil }
        if current.hasPrefix(previous) { return .append(String(current.dropFirst(previous.count))) }
        return .replace(current)
    }
}
