import XCTest
@testable import Kore

@MainActor
private final class FakeExecutor: ActionExecutor {
    var ran: [AssistantAction] = []
    var failure: Error?
    func destination(for action: AssistantAction) async throws -> String? { "Work" }
    func run(_ action: AssistantAction) async throws {
        if let failure { throw failure }
        ran.append(action)
    }
    func events(from start: Date, to end: Date) async throws -> [String] { ["a", "b"] }
}

@MainActor
final class AssistantActionsTests: XCTestCase {
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private let action = AssistantAction.reminder(title: "call", notes: "", due: nil)

    private func date(_ text: String) -> Date { ActionInput.date(text, timeZone: tokyo)! }

    private func broker(_ fake: FakeExecutor, approve: Bool?) -> (ActionBroker, () -> [String]) {
        let broker = ActionBroker(executor: fake)
        var records: [String] = []
        broker.onRecord = { records.append($0) }
        broker.onPending = { [weak broker] pending in
            if pending != nil, let approve { Task { @MainActor in broker?.answer(approve) } }
        }
        return (broker, { records })
    }

    func testOnlyWhatTheQuestionAsksForIsOffered() {
        let cases: [(String, Set<ActionIntent>)] = [
            ("これを明日の10時にリマインドして", [.reminder]),
            ("やることに追加して", [.reminder]),
            ("この打ち合わせを予定に入れて", [.addEvent]),
            ("12/18の予定は空いてる？", [.listEvents]),
            ("返信の下書きを書いて", [.draft]),
            ("詳細のページを開いて", [.openURL]),
            ("この打ち合わせは何時から？", []),
            ("要約して", []),
        ]
        for (question, expected) in cases {
            XCTAssertEqual(ActionIntent.detect(question), expected, question)
        }
    }

    func testDatesAreStrictAndGregorian() {
        let parsed = ActionInput.date("2026-12-14 10:00", timeZone: tokyo)
        XCTAssertEqual(parsed.map { ActionInput.shown($0, timeZone: tokyo) }, "2026年12月14日(月) 10:00")
        for text in ["2026-02-30 10:00", "tomorrow", "2026-12-14", "26-12-14 10:00", ""] {
            XCTAssertNil(ActionInput.date(text, timeZone: tokyo), text)
        }
    }

    func testTheDayTheQuestionNamesIsWorkedOut() {
        // A Sunday.
        let now = date("2026-12-13 18:00")
        let cases: [(String, String?)] = [
            ("明日の10時", "2026-12-14"), ("明後日", "2026-12-15"), ("来週水曜15時", "2026-12-16"),
            ("来週の水曜日", "2026-12-16"), ("次の火曜", "2026-12-15"), ("今週の金曜", nil), ("今週の日曜", "2026-12-13"),
            ("金曜に", "2026-12-18"), ("日曜", "2026-12-13"), ("次の日曜", "2026-12-20"),
            ("12/18の予定", "2026-12-18"), ("1月5日", "2027-01-05"),
            ("2/30", nil), ("明日か金曜", nil), ("要約して", nil),
        ]
        for (question, expected) in cases {
            let day = ActionInput.namedDay(in: question, now: now, timeZone: tokyo)
            XCTAssertEqual(day.map { String(ActionInput.day($0, timeZone: tokyo).prefix(10)) }, expected, question)
        }
    }

    func testWhatTheUserTypedWinsOverTheModelsDate() {
        let now = date("2026-12-13 18:00")
        let chosen = date("2026-12-18 14:00")
        let cases = [("明日の10時に", "2026-12-14 10:00"), ("明日", "2026-12-14 14:00"), ("午後3時半に", "2026-12-18 15:30"),
                     ("１７時から", "2026-12-18 17:00"), ("9:15に", "2026-12-18 09:15"), ("2時間後", "2026-12-18 14:00"),
                     ("これを入れて", "2026-12-18 14:00")]
        for (question, expected) in cases {
            XCTAssertEqual(ActionInput.corrected(chosen, question: question, now: now, timeZone: tokyo),
                           date(expected), question)
        }
    }

