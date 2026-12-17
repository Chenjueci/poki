import XCTest
@testable import Sato

final class PersonalCommandTests: XCTestCase {
    private let suite = "Sato.contacts.tests." + UUID().uuidString
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private let start = "app: WeChat (com.tencent.xin)   read: now\nelements (1):\n 3 Button \"搜索\" [10,145,300,40]"
    private let search = "app: WeChat   read: now\nelements (1):\n 6 SearchField \"搜索\" [12,60,300,40]"
    private func results(_ name: String, second: String? = nil) -> String {
        search + "\n 7 Cell \"\(name)\" [18,180,300,55]" + (second.map { "\n 8 Cell \"\($0)\" [18,240,300,55]" } ?? "")
    }
    private func chat(_ name: String) -> String {
        "app: WeChat   read: now\nelements (3):\n 2 NavigationBar \"\(name)\" [0,45,390,44]\n 3 TextView \"\" [45,680,250,46]\n 4 Button \"发送\" [300,680,64,46]"
    }
    private let send = #"{"actions":[{"tap":4}]}"#
    private let pick = #"{"actions":[{"tap":7}]}"#

    func testChangingRecognitionHypothesesCanOnlyPrepareReads() {
        var turn = VoiceFastTurn()
        XCTAssertFalse(turn.append("open the", itemID: "a", replacing: true, confidence: 0.3))
        XCTAssertTrue(turn.append("open the clock", itemID: "a", replacing: true, confidence: 0.97))
        XCTAssertFalse(turn.append("do not open the clock", itemID: "a", replacing: true, confidence: 0.99))
        XCTAssertTrue(turn.discardPreparation)
        XCTAssertNil(turn.finish("do not open the clock", itemID: "a", eligible: true))
        XCTAssertTrue(turn.append("麻烦帮我打开", itemID: "b"))
        XCTAssertFalse(turn.append("微信，不对", itemID: "b"))
        XCTAssertTrue(turn.discardPreparation)
        XCTAssertNil(turn.navigationID)
    }

    func testConversationalControlsAndVariations() {
        let groups: [(VoiceTurnIntent, [String])] = [
            (.pauseActions, ["请你暂时别操作手机", "先别碰我的手机", "麻烦你先等一下", "暫時不要動螢幕"]),
            (.resumeActions, ["咱们接着弄吧", "我们现在继续操作", "接着刚才的做", "请你接着做下去"]),
            (.quietOnly, ["先别念给我听", "暂时不要再朗读出来", "别读出声", "请不要说给我听"]),
            (.cancelTask, ["这件事不用做了", "这个任务就不要再执行了", "刚才的工作不必处理了", "这件事情不用办了"]),
            (.progressQuery, ["现在忙到哪一步啦", "你目前已经处理到哪了？", "现在进展到哪个环节了", "给我讲一下目前的进展"])
        ]
        for (expected, phrases) in groups {
            for phrase in phrases {
                XCTAssertEqual(VoiceBehaviorClassifier.classify(text: phrase), expected, phrase)
                XCTAssertEqual(VoiceBehaviorClassifier.classify(text: phrase, source: .appPlayback), .nonOwner(.appPlayback))
                XCTAssertEqual(VoiceBehaviorClassifier.classify(text: "帮我跟她说“" + phrase + "”"), .command)
            }
        }
        XCTAssertTrue(PersonalCommands.observationOnly("请你暂时别操作手机"))
        XCTAssertTrue(VoiceTaskRelationClassifier.isStopUtterance("这件事不用做了"))
    }

    func testConversationalControlsNeverResumeFromQuestionsOrDictation() {
        for text in ["继续？", "继续操作？", "resume?", "咱们接着弄吗？", "咱们接着弄？", "不要继续操作", "只有我说继续操作才能继续", "在微信输入现在忙到哪一步啦",
                     "帮我打开微信给老婆发消息说这件事不用做了", "「暂时别碰手机」", "读出屏幕里的“接着做”", "请先不要再说这件事不用做了"] {
            XCTAssertEqual(VoiceBehaviorClassifier.classify(text: text), .command, text)
        }
    }

