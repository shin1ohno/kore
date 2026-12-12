import CoreGraphics
import Foundation
import ImageIO
#if canImport(FoundationModels)
import FoundationModels
#endif

enum AppleError: LocalizedError {
    case unsupported
    case unavailable(String)
    case failed(ModelChoice, String)

    var errorDescription: String? {
        switch self {
        case .unsupported: return "Apple のモデルは macOS 27.2 以降で使えます。"
        case .unavailable(let why): return why
        case .failed(_, let code): return code
        }
    }
}

enum ErrorCode {
    /// The innermost "Domain Code" of an error chain. Foundation Models wraps the useful code
    /// (for example ModelManagerError 1046) under generic outer errors.
    static func innermost(_ error: Error) -> String {
        var current = error as NSError
        for _ in 0..<8 {
            let many = current.userInfo[NSMultipleUnderlyingErrorsKey] as? [Error]
            guard let next = many?.first ?? (current.userInfo[NSUnderlyingErrorKey] as? Error) else { break }
            current = next as NSError
        }
        let domain = current.domain.split(separator: ".").last.map(String.init) ?? current.domain
        return "\(domain) \(current.code)"
    }
}

/// Streams an answer from Apple's Foundation Models (on-device or Private Cloud Compute).
struct AppleClient {
    static var isSupported: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 27.2, *) { return true }
        #endif
        return false
    }

    func stream(choice: ModelChoice, text: String, png: Data?,
                readWindow: ScreenTextReader? = nil) -> AsyncThrowingStream<AnswerChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    #if canImport(FoundationModels)
                    if #available(macOS 27.2, *) {
                        try await Self.run(choice: choice, text: text, png: png, readWindow: readWindow,
                                           continuation: continuation)
                        continuation.finish()
                        return
                    }
                    #endif
                    throw AppleError.unsupported
                } catch let error as AppleError {
                    continuation.finish(throwing: error)
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: AppleError.failed(choice, ErrorCode.innermost(error)))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func cgImage(from png: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    #if canImport(FoundationModels)
    @available(macOS 27.2, *)
    private static func run(
        choice: ModelChoice, text: String, png: Data?, readWindow: ScreenTextReader?,
        continuation: AsyncThrowingStream<AnswerChunk, Error>.Continuation
    ) async throws {
        switch choice {
        case .appleOnDevice:
            let model = SystemLanguageModel.default
            switch model.availability {
            case .available: break
            case .unavailable(let reason):
                throw AppleError.unavailable(Self.describe(reason))
            }
            try await answer(model: model, text: text, png: png, readWindow: readWindow,
                             continuation: continuation)
        case .applePCC:
            let model = PrivateCloudComputeLanguageModel()
            switch model.availability {
            case .available: break
            case .unavailable(let reason):
                throw AppleError.unavailable("この Mac では今は使えません（\(reason)）。")
            }
            try await answer(model: model, text: text, png: png, readWindow: readWindow,
                             continuation: continuation)
        case .sonnet, .opus, .claudeCode:
            throw AppleError.unavailable("Apple のモデルではありません。")
        }
    }

    @available(macOS 27.2, *)
    private static func describe(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible: return "この Mac は Apple Intelligence に対応していません。"
        case .appleIntelligenceNotEnabled: return "Apple Intelligence がオフです。システム設定でオンにしてください。"
        case .modelNotReady: return "モデルの準備中です（ダウンロード中）。少し待ってください。"
        @unknown default: return "オンデバイスのモデルは使えません（\(reason)）。"
        }
    }

    /// `supportsDataAttachmentType` reports false for every type even where the on-device model
    /// answers about an attached image (probed on macOS 27.2), so it is not used. The image is
    /// always attached; if that request fails before any text arrives, retry with text only.
    @available(macOS 27.2, *)
    private static func answer(
        model: some LanguageModel, text: String, png: Data?, readWindow: ScreenTextReader?,
        continuation: AsyncThrowingStream<AnswerChunk, Error>.Continuation
    ) async throws {
        let image = png.flatMap(cgImage(from:))
        let log = ReadLog()
        do {
            try await stream(model: model, text: text, image: image, readWindow: readWindow, note: "", log: log,
                             continuation: continuation)
        } catch is CancellationError {
            throw CancellationError()
        } catch where image != nil {
            // Drop whatever the failed attempt had already shown.
            continuation.yield(.replace(""))
            let note = "画像はこのモデルに送れなかったので、文字だけで答えました。"
            continuation.yield(.activity(""))
            // A notice replaces the one before it, so a read in the failed attempt is said again.
            continuation.yield(.notice(note + log.sentence))
            try await stream(model: model, text: text, image: nil, readWindow: readWindow, note: note, log: log,
                             continuation: continuation)
        }
    }

    @available(macOS 27.2, *)
    private static func stream(
        model: some LanguageModel, text: String, image: CGImage?, readWindow: ScreenTextReader?, note: String,
        log: ReadLog, continuation: AsyncThrowingStream<AnswerChunk, Error>.Continuation
    ) async throws {
        var tools: [any Tool] = []
        var instructions = RequestBuilder.systemPrompt
        if let readWindow {
            tools = [ReadWindowTool(read: readWindow, note: note, log: log) { continuation.yield($0) }]
            // The on-device model skipped a vaguer wording and guessed instead (probed on macOS 27.2).
            instructions += """
                 You see only one element, so you do not know its surroundings. When the question asks for \
                anything the element's text does not state, such as a reason, call read_window first and \
                answer from what it returns. Do not guess.
                """
        }
        let session = LanguageModelSession(model: model, tools: tools, instructions: instructions)
        let stream: LanguageModelSession.ResponseStream<String>
        if let image {
            stream = session.streamResponse {
                Attachment(image)
                text
            }
        } else {
            stream = session.streamResponse(to: text)
        }
        var shown = ""
        for try await snapshot in stream {
            let current = snapshot.content
            if let step = Deltas.step(previous: shown, current: current) { continuation.yield(step) }
            shown = current
        }
    }
    #endif
}

#if canImport(FoundationModels)
/// Lets the model read the text around the pointed element. Foundation Models calls it on its own.
@available(macOS 27.2, *)
private struct ReadWindowTool: Tool {
    let name = "read_window"
    let description = """
        Reads the text around the pointed element: the rest of its row and window. Use it to find reasons, \
        dates, status or anything the element itself does not say.
        """

    @Generable
    struct Arguments {
        @Guide(description: "A word to look for, or an empty string for everything")
        var keyword: String
    }

    let read: ScreenTextReader
    /// The image fallback's note, repeated because a notice replaces the one before it.
    let note: String
    let log: ReadLog
    let report: @Sendable (AnswerChunk) -> Void

    func call(arguments: Arguments) async throws -> String {
        try Task.checkCancellation()
        report(.activity("ウィンドウの文字を読んでいます"))
        let window = await read()
        try Task.checkCancellation()
        log.sentence = window.lines.isEmpty ? "ウィンドウの文字は読めませんでした。" : "ウィンドウの文字も読みました。"
        report(.activity(""))
        report(.notice(note + log.sentence))
        return ScreenText.excerpt(window, keyword: arguments.keyword)
    }
}

/// What the tool said it read; the attempts that share it run one after the other.
private final class ReadLog: @unchecked Sendable {
    var sentence = ""
}
#endif