    func testABareHourKeepsTheModelsHalfOfTheDay() {
        let now = date("2026-12-13 18:00")
        let cases = [("3時に", "2026-12-18 15:00", "2026-12-18 15:00"), ("8時に", "2026-12-18 20:00", "2026-12-18 20:00"),
                     ("3時に", "2026-12-18 10:00", "2026-12-18 15:00"), ("9時に", "2026-12-18 14:00", "2026-12-18 09:00"),
                     ("夜8時に", "2026-12-18 08:00", "2026-12-18 20:00"), ("午前12時に", "2026-12-18 12:00", "2026-12-18 00:00"),
                     ("朝の7時に", "2026-12-18 19:00", "2026-12-18 07:00")]
        for (question, chosen, expected) in cases {
            XCTAssertEqual(ActionInput.corrected(date(chosen), question: question, now: now, timeZone: tokyo),
                           date(expected), "\(question) \(chosen)")
        }
    }

    func testAskingAboutATaskOffersNoReminder() {
        XCTAssertEqual(ActionIntent.detect("このタスクの担当は誰？"), [])
        XCTAssertEqual(ActionIntent.detect("タスクに追加して"), [.reminder])
    }

    func testBlankLinesInNotesCannotPushFieldsAway() {
        XCTAssertEqual(ActionInput.clean("a\n\n \n\nb", limit: 100, multiline: true), "a\nb")
    }

    func testASecondGoAtAQuestionAddsNothingMore() async {
        let fake = FakeExecutor()
        let (broker, _) = broker(fake, approve: true)

        broker.beginQuestion("remind me")
        _ = await broker.request(action)
        broker.beginRetry()
        let retried = await broker.request(.reminder(title: "call again", notes: "", due: nil))
        broker.beginQuestion("remind me")
        let askedAgain = await broker.request(.reminder(title: "call once more", notes: "", due: nil))

        XCTAssertTrue(retried.contains("already added"))
        XCTAssertTrue(askedAgain.contains("already added"))
        XCTAssertEqual(fake.ran, [action])
    }

    func testOnlyPlainHTTPSAddressesAreAccepted() {
        XCTAssertNotNil(ActionInput.url("https://example.com/a?b=1"))
        for text in ["http://example.com", "file:///etc/passwd", "https://google.com@evil.example/", "https://",
                     "https://a.example/ b", "https://a.example/\u{202E}gpj", "javascript:alert(1)"] {
            XCTAssertNil(ActionInput.url(text), text)
        }
    }

    func testAddressesAreFoundInText() {
        XCTAssertEqual(ActionInput.addresses(in: "詳細は https://example.com/a。https://example.com/a. と http://x.y"),
                       ["https://example.com/a"])
    }

    func testAnAddressHasToBeWrittenWhereTheModelSawIt() {
        let shown = "詳細は https://example.com/agenda。\nhttps://example.org/a?x=1 もあります"
        XCTAssertTrue(ActionInput.appears("https://example.com/agenda", in: shown))
        XCTAssertTrue(ActionInput.appears("https://example.org/a?x=1", in: shown))
        for address in ["https://example.com", "https://example.com/agenda?d=secret", "https://example.org/a",
                        "https://evil.example/"] {
            XCTAssertFalse(ActionInput.appears(address, in: shown), address)
        }
    }

    func testControlAndDirectionCharactersAreRemoved() {
        XCTAssertEqual(ActionInput.clean(" a\u{202E}b\u{0007}\nc ", limit: 10), "ab c")
        XCTAssertEqual(ActionInput.clean("a\nb", limit: 10, multiline: true), "a\nb")
        XCTAssertEqual(ActionInput.clean("abcdef", limit: 3), "abc")
    }

    func testApprovedActionRunsOnceEvenWhenAskedAgain() async {
        let fake = FakeExecutor()
        let (broker, records) = broker(fake, approve: true)

        let first = await broker.request(action)
        broker.beginQuestion("next")
        let second = await broker.request(action)

        XCTAssertEqual(first, "Done.")
        XCTAssertTrue(second.contains("already"))
        XCTAssertEqual(fake.ran, [action])
        XCTAssertEqual(records(), ["リマインダーを追加しました: call"])
    }