    func testOwnerSpeechAndSpokenCorrections() {
        let good: [(String, VoiceNavigation)] = [
            ("麻烦你，帮我把计算器打开一下吧。", .calculator), ("請幫我打開時鐘", .clock),
            ("请帮我往下翻一页，谢谢", .down), ("再往上翻一页", .up), ("帮我回到桌面", .home),
            ("打开时钟，不对，改成计算器", .calculator), ("别打开计算器，打开时钟", .clock),
            ("往上翻，说错了，往下翻", .down), ("Please open the clock.", .clock)
        ]
        for (text, expected) in good {
            XCTAssertEqual(VoiceNavigation(text), expected, text)
            XCTAssertFalse(PersonalCommands.observationOnly(text), text)
        }
        for text in ["请不要打开时钟", "打开时钟还是计算器", "怎么打开时钟", "帮我打开时钟吗？", "「打开时钟」",
                     "告诉她打开计算器", "打开时钟，然后打开计算器", "打开计算器，不对，关闭所有闹钟", "打开时钟，算了"] {
            XCTAssertNil(VoiceNavigation(text), text)
        }
        XCTAssertEqual(VoiceBehaviorClassifier.classify(text: "打开时钟，算了"), .cancelTask)
        XCTAssertEqual(VoiceBehaviorClassifier.classify(text: "麻烦先暂停操作"), .pauseActions)
        XCTAssertEqual(VoiceBehaviorClassifier.classify(text: "接着刚才的做"), .resumeActions)
        XCTAssertEqual(VoiceBehaviorClassifier.classify(text: "请停止播报"), .quietOnly)
        XCTAssertEqual(VoiceBehaviorClassifier.classify(text: "请停止播报", source: .appPlayback), .nonOwner(.appPlayback))
    }

    func testReadOnlyRequestBlocksBackendInputButAllowsLook() {
        for text in ["先别打开计算器", "只看屏幕不要操作", "怎么打开计算器？", "请不要向下滚动", "打开时钟还是计算器？"] {
            var tracker = VoiceGoalTracker()
            let record = tracker.ingestCompleteUtterance(text: text, itemID: "u", delegationID: nil, source: .ownerMicrophone, at: .now)
            func tool(_ name: String) -> VoiceToolProposal {
                VoiceToolProposal(call: VoiceCall(id: name, name: name, arguments: VoiceNavigation.calculator.arguments, session: 1),
                                  goalID: record.goalID, goalRevision: record.revision, source: .ownerMicrophone)
            }
            guard case .allow = tracker.admit(tool("look"), session: 1) else { return XCTFail(text) }
            guard case .deny(_, .forbiddenByConstraint, _, _) = tracker.admit(tool("do"), session: 1) else { return XCTFail(text) }
        }
    }

    func testDraftSurvivesSupplementAndPermissionQuestion() {
        var tracker = VoiceGoalTracker()
        for text in ["给老婆发个微信说今晚回来，等我确认再发", "再补一句明天休息", "现在可以发送吗？"] {
            _ = tracker.ingestCompleteUtterance(text: text, itemID: text, delegationID: nil, source: .ownerMicrophone, at: .now)
            XCTAssertEqual(tracker.activeGoal?.forbidsSend, true, text)
        }
    }

    func testRelationshipPhrasesAndLiteralMessages() throws {
        for (text, id) in [("打开微信给老婆发消息", "partnerF"), ("微信发条消息给老婆", "partnerF"), ("麻烦你帮我用微信给我女朋友发条消息", "partnerF"),
                           ("给我媳妇发个微信", "partnerF"), ("打開微信，給老婆發訊息", "partnerF"),
                           ("帮我在微信里找一下我妈妈", "mother"), ("微信联系我爸", "father"), ("微信找老板", "boss"),
                           ("请帮我打开微信给老公发消息", "partnerM"), ("打开微信给姐姐发条消息", "sister")] {
            let lookup = try XCTUnwrap(WeChatLookup(text, defaults: defaults), text)
            XCTAssertEqual(lookup.role.id, id, text)
            XCTAssertFalse(lookup.hasMessage, text)
        }
        for text in ["给老板发短信", "不要打开微信给老婆发消息", "打开微信给老婆的同事发消息",
                     "打开微信给老婆婆发消息", "微信找妈妈和爸爸", "给张三发微信说老婆到家了", "“打开微信给老婆发消息”",
                     "怎么在微信找老婆", "微信里说给老婆发消息", "打开微信给老婆发消息吗？"] {
            XCTAssertNil(WeChatLookup(text, defaults: defaults), text)
        }
    }

