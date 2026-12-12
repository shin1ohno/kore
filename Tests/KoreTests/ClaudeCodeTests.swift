import XCTest
import AppKit
@testable import Kore

final class ClaudeCodeTests: XCTestCase {
    private func read(_ lines: [String]) -> (chunks: [AnswerChunk], end: ClaudeCodeParser.End?) {
        var parser = ClaudeCodeParser()
        var chunks: [AnswerChunk] = []
        var end: ClaudeCodeParser.End?
        for line in lines {
            let step = parser.read(line)
            chunks += step.chunks
            end = step.end ?? end
        }
        return (chunks, end)
    }

    private func delta(_ text: String) -> String {
        #"{"type":"stream_event","parent_tool_use_id":null,"event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"\#(text)"}}}"#
    }

    private func start(_ type: String, name: String = "") -> String {
        #"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"\#(type)","name":"\#(name)"}}}"#
    }

    func testTextAroundAToolUse() {
        let out = read([
            #"{"type":"system","subtype":"init","session_id":"s1","mcp_servers":[{"name":"claude.ai Gmail","status":"connected"}]}"#,
            start("text"), delta("調べます"),
            start("tool_use", name: "mcp__claude_ai_Google_Calendar__list_events"),
            start("text"), delta("予定は 2 件です"),
            #"{"type":"result","subtype":"success","is_error":false,"result":"予定は 2 件です","permission_denials":[]}"#,
        ])
        XCTAssertEqual(out.chunks, [.append("調べます"), .activity("Google Calendar を使っています…"),
                                    .append("\n\n"), .append("予定は 2 件です")])
        XCTAssertEqual(out.end, .done)
    }

    func testDeniedOperationNamesItAndHowToContinue() {
        let out = read([
            #"{"type":"system","subtype":"init","session_id":"abc","mcp_servers":[]}"#,
            delta("できませんでした"),
            #"{"type":"result","subtype":"success","is_error":false,"result":"x","permission_denials":[{"tool_name":"Bash"},{"tool_name":"Bash"}]}"#,
        ])
        guard case .notice(let note)? = out.chunks.last else { return XCTFail("no notice") }
        XCTAssertTrue(note.hasPrefix("接続ツールは読み込まれていません。\n許可されなかった操作: Bash\n"))
        XCTAssertTrue(note.hasSuffix("claude --resume abc"))
    }