    func testAPageCanBeOpenedAgainForALaterQuestion() async {
        let fake = FakeExecutor()
        let (broker, _) = broker(fake, approve: true)
        let open = AssistantAction.open(URL(string: "https://example.com")!)

        _ = await broker.request(open)
        broker.beginQuestion("next")
        _ = await broker.request(open)

        XCTAssertEqual(fake.ran, [open, open])
    }

    func testAfterARefusalNothingElseIsAskedForThatQuestion() async {
        let fake = FakeExecutor()
        let (broker, _) = broker(fake, approve: false)

        _ = await broker.request(action)
        let next = await broker.request(.reminder(title: "other", notes: "", due: nil))

        XCTAssertTrue(next.contains("declined"))
        XCTAssertEqual(fake.ran, [])
    }

    func testStoppingWithdrawsTheQuestionAndRunsNothing() async {
        let fake = FakeExecutor()
        let broker = ActionBroker(executor: fake)
        var shown: [PendingAction?] = []
        broker.onPending = { [weak broker] pending in
            shown.append(pending)
            if pending != nil { Task { @MainActor in broker?.cancel() } }
        }

        let result = await broker.request(action)

        XCTAssertTrue(result.contains("stopped"))
        XCTAssertEqual(shown, [PendingAction(action: action, destination: "Work"), nil])
        XCTAssertEqual(fake.ran, [])
    }

    func testAFailedActionCanBeTriedAgain() async {
        let fake = FakeExecutor()
        fake.failure = ActionError.notOpened
        let (broker, records) = broker(fake, approve: true)

        let failed = await broker.request(action)
        fake.failure = nil
        let again = await broker.request(action)

        XCTAssertTrue(failed.hasPrefix("It failed"))
        XCTAssertEqual(again, "Done.")
        XCTAssertEqual(records().count, 2)
    }

    func testASecondAttemptDoesNotRepeatADraft() {
        let broker = ActionBroker(executor: FakeExecutor())
        var drafts: [String] = []
        broker.onDraft = { drafts.append($0) }

        _ = broker.draft("hello")
        _ = broker.draft("hello")

        XCTAssertEqual(drafts, ["hello"])
    }

    func testReadingTheCalendarIsRememberedForTheQuestion() async {
        let (broker, records) = broker(FakeExecutor(), approve: nil)

        let result = await broker.events(from: Date(), to: Date())

        XCTAssertTrue(broker.calendarWasRead)
        XCTAssertTrue(result.hasSuffix("a\nb"))
        XCTAssertEqual(records(), ["予定を読みました（2 件）"])
        broker.beginQuestion("next")
        XCTAssertFalse(broker.calendarWasRead)
    }

    func testTheCardShowsEveryFieldThatWillBeSaved() {
        let start = date("2026-12-14 10:00")
        let pending = PendingAction(action: .event(title: "review", start: start, end: start.addingTimeInterval(3600),
                                                   notes: "room 1"), destination: "Work")

        XCTAssertEqual(pending.rows(timeZone: tokyo).map(\.text),
                       ["review", "2026年12月14日(月) 10:00", "2026年12月14日(月) 11:00", "Work", "room 1"])
    }

    func testWhatWasDoneStaysAfterAskingAgainAndGoesIntoLaterTurns() {
        let snapshot = ElementSnapshot(appName: "App", role: "AXButton", frame: .zero)
        var conversation = Conversation(snapshot: snapshot, png: nil)
        let first = conversation.ask("remind me", model: .appleOnDevice)!
        conversation.record("done")
        conversation.stop(first)
        let again = conversation.retry(with: .appleOnDevice)!
        XCTAssertEqual(conversation.exchanges.last?.records, ["done"])
        conversation.finish(again)
        conversation.ask("next", model: .appleOnDevice)
        XCTAssertEqual(conversation.turns().map(\.role), [.user, .assistant, .user])
        XCTAssertEqual(conversation.turns()[1].text, "（done）")
    }
}
