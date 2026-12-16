import XCTest
@testable import PokiCore

/// The relay side under stress: requests arriving while others run, cancels, and the connection
/// dropping mid-request. Each request gets at most one answer, on the connection it came in on, never
/// after its cancel, and every request that was neither cancelled nor cut off is answered in time.
final class RelaySoakTests: XCTestCase {
    func handshake(_ socket: FakeSocket) async -> Bool {
        socket.push((["t": "challenge", "nonce": .string(Data(repeating: 1, count: 32).base64EncodedString())] as JSON).serialized())
        guard await eventually(3, { socket.sent.contains { $0.contains("\"t\":\"hello\"") } }) else { return false }
        socket.push((["t": "ready", "max_body": 4_194_304] as JSON).serialized())
        return true
    }

    func answers(_ socket: FakeSocket) -> [String] {
        socket.sent.compactMap { text in
            guard let frame = try? JSON.parse(text), frame["t"] == "res" else { return nil }
            return frame["id"]?.string
        }
    }

    func testReusedIDAfterReconnectIsIndependentAndDuplicateDoesNotRunTwice() async throws {
        let host = FakeHost(), sockets = FakeSockets()
        let entered = LockedBox<[String]>([])
        let releaseOld = LockedBox(false), releaseNew = LockedBox(false)
        let late = LockedBox<[String]>([])
        let client = RelayClient(baseURL: URL(string: "https://relay.example.com")!, host: host, factory: sockets,
                                 handler: { request in
            entered.update { $0.append(request.body) }
            if request.id == "same" {
                let gate = request.body == "old" ? releaseOld : releaseNew
                while !gate.value && !Task.isCancelled { await sleep(seconds: 0.005) }
            }
            return RelayResponse(id: request.id, status: 200, headers: [:], body: request.body)
        }, emit: { _ in })
        client.maxBackoff = 0.01
        client.undelivered = { request, _ in late.update { $0.append(request.body) } }
        client.start()
        defer {
            releaseOld.value = true
            releaseNew.value = true
            client.stop()
            withExtendedLifetime(host) {}
        }
        guard await eventually(3, { sockets.sockets.value.count == 1 }),
              let first = sockets.sockets.value.first, await handshake(first) else { return XCTFail("first socket") }
        first.push((["t": "req", "id": "same", "body": "old"] as JSON).serialized())
        guard await eventually(3, { entered.value == ["old"] }) else { return XCTFail("first request") }
        first.close(code: 1006, reason: "lost")
        guard await eventually(3, { sockets.sockets.value.count == 2 }),
              let second = sockets.sockets.value.last, await handshake(second) else { return XCTFail("reconnect") }
        for _ in 0..<2 {
            second.push((["t": "req", "id": "same", "body": "new"] as JSON).serialized())
        }
        second.push((["t": "req", "id": "probe", "body": "probe"] as JSON).serialized())
        guard await eventually(3, { entered.value.contains("new") && self.answers(second) == ["probe"] }) else {
            return XCTFail("new connection did not accept requests")
        }
        releaseOld.value = true
        guard await eventually(3, { late.value == ["old"] }) else { return XCTFail("lost old receipt") }
        releaseNew.value = true
        let answered = await eventually(3) { self.answers(second) == ["probe", "same"] }
        XCTAssertTrue(answered)
        XCTAssertEqual(entered.value.filter { $0 == "new" }.count, 1)
        XCTAssertTrue(answers(first).isEmpty)
        XCTAssertEqual(late.value, ["old"])
    }

    func testAnswersStayOnTheirConnectionOnceAndNeverAfterACancel() async throws {
        let wda = FakeWDA()
        // A slow runner, so requests overlap, cancels land while work runs, and drops cut some off.
        wda.set("GET /source") { _ in
            try await Task.sleep(nanoseconds: 150_000_000)
            return (200, ["value": ["type": "XCUIElementTypeApplication", "label": "X", "rect": ["x": 0, "y": 0, "width": 390, "height": 844], "children": [["type": "XCUIElementTypeButton", "label": "OK", "rect": ["x": 10, "y": 100, "width": 100, "height": 44]]]]])
        }
        let (core, _, _) = makeCore(wda) { $0.busyWait = 3 }
        let sockets = FakeSockets()
        core.start(relay: testRelay, socketFactory: sockets)
        core.relay?.maxBackoff = 0.05

        var plan: [(socket: Int, id: String, cancelled: Bool)] = []
        var dropped: [Int: Set<String>] = [:]
        let bodies = [
            (["jsonrpc": "2.0", "id": 1, "method": "tools/list"] as JSON),
            (["jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": ["name": "look", "arguments": .object([:])]] as JSON),
            (["jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": ["name": "status", "arguments": .object([:])]] as JSON),
        ]
        for round in 0..<6 {
            let ok = await eventually(5) { sockets.sockets.value.count > round }
            XCTAssertTrue(ok, "no connection \(round)")
            let socket = sockets.sockets.value[round]
            let shook = await handshake(socket)
            XCTAssertTrue(shook, "no hello on connection \(round)")
            for n in 0..<8 {
                let id = "c\(round)-\(n)"
                socket.push((["t": "req", "id": .string(id), "method": "POST", "headers": ["content-type": "application/json"], "body": .string(bodies[n % bodies.count].serialized())] as JSON).serialized())
                // n == 4 is a look (bodies[4 % 3]), slow enough that the cancel always lands first.
                let cancel = n == 4
                if cancel { socket.push((["t": "cancel", "id": .string(id)] as JSON).serialized()) }
                plan.append((round, id, cancel))
                try await Task.sleep(nanoseconds: 30_000_000)
            }
            if round % 2 == 1 {
                // Cut the connection while requests are still running. (Which answers were cut off is
                // what the socket refused after its close: taking the set before the close raced with
                // an answer landing in between, seen on CI.)
                socket.close(code: 1006, reason: "gone")
                dropped[round] = Set(plan.filter { $0.socket == round }.map(\.id)).subtracting(answers(socket))
            } else {
                let expected = Set(plan.filter { $0.socket == round && !$0.cancelled }.map(\.id))
                let done = await eventually(20) { expected.isSubset(of: Set(self.answers(socket))) }
                XCTAssertTrue(done, "connection \(round) left \(expected.subtracting(self.answers(socket)).sorted()) unanswered")
                socket.close(code: 1006, reason: "next round")
            }
        }
        try await Task.sleep(nanoseconds: 500_000_000)
        core.stop()

        for (index, socket) in sockets.sockets.value.enumerated() {
            let ids = answers(socket)
            let mine = Set(plan.filter { $0.socket == index }.map(\.id))
            XCTAssertEqual(ids.count, Set(ids).count, "connection \(index) answered a request twice: \(ids)")
            XCTAssertTrue(Set(ids).isSubset(of: mine), "connection \(index) carried answers for another connection: \(Set(ids).subtracting(mine).sorted())")
            for p in plan where p.socket == index && p.cancelled {
                XCTAssertFalse(ids.contains(p.id), "answered \(p.id) after its cancel")
            }
            if let cut = dropped[index] {
                let late = Set(ids).intersection(cut)
                XCTAssertTrue(late.isEmpty, "answers sent on a closed connection: \(late.sorted())")
                let refused = socket.sentLate.compactMap { (try? JSON.parse($0))?["id"]?.string }
                XCTAssertTrue(refused.isEmpty, "answers sent after the close (a kept answer goes with the next call instead): \(refused)")
            }
        }
    }
}