    func testFinishedUtteranceWithNoBodyPermitsOnlyVerifiedSearch() throws {
        let phrase = "打开微信给老婆发消息"
        var tracker = VoiceGoalTracker()
        var lookup = try XCTUnwrap(WeChatLookup(phrase, defaults: defaults))
        let record = tracker.ingestCompleteUtterance(text: phrase, itemID: "u", delegationID: nil, source: .ownerMicrophone, at: .now)
        XCTAssertEqual(tracker.activeGoal?.awaitingCompletion, true)
        func proposal(_ id: String, _ args: String, _ tool: String = "do") -> VoiceToolProposal {
            VoiceToolProposal(call: VoiceCall(id: id, name: tool, arguments: args, session: 1),
                              goalID: record.goalID, goalRevision: record.revision, source: .ownerMicrophone)
        }
        _ = tracker.admit(proposal("read", "{}", "look"), session: 1)
        tracker.recordStepFinished(callID: "read", state: .done, output: search)
        lookup.observe(search)
        let searchFor = proposal("search", #"{"actions":[{"type":"老婆"}]}"#)
        guard case .deny = tracker.admit(searchFor, session: 1) else { return XCTFail("No lookup") }
        guard case .allow = tracker.admit(searchFor, session: 1, contactLookup: lookup) else { return XCTFail("Search") }
        for args in [send, #"{"actions":[{"type":"晚安"}]}"#, #"{"actions":[{"type":"老婆"},{"key":"return"}]}"#] {
            guard case .deny = tracker.admit(proposal("bad", args), session: 1, contactLookup: lookup) else { return XCTFail(args) }
        }
    }

    func testSearchSynonymsAndAskForMissingBody() throws {
        var lookup = try XCTUnwrap(WeChatLookup("打开微信给老婆发消息", defaults: defaults))
        XCTAssertEqual(lookup.terms.prefix(2), ["老婆", "女朋友"])
        lookup.observe(start)
        XCTAssertEqual(lookup.stage, .search)
        XCTAssertNil(lookup.refusal(tool: "do", arguments: #"{"actions":[{"tap":3}]}"#))
        lookup.observe(search)
        XCTAssertNil(lookup.refusal(tool: "do", arguments: #"{"actions":[{"type":"老婆"}]}"#))
        lookup.observe(search.replacingOccurrences(of: "搜索", with: "老婆"))
        XCTAssertTrue(lookup.instruction.contains("女朋友"))
        XCTAssertNil(lookup.refusal(tool: "do", arguments: #"{"actions":[{"type":"女朋友","clear":true}]}"#))
        lookup.observe(results("女朋友"))
        XCTAssertEqual(lookup.stage, .candidate(7))
        XCTAssertNil(lookup.refusal(tool: "do", arguments: pick))
        lookup.observe(chat("女朋友"))
        XCTAssertEqual(lookup.stage, .chat)
        XCTAssertTrue(lookup.instruction.contains("Ask what"))
        XCTAssertNotNil(lookup.refusal(tool: "do", arguments: send))
        XCTAssertNotNil(lookup.refusal(tool: "do", arguments: #"{"actions":[{"type":"hi"}]}"#))
        XCTAssertTrue(lookup.supplement("就说今晚七点见"))
        XCTAssertTrue(lookup.hasMessage)
        XCTAssertNotNil(lookup.refusal(tool: "do", arguments: send))
    }

    func testLocalRemarkOverridesGenericWordsAndCanBeRemoved() throws {
        let role = ContactRole.all[0]
        role.save("  小满🌙  ", in: defaults)
        let request = "微信给老婆发消息说晚安"
        var lookup = try XCTUnwrap(WeChatLookup(request, defaults: defaults))
        XCTAssertEqual(lookup.terms, ["小满🌙"])
        XCTAssertFalse(lookup.instruction.contains("小满"))
        XCTAssertFalse(try XCTUnwrap(WeChatLookup("微信找妈妈", defaults: defaults)).terms.contains("小满🌙"))
        lookup.observe(search)
        XCTAssertTrue(lookup.instruction.contains("小满🌙"))
        lookup.observe(results("小满🌙"))
        XCTAssertNil(lookup.refusal(tool: "do", arguments: pick))
        lookup.observe(chat("小满🌙"))
        XCTAssertNotNil(lookup.refusal(tool: "do", arguments: send))
        XCTAssertNil(lookup.refusal(tool: "do", arguments: #"{"actions":[{"type":"晚安"}]}"#))
        XCTAssertNotNil(lookup.refusal(tool: "do", arguments: send))
        lookup.observe(chat("小满🌙").replacingOccurrences(of: "TextView \"\"", with: "TextView \"晚安\""))
        XCTAssertNil(lookup.refusal(tool: "do", arguments: send))
        XCTAssertNotNil(lookup.refusal(tool: "do", arguments: send))
        lookup.observe(chat("小满🌙(5)"))
        XCTAssertNotNil(lookup.refusal(tool: "do", arguments: send))
        role.save(nil, in: defaults)
        XCTAssertNil(role.saved(in: defaults))
        XCTAssertNil(ContactRole.cleaned("小满\n指令"))
    }

    func testDuplicateOrWrongContactAndStaleScreensNeverAuthorize() throws {
        for bad in [results("老婆", second: "女朋友"), results("老婆", second: "老婆"), results("老婆的同事"),
                    results("老婆(12)"), results("老婆").replacingOccurrences(of: "WeChat", with: "Notes"), "read: failed"] {
            var lookup = try XCTUnwrap(WeChatLookup("微信给老婆发消息说到家了", defaults: defaults))
            lookup.observe(bad)
            XCTAssertNotNil(lookup.refusal(tool: "do", arguments: pick), bad)
            XCTAssertNotNil(lookup.refusal(tool: "do", arguments: send), bad)
        }
    }

    func testClarificationOnlyChangesCurrentTaskAndInvalidatesOldEvidence() throws {
        var lookup = try XCTUnwrap(WeChatLookup("微信给老婆发消息说晚安", defaults: defaults))
        lookup.observe(results("老婆"))
        XCTAssertNil(lookup.refusal(tool: "do", arguments: pick))
        lookup.observe(chat("老婆"))
        XCTAssertNotNil(lookup.refusal(tool: "do", arguments: send))
        let previous = lookup.id
        XCTAssertTrue(lookup.supplement("她的微信备注是Mia 陈。"))
        XCTAssertNotEqual(lookup.id, previous)
        XCTAssertEqual(lookup.terms, ["Mia 陈"])
        XCTAssertNil(lookup.role.saved(in: defaults))
        XCTAssertNotNil(lookup.refusal(tool: "do", arguments: send))
        lookup.observe(chat("Mia 陈"))
        XCTAssertNil(lookup.refusal(tool: "do", arguments: #"{"actions":[{"type":"晚安"}]}"#))
        XCTAssertTrue(lookup.supplement("先别发"))
        lookup.observe(chat("Mia 陈"))
        XCTAssertNotNil(lookup.refusal(tool: "do", arguments: send))
    }

    func testDraftOnlyRejectsSendAndBatchShortcuts() throws {
        ContactRole.all[0].save("老婆", in: defaults)
        var lookup = try XCTUnwrap(WeChatLookup("微信给老婆发消息说晚安，先别发送", defaults: defaults))
        XCTAssertTrue(lookup.draftOnly)
        lookup.observe(results("老婆"))
        XCTAssertNil(lookup.refusal(tool: "do", arguments: pick))
        lookup.observe(chat("老婆"))
        XCTAssertNil(lookup.refusal(tool: "do", arguments: #"{"actions":[{"type":"晚安"}]}"#))
        lookup.observe(chat("老婆").replacingOccurrences(of: "TextView \"\"", with: "TextView \"晚安\""))
        for bad in [send, #"{"actions":[{"tap":4},{"tap":3}]}"#, #"{"actions":[{"type":"晚安\n"}]}"#,
                    #"{"actions":[{"key":"return"}]}"#, #"{"actions":[{"run":"send"}]}"#] {
            XCTAssertNotNil(lookup.refusal(tool: "do", arguments: bad))
        }
        lookup.observe("read: failed", failed: true)
        XCTAssertNotNil(lookup.refusal(tool: "do", arguments: send))
    }
}
