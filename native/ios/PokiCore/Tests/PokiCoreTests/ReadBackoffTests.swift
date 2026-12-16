import XCTest
@testable import PokiCore

final class ReadBackoffTests: XCTestCase {
    func testCadenceDeadlineAndSlowRunner() {
        var quick = ReadBackoff(quick: true)
        XCTAssertEqual((0..<5).map { _ in quick.next(remaining: 1) }, [0.05, 0.1, 0.2, 0.25, 0.25])
        XCTAssertEqual(quick.next(remaining: 0.02), 0.02)
        XCTAssertEqual(quick.next(remaining: -1), 0)
        var slow = ReadBackoff(quick: true)
        XCTAssertEqual(slow.next(remaining: 1, previousRead: 0.2), 0.25)
        var disabled = ReadBackoff(quick: false)
        XCTAssertEqual(disabled.next(remaining: 1), 0.25)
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
