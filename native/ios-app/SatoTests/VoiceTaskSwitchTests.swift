import XCTest
@testable import Sato

final class VoiceTaskSwitchTests: XCTestCase {
    private var tracker = VoiceGoalTracker()
    private var contacts = VoiceTaskContacts()
    private let suite = "Sato.switch.tests." + UUID().uuidString
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private let notes = "app: Notes   read: now\nelements (1):\n 1 Button \"新建备忘录\" [10,150,70,60]"
    private let clock = "app: Clock   read: now\nelements (1):\n 1 Button \"计时器\" [10,150,70,60]"
    private let tap = #"{"actions":[{"tap":1}]}"#

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    @discardableResult
    private func say(_ text: String, id: String = UUID().uuidString,
                     source: VoiceUtteranceSource = .ownerMicrophone) -> VoiceUtteranceRecord {
        let record = tracker.ingestCompleteUtterance(text: text, itemID: id, delegationID: nil, source: source, at: Date())
        contacts.apply(record, defaults: defaults)
        return record
    }

    private func allowed(_ id: String, _ tool: String, _ args: String = "{}", as record: VoiceUtteranceRecord? = nil) -> Bool {
        let proposal = VoiceToolProposal(call: VoiceCall(id: id, name: tool, arguments: args, session: 1),
                                         goalID: record?.goalID ?? tracker.activeGoal?.id,
                                         goalRevision: record?.revision ?? tracker.activeGoal?.revision,
                                         source: .ownerMicrophone)
        if case .allow = tracker.admit(proposal, session: 1, contactLookup: contacts.current) { return true }
        return false
    }

    private func read(_ output: String) {
        let id = UUID().uuidString
        XCTAssertTrue(allowed(id, "look"))
        tracker.recordStepFinished(callID: id, state: .done, output: output)
    }

    func testTwoInterruptionsReturnInReverseOrderOnlyAtOwnersRequest() throws {
        let first = say("打开备忘录，写周五，先别发送")
        let second = say("插个队，打开计算器")
        let third = say("先帮我打开时钟")
        XCTAssertEqual(tracker.parked, [first.goalID, second.goalID].compactMap { $0 })
        XCTAssertEqual(tracker.activeGoal?.latestUtterance, "打开时钟")
        XCTAssertEqual(say("继续").goalID, third.goalID)
        XCTAssertNotNil(say("插个队，打开设置").taskChange)
        XCTAssertNotNil(tracker.switchRefusal)
        XCTAssertEqual(tracker.activeGoal?.id, third.goalID)
        XCTAssertFalse(allowed("overflow", "do", tap))
        let back = say("回到上一个任务", id: "back")
        XCTAssertEqual(back.goalID, second.goalID)
        XCTAssertEqual(back.revision, 2)
        XCTAssertEqual(tracker.activeGoal?.latestUtterance, "打开计算器")
        XCTAssertNil(say("回到上一个任务", id: "back").taskChange)
        XCTAssertEqual(tracker.parked.count, 1)
        XCTAssertFalse(allowed("old", "look", as: third))
        XCTAssertEqual(say("繼續上一個任務").goalID, first.goalID)
        XCTAssertEqual(tracker.activeGoal?.forbidsSend, true)
        XCTAssertTrue(tracker.parked.isEmpty)
        let note = try XCTUnwrap(tracker.switchReadNote)
        XCTAssertTrue(note.contains("周五"))
        XCTAssertTrue(note.contains("do not send"))
        XCTAssertLessThanOrEqual(note.utf8.count, VoiceGoalTracker.noteByteLimit)
        say("回到上一个任务")
        XCTAssertNotNil(tracker.switchRefusal)
        XCTAssertEqual(tracker.activeGoal?.id, first.goalID)
    }

