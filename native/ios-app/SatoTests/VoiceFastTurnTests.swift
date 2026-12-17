import XCTest
@testable import Sato

final class VoiceFastTurnTests: XCTestCase {
    func testChineseWithoutSpacesOnlyStartsOneReadPerItem() {
        var turn = VoiceFastTurn()
        XCTAssertFalse(turn.append("打", itemID: "a"))
        XCTAssertTrue(turn.append("开计算器", itemID: "a"))
        XCTAssertFalse(turn.append("再算十二乘十二", itemID: "a"))
        XCTAssertNil(turn.navigationID)
        XCTAssertNil(turn.finish("打开计算器，算了", itemID: "a", eligible: true))
        XCTAssertTrue(turn.append("打 開 計 算 器", itemID: "b"))
        XCTAssertTrue(turn.append("open calculator", itemID: "c"))
        XCTAssertFalse(turn.append("不要打开计算器", itemID: "d"))
    }

    func testOnlyWholeCommandsMapContentToFingerDirection() {
        XCTAssertEqual(VoiceNavigation(" 向 下 滚 动。")?.arguments, #"{"actions":[{"swipe":"up"}]}"#)
        XCTAssertEqual(VoiceNavigation("往上滾動！")?.arguments, #"{"actions":[{"swipe":"down"}]}"#)
        XCTAssertEqual(VoiceNavigation("回到主屏幕")?.arguments, #"{"actions":[{"button":"home"}]}"#)
        XCTAssertEqual(VoiceNavigation("SCROLL DOWN."), .down)
        XCTAssertEqual(VoiceNavigation("打开计算器"), .calculator)
        XCTAssertEqual(VoiceNavigation("打開時鐘"), .clock)
        XCTAssertNil(VoiceNavigation("打开计算器再算十二乘十二"))
        XCTAssertNil(VoiceNavigation("打开时钟，关闭所有闹钟"))
        for text in ["向下滚动？", "「回到主屏幕」", "不要回到主屏幕", "帮我说回到主屏幕", "向下滚动然后删除", "go home and stop", "上滑", "home"] {
            XCTAssertNil(VoiceNavigation(text), text)
        }
    }

    func testModelInputAndDuplicateTranscriptsCannotDoubleDispatch() {
        var turn = VoiceFastTurn()
        XCTAssertNil(turn.finish("向下滚动", itemID: "1", eligible: false))
        _ = turn.append("向下", itemID: "2")
        turn.noteModelInput()
        XCTAssertNil(turn.finish("向下滚动", itemID: "2", eligible: true))
        let claim = turn.finish("向下滚动", itemID: "3", eligible: true)
        XCTAssertEqual(claim?.0, .down)
        XCTAssertNotNil(claim?.1)
        XCTAssertNil(turn.finish("向下滚动", itemID: "3", eligible: true))
        XCTAssertEqual(turn.navigationID, claim?.1)
        XCTAssertNil(turn.finish("打开地图", itemID: "4", eligible: true))
        XCTAssertNil(turn.navigationID)
    }

    func testLateDuplicatesAndBusyTurnDoNotRetakeNavigation() {
        var turn = VoiceFastTurn()
        XCTAssertNotNil(turn.finish("回到主屏幕", itemID: "one", eligible: true))
        XCTAssertNil(turn.finish("向下滚动", itemID: "two", eligible: true, busy: true))
        XCTAssertNil(turn.navigationID)
        XCTAssertNil(turn.finish("回到主屏幕", itemID: "one", eligible: true))
        XCTAssertNotNil(turn.finish("向下滚动", itemID: "three", eligible: true))
    }

    func testExplicitStopPrefixDoesNotWaitForTheCompleteTranscript() {
        var turn = VoiceFastTurn()
        _ = turn.append("停止", itemID: "quiet")
        _ = turn.append("播报", itemID: "quiet")
        XCTAssertFalse(turn.stopRequested)
        _ = turn.append("先停", itemID: "halt")
        XCTAssertFalse(turn.stopRequested)
        _ = turn.append("手", itemID: "halt")
        XCTAssertTrue(turn.stopRequested)
        XCTAssertNil(turn.finish("先停手", itemID: "halt", eligible: false))
        XCTAssertTrue(turn.stopRequested)
        turn.resume()
        XCTAssertFalse(turn.stopRequested)
        _ = turn.append("別動", itemID: "next")
        XCTAssertTrue(turn.stopRequested)
        _ = turn.finish("別動", itemID: "next", eligible: false)
        XCTAssertNotNil(turn.finish("向上滚动", itemID: "resume", eligible: true))
        XCTAssertFalse(turn.stopRequested)
    }

    @MainActor
    func testRequestIdentityIncludesTypeAndTurn() async {
        let stream = VoiceToolStream()
        XCTAssertTrue(stream.accept(id: 4, turn: "turn1"))
        XCTAssertFalse(stream.accept(id: 4, turn: "turn1"))
        XCTAssertTrue(stream.accept(id: "4", turn: "turn1"))
        XCTAssertTrue(stream.accept(id: 4, turn: "turn2"))
        stream.discardPending()
        XCTAssertFalse(stream.accept(id: 4, turn: "turn2"))
        XCTAssertFalse(stream.accept(id: NSNull(), turn: nil))
    }

    func testIncompleteOrFreeTextCannotEnterTheToolStream() {
        XCTAssertTrue(VoiceToolStream.completeArguments("{}"))
        XCTAssertTrue(VoiceToolStream.completeArguments(VoiceNavigation.up.arguments))
        for text in ["", "tap 1", #"{"actions":[{"tap":1}"#, "[]", "{}{}", "null"] {
            XCTAssertFalse(VoiceToolStream.completeArguments(text), text)
        }
    }

    @MainActor
    func testStreamDispatchesImmediatelyAndCancelsOnlyQueuedWork() async {
        let stream = VoiceToolStream()
        var log: [String] = []
        var gate: CheckedContinuation<Void, Never>?
        await withCheckedContinuation { (started: CheckedContinuation<Void, Never>) in
            stream.submit { accepted in
                XCTAssertTrue(accepted)
                log.append("first")
                await withCheckedContinuation { blocked in
                    gate = blocked
                    started.resume()
                }
                log.append("finished")
            }
        }
        stream.submit { log.append($0 ? "unexpected" : "rejected") }
        stream.discardPending()
        XCTAssertEqual(log, ["first"])
        await withCheckedContinuation { (end: CheckedContinuation<Void, Never>) in
            stream.submit { accepted in
                XCTAssertTrue(accepted)
                log.append("new command")
                end.resume()
            }
            gate?.resume()
        }
        XCTAssertEqual(log, ["first", "finished", "rejected", "new command"])
    }
}
