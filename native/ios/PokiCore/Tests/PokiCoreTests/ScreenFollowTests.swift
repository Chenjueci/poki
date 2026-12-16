import XCTest
@testable import PokiCore

final class ScreenFollowTests: XCTestCase {
    func testVoiceFollowUsesOnlyOneFinalScreenshot() async {
        let (core, wda, _) = makeCore()
        wda.set("GET /wda/locked") { _ in (200, ["value": false]) }
        _ = await core.tool("look", arguments: "{}")
        let previous = wda.log.filter { $0.path == "/screenshot" }.count
        wda.source([("Button", "New page")])
        let result = await core.tool("look", arguments: #"{"follow_ms":1200}"#)
        XCTAssertFalse(result.isError, result.text)
        XCTAssertTrue(result.text.contains("consecutive probes"), result.text)
        XCTAssertTrue(result.text.contains("New page"), result.text)
        XCTAssertNotNil(result.jpeg)
        XCTAssertEqual(wda.log.filter { $0.path == "/screenshot" }.count, previous + 1)
        XCTAssertTrue(wda.bodies("POST /wda/tap").isEmpty)
    }

    func testRemoteReadTimesOutWithoutInventingChange() async {
        let (core, wda, _) = makeCore()
        wda.set("GET /wda/locked") { _ in (200, ["value": false]) }
        _ = await core.call("look", [:], session: "muse")
        let answer = await core.call("look", ["follow_ms": 300, "picture": false], session: "muse")
        XCTAssertTrue(answer.text.contains("no stable layout change"), answer.text)
        XCTAssertNil(answer.jpeg)
        XCTAssertTrue(answer.text.contains("General"))
    }

    func testRefuseLockAppSwitchAndForeignSession() async {
        let (core, wda, _) = makeCore()
        wda.set("GET /wda/locked") { _ in (200, ["value": false]) }
        _ = await core.call("look", [:], session: "muse")
        let foreign = await core.call("look", ["follow_ms": 500], session: "other")
        XCTAssertTrue(foreign.isError)
        wda.set("GET /wda/activeAppInfo") { _ in (200, ["value": ["bundleId": "org.other.app"]]) }
        let switched = await core.call("look", ["follow_ms": 500], session: "muse")
        XCTAssertTrue(switched.isError)
        XCTAssertNil(switched.jpeg)
        wda.set("GET /wda/locked") { _ in (200, ["value": true]) }
        let locked = await core.call("look", ["follow_ms": 500], session: "muse")
        XCTAssertTrue(locked.isError)
        XCTAssertNil(locked.jpeg)
    }

    func testCancellationAndBounds() async {
        let (core, wda, _) = makeCore()
        for bad: JSON in [-1, 4001, 0.5, true, "100"] {
            let answer = await core.call("look", ["follow_ms": bad])
            XCTAssertTrue(answer.isError)
        }
        wda.set("GET /wda/locked") { _ in (200, ["value": false]) }
        _ = await core.tool("look", arguments: "{}")
        let operation = PhoneOperationCancellation()
        let request = Task {
            await PhoneOperationCancellation.$current.withValue(operation) {
                await core.tool("look", arguments: #"{"follow_ms":4000}"#)
            }
        }
        try? await Task.sleep(for: .milliseconds(150))
        operation.cancel()
        let result = await request.value
        XCTAssertTrue(result.isError)
        XCTAssertNil(result.jpeg)
        XCTAssertTrue(result.text.contains("stopped"), result.text)
    }
}

extension MCPTests {
    func testClosedFollowDoesNotAnnounceANewClient() async throws {
        let (core, _, _) = makeCore()
        let signals = LockedBox<[SessionSignal]>([])
        core.onSession { signal in signals.update { $0.append(signal) } }
        let follow: JSON = ["jsonrpc": "2.0", "id": "late", "method": "tools/call",
                            "params": ["name": "look", "arguments": ["follow_ms": 500]]]
        let rejected = try JSON.parse(await post(core, follow, session: "expired").body)
        XCTAssertEqual(rejected["error"]?["code"], -32602)
        XCTAssertTrue(signals.value.isEmpty)
    }

    func testScreenFollowOverRelayAndCancellationByRequestID() async throws {
        let (core, wda, _) = makeCore()
        wda.set("GET /wda/locked") { _ in (200, ["value": false]) }
        let initReply = await post(core, ["jsonrpc": "2.0", "id": 1, "method": "initialize",
                                         "params": ["clientInfo": ["name": "test client", "version": "1"]]])
        let session = try XCTUnwrap(initReply.headers["mcp-session-id"])
        let list = try JSON.parse(await post(core, ["jsonrpc": "2.0", "id": 2, "method": "tools/list"], session: session).body)
        let look = try XCTUnwrap(list["result"]?["tools"]?.array?.first { $0["name"] == "look" })
        XCTAssertEqual(look["inputSchema"]?["properties"]?["follow_ms"]?["maximum"], 4000)
        XCTAssertNil(look["inputSchema"]?["properties"]?["recent_seconds"])

        let read: JSON = ["jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": ["name": "look", "arguments": [:]]]
        _ = await post(core, read, session: session)
        let follow: JSON = ["jsonrpc": "2.0", "id": "watch", "method": "tools/call",
                            "params": ["name": "look", "arguments": ["follow_ms": 4000]]]
        let missing = try JSON.parse(await post(core, follow).body)
        XCTAssertEqual(missing["error"]?["code"], -32602)
        let request = Task { await self.post(core, follow, session: session) }
        try await Task.sleep(for: .milliseconds(150))
        let cancel: JSON = ["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": "watch"]]
        _ = await post(core, cancel, session: session)
        let stopped = try JSON.parse(await request.value.body)
        XCTAssertEqual(stopped["result"]?["isError"], true, stopped.serialized())
        XCTAssertEqual(stopped["result"]?["content"]?.array?.count, 1)
        XCTAssertTrue(stopped["result"]?["content"]?[0]?["text"]?.string?.contains("stopped") == true)

        _ = await post(core, read, session: session)
        wda.source([("StaticText", "Page two")])
        let next = try JSON.parse(await post(core, follow, session: session).body)
        XCTAssertEqual(next["result"]?["isError"], false, next.serialized())
        XCTAssertTrue(next["result"]?["content"]?[0]?["text"]?.string?.contains("Page two") == true)
        XCTAssertEqual(next["result"]?["content"]?[1]?["type"], "image")
        let last = Task { await self.post(core, follow, session: session) }
        try await Task.sleep(for: .milliseconds(160))
        let deletion = await core.handle(RelayRequest(id: "end", method: "DELETE",
                                                     headers: ["mcp-session-id": session], body: ""))
        XCTAssertEqual(deletion.status, 200)
        let closed = try JSON.parse(await last.value.body)
        XCTAssertTrue(closed["result"]?["content"]?[0]?["text"]?.string?.contains("stopped") == true)
        XCTAssertEqual(closed["result"]?["content"]?.array?.count, 1)
    }
}
