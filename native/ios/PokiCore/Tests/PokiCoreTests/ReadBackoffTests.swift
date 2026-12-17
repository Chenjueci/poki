import XCTest
@testable import PokiCore

final class ReadBackoffTests: XCTestCase {
    func testCadenceDeadlineAndSlowRunner() {
        var quick = ReadBackoff(quick: true)
        var elapsed = 0.0
        for checkpoint in [0.05, 0.12, 0.21, 0.25, 0.50] {
            elapsed += quick.next(remaining: 1, elapsed: elapsed)
            XCTAssertEqual(elapsed, checkpoint, accuracy: 0.001)
        }
        XCTAssertEqual(quick.next(remaining: 0.02, elapsed: elapsed), 0.02)
        XCTAssertEqual(quick.next(remaining: -1, elapsed: elapsed), 0)
        var slow = ReadBackoff(quick: true)
        XCTAssertEqual(slow.next(remaining: 1, previousRead: 0.2, elapsed: 0.2), 0.25)
        var disabled = ReadBackoff(quick: false)
        XCTAssertEqual(disabled.next(remaining: 1, elapsed: 0.01), 0.25)
    }

    func testAdjustForReadDurationInsteadOfAddingItToTheNextPoll() {
        var probes = ReadBackoff(quick: true)
        XCTAssertEqual(probes.next(remaining: 1, previousRead: 0.01, elapsed: 0.01), 0.04, accuracy: 0.001)
        XCTAssertEqual(probes.next(remaining: 1, previousRead: 0.01, elapsed: 0.06), 0.06, accuracy: 0.001)
        XCTAssertEqual(probes.next(remaining: 1, previousRead: 0.06, elapsed: 0.18), 0.07, accuracy: 0.001)
        var menu = ReadBackoff(quick: true, interval: 0.2)
        XCTAssertEqual(menu.next(remaining: 1, elapsed: 0.125), 0.075, accuracy: 0.001)
    }

    func testModerateReadCostFitsOneExtraCheckWithoutDelayingTheRegularOne() {
        var probes = ReadBackoff(quick: true)
        XCTAssertEqual(probes.next(remaining: 1, previousRead: 0.08, elapsed: 0.08), 0.045, accuracy: 0.001)
        XCTAssertEqual(probes.next(remaining: 1, previousRead: 0.08, elapsed: 0.205), 0.045, accuracy: 0.001)
        XCTAssertEqual(probes.next(remaining: 1, previousRead: 0.08, elapsed: 0.33), 0.25)
        var clipped = ReadBackoff(quick: true)
        XCTAssertEqual(clipped.next(remaining: 0.012, previousRead: 0.08, elapsed: 0.08), 0.012)
    }

    func testEarlyTextOnSecondRead() async {
        for quick in [false, true] {
            let (core, wda, _) = makeCore { $0.quickRead = { quick } }
            _ = await core.call("look", [:])
            wda.set("GET /source") { [weak wda] _ in
                wda?.source([("StaticText", "Ready")])
                return (200, ["value": ["type": "XCUIElementTypeApplication", "label": "Settings",
                                        "rect": ["x": 0, "y": 0, "width": 390, "height": 844], "children": []]])
            }
            let reply = await core.call("do", ["actions": [["wait_until": ["text": "READY", "ms": 200]]]])
            XCTAssertEqual(reply.text.contains("appeared after"), quick, reply.text)
        }
    }
}
