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
        case .unsupported: return "Apple models need macOS 27.2 or later."
        case .unavailable(let why): return why
        case .failed(.applePCC, let code):
            return "Private Cloud Compute failed (\(code)). Pick Apple on-device or Claude in the Model menu."
        case .failed(_, let code):
            return "The on-device model failed (\(code)). Pick Claude in the Model menu."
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
            // Drop whatever the failed attempt had already shown.
            continuation.yield(.replace(""))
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
