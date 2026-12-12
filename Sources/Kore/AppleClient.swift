import CoreGraphics
import Foundation
import ImageIO
#if canImport(FoundationModels)
import FoundationModels
#endif

enum AppleError: LocalizedError {
    case unsupported
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .unsupported: return "Apple models need macOS 27.2 or later."
        case .unavailable(let why): return why
        }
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

    func stream(choice: ModelChoice, text: String, png: Data?) -> AsyncThrowingStream<AnswerChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    #if canImport(FoundationModels)
                    if #available(macOS 27.2, *) {
                        try await Self.run(choice: choice, text: text, png: png, continuation: continuation)
                        continuation.finish()
                        return
                    }
                    #endif
                    throw AppleError.unsupported
                } catch {
                    continuation.finish(throwing: error)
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
        choice: ModelChoice, text: String, png: Data?,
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
            try await answer(model: model, text: text, png: png, continuation: continuation)
        case .applePCC:
            let model = PrivateCloudComputeLanguageModel()
            switch model.availability {
            case .available: break
            case .unavailable(let reason):
                throw AppleError.unavailable("Private Cloud Compute is unavailable on this Mac right now (\(reason)).")
            }
            try await answer(model: model, text: text, png: png, continuation: continuation)
        case .sonnet, .opus:
            throw AppleError.unavailable("Not an Apple model.")
        }
    }

    @available(macOS 27.2, *)
    private static func describe(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible: return "This Mac is not eligible for Apple Intelligence."
        case .appleIntelligenceNotEnabled: return "Apple Intelligence is turned off. Turn it on in System Settings."
        case .modelNotReady: return "The on-device model is not ready yet (still downloading). Try again later."
        @unknown default: return "The on-device model is unavailable (\(reason))."
        }
    }

    /// `supportsDataAttachmentType` reports false for every type even where the on-device model
    /// answers about an attached image (probed on macOS 27.2), so it is not used. The image is
    /// always attached; if that request fails before any text arrives, retry with text only.
    @available(macOS 27.2, *)
    private static func answer(
        model: some LanguageModel, text: String, png: Data?,
        continuation: AsyncThrowingStream<AnswerChunk, Error>.Continuation
    ) async throws {
        let image = png.flatMap(cgImage(from:))
        do {
            try await stream(model: model, text: text, image: image, continuation: continuation)
        } catch is CancellationError {
            throw CancellationError()
        } catch where image != nil {
            continuation.yield(.notice("The image could not be sent to this model; answered from text only."))
            try await stream(model: model, text: text, image: nil, continuation: continuation)
        }
    }

    @available(macOS 27.2, *)
    private static func stream(
        model: some LanguageModel, text: String, image: CGImage?,
        continuation: AsyncThrowingStream<AnswerChunk, Error>.Continuation
    ) async throws {
        let session = LanguageModelSession(model: model, instructions: RequestBuilder.systemPrompt)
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
