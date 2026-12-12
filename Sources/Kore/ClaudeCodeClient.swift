import Foundation

/// One `claude -p` process, kept for the follow-ups of one conversation. Once ended it stays ended.
@MainActor
final class ClaudeCodeSession {
    static let idleLimit: Duration = .seconds(600)
    private static var running: [ObjectIdentifier: Process] = [:]

    /// The exchanges this process remembers: what it was told plus what it has answered.
    private(set) var answered: [UUID] = []
    private var answering: [UUID] = []

    private let process = Process()
    private let input = Pipe()
    private let writer = DispatchQueue(label: "be.ohno.kore.claude-input")
    private var buffer = LineBuffer()
    private var parser = ClaudeCodeParser()
    private var turn: AsyncThrowingStream<AnswerChunk, Error>.Continuation?
    private var errorTail = ""
    private var idle: Task<Void, Never>?
    private var ended = false

    var isAlive: Bool { !ended && process.isRunning }

    init(executable: String = ClaudeCodeCommand.shell, arguments: [String] = ClaudeCodeCommand.arguments,
         directory: URL = ClaudeCodeCommand.directory, environment: [String: String]? = nil) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        if let environment { process.environment = environment }
        process.standardInput = input
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        // Writing to a process that has gone would otherwise kill Kore.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.received(data) } }
        }
        errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.logged(data) } }
        }
        try process.run()
        Self.running[ObjectIdentifier(self)] = process
        rest()
    }

    /// Sends one message and streams the answer to it. `history` is what the process knows once the
    /// message has arrived, `id` the exchange being asked.
    func send(_ message: Data, history: [UUID] = [], id: UUID = UUID()) -> AsyncThrowingStream<AnswerChunk, Error> {
        AsyncThrowingStream { continuation in
            guard isAlive else {
                continuation.finish(throwing: ClaudeCodeError.exited(errorTail))
                return
            }
            idle?.cancel()
            parser.beginTurn()
            answering = history + [id]
            turn = continuation
            let handle = input.fileHandleForWriting
            // The image is larger than the pipe, so this blocks until the process reads it.
            writer.async { try? handle.write(contentsOf: message) }
        }
    }

    func terminate() {
        guard !ended else { return }
        ended = true
        idle?.cancel()
        Self.stop(process)
        Self.running[ObjectIdentifier(self)] = nil
        turn?.finish(throwing: CancellationError())
        turn = nil
    }

    static func terminateAll() {
        running.values.forEach { if $0.isRunning { $0.terminate() } }
        running = [:]
    }

    /// SIGKILL follows if it does not go, for a shell setup that ignores SIGTERM.
    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    private func received(_ data: Data) {
        guard !ended else { return }
        if data.isEmpty {
            turn?.finish(throwing: ClaudeCodeError.exited(errorTail))
            turn = nil
            terminate()
            return
        }
        for line in buffer.add(data) {
            let (chunks, end) = parser.read(line)
            guard let turn else { continue }
            chunks.forEach { turn.yield($0) }
            guard let end else { continue }
            self.turn = nil
            switch end {
            case .done:
                answered = answering
                turn.finish()
            case .failed(let error): turn.finish(throwing: error)
            }
            rest()
        }
    }

    private func logged(_ data: Data) {
        errorTail = String((errorTail + String(decoding: data, as: UTF8.self)).suffix(300))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Ends the process if no question follows for a while.
    private func rest() {
        idle?.cancel()
        idle = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.idleLimit)
            if !Task.isCancelled { self?.terminate() }
        }
    }
}