    func testLoggedOutAndOtherErrors() {
        let loggedOut = read([#"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in · Please run /login"}"#])
        XCTAssertEqual(loggedOut.end, .failed(.notLoggedIn))
        let other = read([#"{"type":"result","subtype":"error_during_execution","is_error":true}"#])
        XCTAssertEqual(other.end, .failed(.failed("error_during_execution")))
    }

    func testIgnoresShellNoiseAndSubagents() {
        let out = read([
            "Welcome to zsh!",
            #"{"type":"stream_event","parent_tool_use_id":"t1","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"inner"}}}"#,
        ])
        XCTAssertEqual(out.chunks, [])
        XCTAssertNil(out.end)
    }

    func testLineBufferWaitsForTheWholeLine() {
        var buffer = LineBuffer()
        let bytes = Data("あい\nう\n".utf8)
        XCTAssertEqual(buffer.add(bytes.prefix(4)), [])
        XCTAssertEqual(buffer.add(bytes.dropFirst(4)), ["あい", "う"])
    }

    func testLeavesPermissionsAndModelToTheUsersSettings() {
        let arguments = ClaudeCodeCommand.arguments
        for flag in ["--model", "--permission-mode", "--allowedTools", "--setting-sources", "--strict-mcp-config",
                     "--dangerously-skip-permissions", "--no-session-persistence"] {
            XCTAssertFalse(arguments.contains(flag), flag)
        }
        XCTAssertTrue(arguments.contains("--permission-prompts"))
    }

    @MainActor
    func testSessionStreamsFromAProcessAndReportsItsExit() async throws {
        let reply = #"{"type":"result","subtype":"success","is_error":false,"result":"ok"}"#
        let session = try ClaudeCodeSession(
            executable: "/bin/sh", arguments: ["-c", "read line; echo '\(reply)'; read line; echo gone >&2"],
            directory: FileManager.default.temporaryDirectory)
        var chunks: [AnswerChunk] = []
        for try await chunk in session.send(Data("1\n".utf8)) { chunks.append(chunk) }
        XCTAssertEqual(chunks, [.append("ok")])
        do {
            for try await _ in session.send(Data("2\n".utf8)) {}
            XCTFail("expected an error")
        } catch {
            guard case ClaudeCodeError.exited = error else { return XCTFail("\(error)") }
        }
        XCTAssertFalse(session.isAlive)
    }

    @MainActor
    func testRemembersTheHistoryItWasStartedWith() async throws {
        let reply = #"{"type":"result","subtype":"success","is_error":false,"result":"ok"}"#
        let session = try ClaudeCodeSession(executable: "/bin/sh", arguments: ["-c", "read line; echo '\(reply)'; sleep 5"],
                                            directory: FileManager.default.temporaryDirectory)
        defer { session.terminate() }
        let earlier = UUID(), asked = UUID()
        for try await _ in session.send(Data("1\n".utf8), history: [earlier], id: asked) {}
        XCTAssertEqual(session.answered, [earlier, asked])
    }

    /// 止める right after sending, while the shell is still reading its startup files.
    @MainActor
    func testStoppingDuringStartupNeverReachesClaude() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let marker = dir.appendingPathComponent("acted")
        let claude = dir.appendingPathComponent("claude")
        try "#!/bin/sh\nread line && echo \"$line\" > '\(marker.path)'\n".write(to: claude, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: claude.path)
        try "sleep 1\nexport PATH='\(dir.path)':$PATH\n"
            .write(to: dir.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
        let environment = ["ZDOTDIR": dir.path, "HOME": dir.path, "PATH": "/usr/bin:/bin"]

        let session = try ClaudeCodeSession(directory: dir, environment: environment)
        _ = session.send(Data("send the email\n".utf8))
        try await Task.sleep(for: .milliseconds(300))
        session.terminate()
        try await Task.sleep(for: .seconds(5))
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    /// The same fake, left alone, does receive it.
    @MainActor
    func testLaunchScriptReachesClaudeFromZshrcPath() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let claude = dir.appendingPathComponent("claude")
        let reply = #"{"type":"result","subtype":"success","is_error":false,"result":"ok"}"#
        try "#!/bin/sh\nread line; echo '\(reply)'\n".write(to: claude, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: claude.path)
        try "export PATH='\(dir.path)':$PATH\n".write(to: dir.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
        let session = try ClaudeCodeSession(
            directory: dir, environment: ["ZDOTDIR": dir.path, "HOME": dir.path, "PATH": "/usr/bin:/bin"])
        defer { session.terminate() }
        var chunks: [AnswerChunk] = []
        for try await chunk in session.send(Data("1\n".utf8)) { chunks.append(chunk) }
        XCTAssertEqual(chunks, [.append("ok")])
    }

    /// Runs against the real Claude Code on this Mac: KORE_LIVE_CLAUDE_CODE=1 swift test.
    @MainActor
    func testLiveImageQuestionAndFollowUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["KORE_LIVE_CLAUDE_CODE"] == "1")
        let image = NSImage(size: CGSize(width: 16, height: 16), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let png = try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        let session = try ClaudeCodeSession()
        defer { session.terminate() }
        var chunks: [AnswerChunk] = []
        let first = try ClaudeCodeCommand.message(text: "What color is this image? One English word.", png: png)
        for try await chunk in session.send(first) { chunks.append(chunk) }
        XCTAssertTrue(text(chunks).lowercased().contains("red"), "\(chunks)")
        XCTAssertFalse(chunks.contains(.notice("接続ツールは読み込まれていません。")))
        chunks = []
        let next = try ClaudeCodeCommand.message(text: "Repeat that word.", png: nil)
        for try await chunk in session.send(next) { chunks.append(chunk) }
        XCTAssertTrue(text(chunks).lowercased().contains("red"), "\(chunks)")
    }

    private func text(_ chunks: [AnswerChunk]) -> String {
        chunks.map { if case .append(let t) = $0 { return t } else { return "" } }.joined()
    }
}
