import Foundation
import XCTest
import PokiCore
@testable import Poki

final class VoiceLatencyTests: XCTestCase {
    func testMicEstimateRequiresSustainedRecentSignalAndCannotBeReused() {
        var meter = VoiceSignalWindow()
        meter.sample(peak: 0.01, frames: 4800, at: 900)
        meter.sample(peak: 0.4, frames: 480, at: 1010)
        XCTAssertNil(meter.estimatedStart(at: 1011, after: nil))
        for now: UInt64 in [1020, 1030, 1040] {
            meter.sample(peak: 0.15, frames: 480, at: now)
        }
        XCTAssertEqual(meter.estimatedStart(at: 1100, after: nil), 1000)
        XCTAssertNil(meter.estimatedStart(at: 1100, after: 1050))
        XCTAssertNil(meter.estimatedStart(at: 3900, after: nil))
        meter.sample(peak: 0.1, frames: 480, at: 4000)
        XCTAssertNil(meter.estimatedStart(at: 4001, after: nil))
    }

    func testFirstPartialAndFinalRemainSeparateAcrossReplacementsAndItems() {
        var timeline = VoiceLatency()
        timeline.notePartial(item: "a", at: 1100)
        timeline.notePartial(item: "a", at: 1300)
        let turn = timeline.finish(item: "a", at: 1420, signal: 1000)
        XCTAssertEqual(turn.originKind, "mic_estimate")
        let fields = Dictionary(uniqueKeysWithValues: turn.transcriptFields)
        XCTAssertEqual(fields["partial_to_final_ms"], "320")
        XCTAssertEqual(fields["signal_to_final_ms"], "420")
        timeline.notePartial(item: "b", at: 1700)
        let new = timeline.finish(item: "c", at: 1800, signal: 1000)
        XCTAssertEqual(new.originKind, "final_only")
        XCTAssertNil(new.partial)
        timeline.notePartial(item: nil, at: 2000)
        let last = timeline.finish(item: "d", at: 2300, signal: 2010)
        XCTAssertEqual(last.originKind, "first_partial")
        XCTAssertEqual(last.origin, 2000)
    }

    func testFailedOrReadOnlyCallsDoNotFabricateInputOrConfirmation() {
        let turn = VoiceLatency.Turn(signal: nil, partial: 120, final: 250)
        let fields = Dictionary(uniqueKeysWithValues: turn.inputFields(
            local: true, dispatch: 255, end: 450, runner: VoiceInputTrace().snapshot, failed: true, confirmed: true))
        XCTAssertEqual(fields["route"], "local")
        XCTAssertEqual(fields["final_to_tool_ms"], "5")
        XCTAssertEqual(fields["tool_ms"], "195")
        XCTAssertEqual(fields["confirmed"], "0")
        XCTAssertNil(fields["signal_to_input_ms"])
        XCTAssertNil(fields["final_to_input_ms"])
        XCTAssertNil(fields["input_to_ack_ms"])
    }

    func testFirstInputTimingOmitsUnknownsAndOutOfOrderEvents() throws {
        let turn = VoiceLatency.Turn(signal: 1000, partial: 1100, final: 1300)
        let sample = try XCTUnwrap(VoiceLatency.FirstInput(turn: turn, local: false, dispatch: 1600, input: 1625, end: 1810))
        XCTAssertEqual(sample.signalToFinal, 300)
        XCTAssertEqual(sample.finalToTool, 300)
        XCTAssertEqual(sample.toolToInput, 25)
        XCTAssertEqual(sample.finalToInput, 325)
        XCTAssertEqual(sample.inputToResult, 185)
        for input: UInt64? in [nil, 1301, 1900] {
            XCTAssertNil(VoiceLatency.FirstInput(turn: turn, local: true, dispatch: 1600, input: input, end: 1810))
        }
    }

    func testLaunchDoesNotQueueAReadOfTheOldPageAndUnkeyedReplayKeepsItsClaim() {
        var fast = VoiceFastTurn()
        XCTAssertTrue(fast.append("请帮我打开", itemID: "start"))
        XCTAssertTrue(fast.preparingOldApp)
        XCTAssertFalse(fast.append("微信", itemID: "start"))
        XCTAssertTrue(fast.preparingOldApp)
        XCTAssertNotNil(fast.finish("打开微信", itemID: "start", eligible: true, nowMS: 1000))
        let first = fast.navigationID
        XCTAssertNil(fast.finish("打开微信", itemID: nil, eligible: true, nowMS: 1350))
        XCTAssertEqual(fast.navigationID, first)
        XCTAssertNotNil(fast.finish("打开微信", itemID: "again", eligible: true, nowMS: 1400))
        XCTAssertNotEqual(fast.navigationID, first)
        XCTAssertNotNil(fast.finish("打开微信", itemID: nil, eligible: true, nowMS: 2700))
        XCTAssertTrue(fast.append("向下滚动", itemID: "scroll"))
        XCTAssertFalse(fast.preparingOldApp)
    }

    func testStandaloneLocalAppCommandsAndCorrections() {
        let commands: [(String, VoiceLaunchApp)] = [
            ("请帮我打开微信", .weChat), ("把微信打开", .weChat), ("open WeChat", .weChat),
            ("打开备忘录", .notes), ("切到日历", .calendar), ("打開提醒事項", .reminders),
            ("请打开 Safari", .safari), ("打开设置", .settings), ("open the calendar", .calendar),
            ("打开微信，不对，改成备忘录", .notes), ("不要打开微信，打开时钟", .clock)
        ]
        for (text, app) in commands {
            let input = VoiceNavigation(text)
            XCTAssertEqual(input, .launch(app), text)
            XCTAssertEqual(input?.arguments, #"{"actions":[{"launch":"\#(app.rawValue)"}]}"#)
        }
        for text in ["打开微信给老婆发消息", "打开微信，先别动", "请问怎么打开设置", "帮我说打开备忘录",
                     "打开微信还是设置", "打开设置？", "打开钱包", "open notes and delete it", "打开微信，算了"] {
            XCTAssertNil(VoiceNavigation(text), text)
        }
    }
}