    func testOldOrPartialEvidenceCannotUnlockAnotherApp() throws {
        let first = say("打开备忘录")
        XCTAssertTrue(allowed("slowRead", "look"))
        say("插个队，打开时钟")
        XCTAssertFalse(allowed("stale", "do", tap, as: first))
        say("回到上一个任务")
        tracker.recordStepFinished(callID: "slowRead", state: .done, output: notes)
        XCTAssertNil(tracker.activeGoal?.observedScreen.app)
        XCTAssertFalse(allowed("staleRead", "look", as: first))
        for text in ["read: failed", "app: Notes\nelements: none changed", "app: Notes   read: now", "elements (1):\n 1 Button \"New\""] {
            read(text)
            XCTAssertFalse(allowed("unsafe", "do", tap))
        }
        read(clock)
        XCTAssertFalse(allowed("other", "do", tap))
        XCTAssertFalse(allowed("wrong", "open_app", #"{"app":"时钟"}"#))
        XCTAssertFalse(allowed("batch", "do", #"{"actions":[{"launch":"com.apple.mobilenotes"},{"tap":1}]}"#))
        XCTAssertFalse(allowed("mixed", "do", #"{"actions":[{"launch":"com.apple.mobilenotes","tap":1}]}"#))
        XCTAssertFalse(allowed("deep", "open_app", #"{"app":"备忘录","page":"new"}"#))
        XCTAssertTrue(allowed("return", "open_app", #"{"app":"备忘录"}"#))
        tracker.recordStepFinished(callID: "return", state: .done, output: notes)
        XCTAssertFalse(allowed("noRead", "do", tap))
        read(notes)
        XCTAssertNil(tracker.switchReadNote)
        XCTAssertTrue(allowed("current", "do", tap))
    }

    func testInterruptedWriteRemainsUncertainAndCannotBeReplayed() {
        say("打开备忘录，写下明天见")
        let type = #"{"actions":[{"type":"明天见"}]}"#
        XCTAssertTrue(allowed("write", "do", type))
        say("插个队，打开时钟")
        tracker.recordStepFinished(callID: "write", state: .failed, output: "Step interrupted.")
        say("回到上一个任务")
        XCTAssertEqual(tracker.activeGoal?.steps.first?.outcome, .unknown)
        read(notes)
        XCTAssertFalse(allowed("repeat", "do", type))
    }

    func testContactAndDraftPolicyBelongOnlyToOriginalTask() throws {
        let start = say("打开微信给老婆发消息说晚安，先别发送")
        XCTAssertEqual(say("她的微信备注是Mia 陈").goalID, start.goalID)
        let screen = "app: WeChat   read: now\nelements (2):\n 1 NavigationBar \"Mia 陈\" [0,41,390,43]\n 2 TextView \"\" [44,660,220,44]"
        contacts.current?.observe(screen)
        let id = try XCTUnwrap(contacts.current?.id)
        XCTAssertEqual(contacts.current?.stage, .chat)
        say("插个队，微信找妈妈")
        XCTAssertEqual(contacts.current?.spoken, "妈妈")
        say("回到上一个任务")
        var lookup = try XCTUnwrap(contacts.current)
        XCTAssertNotEqual(lookup.id, id)
        XCTAssertEqual(lookup.terms, ["Mia 陈"])
        XCTAssertEqual(tracker.activeGoal?.forbidsSend, true)
        XCTAssertEqual(tracker.activeGoal?.returningToApp, "com.tencent.xin")
        XCTAssertTrue(try XCTUnwrap(tracker.switchReadNote).contains("晚安"))
        XCTAssertTrue(lookup.draftOnly)
        XCTAssertEqual(lookup.stage, .launch)
        XCTAssertNotNil(lookup.refusal(tool: "do", arguments: #"{"actions":[{"type":"晚安"}]}"#))
        lookup.observe(screen)
        XCTAssertEqual(lookup.stage, .chat)
    }

    func testOnlyFinalOwnerCommandsCanSwitchAndCancellationDropsStack() {
        let task = say("打开备忘录")
        for source in [VoiceUtteranceSource.bystander, .appAudio, .quotedText, .screenReader] {
            XCTAssertNil(say("插个队，打开时钟", source: source).taskChange)
        }
        tracker.ingestPartialUtterance(text: "插个队，打开时钟", itemID: "p", source: .ownerMicrophone, replace: true)
        XCTAssertTrue(tracker.parked.isEmpty)
        XCTAssertEqual(tracker.activeGoal?.id, task.goalID)
        for words in ["在备忘录写“回到上一个任务”", "不要回到上一个任务", "插个队", "先帮我写完", "回到上一个任务吗？", "插个队，别动"] {
            XCTAssertNil(VoiceTaskCue(words), words)
        }
        tracker.setPendingOnDeviceApproval(id: "a", reason: "send")
        say("插个队，打开时钟", id: "p")
        XCTAssertNotNil(tracker.switchRefusal)
        XCTAssertTrue(tracker.parked.isEmpty)
        tracker.clearPendingOnDeviceApproval(id: "a")
        say("插个队，打开时钟")
        XCTAssertEqual(tracker.parked.count, 1)
        say("别做了")
        XCTAssertTrue(tracker.parked.isEmpty)
        say("回到上一个任务")
        XCTAssertNotNil(tracker.switchRefusal)
        XCTAssertTrue(tracker.activeGoal?.stopped == true)
    }

    func testProvisionalTranscriptAndConversationEndCannotReviveOldWork() {
        tracker.ingestPartialUtterance(text: "回到上一个", itemID: "p", source: .ownerMicrophone, replace: true)
        _ = tracker.resolveBinding(delegationID: nil, responseID: nil, speechItemID: "p", defaultSource: .ownerMicrophone)
        say("回到上一个任务", id: "p")
        XCTAssertNotNil(tracker.switchRefusal)
        say("打开备忘录")
        say("插个队，打开时钟")
        XCTAssertEqual(tracker.parked.count, 1)
        tracker.conversationStopped()
        XCTAssertTrue(tracker.parked.isEmpty)
        say("回到上一个任务")
        XCTAssertNotNil(tracker.switchRefusal)
    }

    @MainActor
    func testLateToolFromRetiredBackendTurnIsDeclined() async {
        let stream = VoiceToolStream()
        XCTAssertTrue(stream.accept(id: "1", turn: "old"))
        stream.retireTask()
        XCTAssertFalse(stream.accept(id: "2", turn: "old"))
        XCTAssertTrue(stream.accept(id: "2", turn: "current"))
    }
}
