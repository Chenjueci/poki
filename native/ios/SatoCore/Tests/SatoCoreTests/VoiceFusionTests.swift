import XCTest
@testable import SatoCore

final class VoiceFusionTests: XCTestCase {
    private func fixture(calculator: Bool = false, verificationTime: Double? = nil) async -> (SatoCore, FakeWDA) {
        let (core, wda, _) = makeCore { config in
            config.supportsVoiceKeypadBatch = true
            if let verificationTime {
                let time = LockedBox(0.0)
                config.keypadClock = { time.update { $0 += verificationTime; return $0 } }
            }
        }
        wda.set("GET /wda/locked") { _ in (200, ["value": false]) }
        if calculator {
            wda.set("GET /wda/activeAppInfo") { _ in (200, ["value": ["bundleId": "com.apple.calculator"]]) }
            wda.source((0...9).map { ("Key", String($0)) }, app: "Calculator")
        }
        _ = await core.tool("look", arguments: "{}")
        return (core, wda)
    }

    func testGlanceIsReadOnlyAndConsumedOnceWithANewPicture() async {
        let (core, wda) = await fixture()
        let glance = VoiceGlance()
        let original = core.computer.refs
        let posts = wda.sent.filter { $0.hasPrefix("POST") }
        await core.prepareVoiceGlance(glance)
        XCTAssertEqual(core.computer.refs, original)
        XCTAssertEqual(wda.sent.filter { $0.hasPrefix("POST") }, posts)
        let count = wda.sent.count
        let answer = await VoiceGlance.$current.withValue(glance) { await core.tool("look", arguments: "{}") }
        XCTAssertFalse(answer.isError, answer.text)
        XCTAssertNotNil(answer.jpeg)
        let requests = wda.sent.dropFirst(count)
        XCTAssertTrue(requests.contains("GET /screenshot"))
        XCTAssertFalse(requests.contains("GET /source"), "\(requests)")
        _ = await VoiceGlance.$current.withValue(glance) { await core.tool("look", arguments: "{}") }
        XCTAssertTrue(wda.sent.dropFirst(count).contains("GET /source"))
    }

    func testSlowSourceIsOffTheCriticalPathForOneValidatedLook() async {
        let (core, wda) = await fixture()
        wda.delay("GET /source", 0.12)
        let start = now()
        _ = await core.tool("look", arguments: "{}")
        let baseline = now() - start
        let glance = VoiceGlance()
        await core.prepareVoiceGlance(glance)
        let reads = wda.sent.filter { $0 == "GET /source" }.count
        let ready = now()
        let result = await VoiceGlance.$current.withValue(glance) { await core.tool("look", arguments: "{}") }
        let elapsed = now() - ready
        XCTAssertFalse(result.isError)
        XCTAssertEqual(wda.sent.filter { $0 == "GET /source" }.count, reads)
        print("Mock source delay 120 ms, ordinary look \(Int(baseline * 1000)) ms, after read-ahead \(Int(elapsed * 1000)) ms")
    }

    func testRevokedChangedExpiredOrInterveningInputForcesNewRead() async {
        for cause in ["revoke", "pixels", "other app", "input", "expired"] {
            let (core, wda) = await fixture()
            let glance = VoiceGlance()
            await core.prepareVoiceGlance(glance)
            switch cause {
            case "revoke": glance.revoke()
            case "pixels": wda.set("GET /screenshot") { _ in (200, ["value": "YWJj"]) }
            case "input": core.computer.actionGeneration += 1
            case "other app": wda.set("GET /wda/activeAppInfo") { _ in (200, ["value": ["bundleId": "new.app"]]) }
            default: try? await Task.sleep(for: .milliseconds(760))
            }
            wda.source([("Button", "Current")])
            let read = await VoiceGlance.$current.withValue(glance) { await core.tool("look", arguments: "{}") }
            XCTAssertTrue(read.text.contains("Current"), cause)
        }
    }

    func testNoWarmUpWhenLockedOrIdleAndSecureViewsAreNotReused() async {
        let (cold, unused, _) = makeCore()
        await cold.prepareVoiceGlance(VoiceGlance())
        XCTAssertTrue(unused.sent.isEmpty)
        let (core, wda) = await fixture()
        wda.set("GET /wda/locked") { _ in (200, ["value": true]) }
        let start = wda.sent.count
        await core.prepareVoiceGlance(VoiceGlance())
        XCTAssertEqual(Array(wda.sent.dropFirst(start)), ["GET /wda/locked"])
        wda.set("GET /wda/locked") { _ in (200, ["value": false]) }
        wda.source([("SecureTextField", "Password")])
        let glance = VoiceGlance()
        await core.prepareVoiceGlance(glance)
        XCTAssertNil(glance.take())
    }

    func testAdaptiveCalculatorPolicy() {
        for n in 2...6 {
            XCTAssertTrue(Computer.prefersIndividualKeys(verificationTime: 0.008, count: n))
            XCTAssertFalse(Computer.prefersIndividualKeys(verificationTime: 0.040, count: n))
        }
    }

    func testFastCalculatorUsesIndividualKeysAndStopsOnNewAlert() async throws {
        for alert in [false, true] {
            // A busy CI machine must not accidentally exercise the slow grouped
            // path. Deliberately make the wall time exceed that decision boundary.
            let (core, wda) = await fixture(calculator: true, verificationTime: 0.008)
            wda.delay("GET /source", 0.04)
            let ref = try XCTUnwrap(core.computer.refs.first { $0.value.label == "1" }?.key)
            let count = LockedBox(0)
            wda.set("POST /wda/tap") { [weak wda] _ in
                let n = count.update { $0 += 1; return $0 }
                let display = String(repeating: "1", count: n)
                let rows = (0...9).map { ("Key", String($0)) } + [(alert ? "Alert" : "StaticText", display)]
                wda?.source(rows, app: "Calculator")
                return (200, ["value": .null])
            }
            let result = await core.tool("do", arguments: #"{"actions":[{"tap":\#(ref)},{"tap":\#(ref)},{"tap":\#(ref)}]}"#)
            XCTAssertEqual(result.isError, alert, result.text)
            XCTAssertEqual(count.value, alert ? 1 : 3, result.text)
            XCTAssertTrue(wda.bodies("POST /actions").isEmpty)
        }
    }

    func testCalculatorActionsAreOneNonOverlappingTouchSequence() async throws {
        let (core, wda) = await fixture(calculator: true)
        wda.delay("GET /source", 0.045)
        let one = try XCTUnwrap(core.computer.refs.first { $0.value.label == "1" }?.key)
        let answer = await core.tool("do", arguments: #"{"actions":[{"tap":\#(one)},{"tap":\#(one)},{"tap":\#(one)}]}"#)
        XCTAssertFalse(answer.isError, answer.text)
        XCTAssertTrue(answer.text.contains("grouped"), answer.text)
        XCTAssertTrue(wda.bodies("POST /wda/tap").isEmpty)
        let requests = wda.bodies("POST /actions")
        XCTAssertEqual(requests.count, 1)
        let paths = try XCTUnwrap(requests.first?["actions"]?.array)
        XCTAssertEqual(paths.count, 3)
        for (index, path) in paths.enumerated() {
            let steps = try XCTUnwrap(path["actions"]?.array)
            XCTAssertEqual(steps.compactMap { $0["type"]?.string }, ["pause", "pointerMove", "pointerDown", "pause", "pointerUp"])
            XCTAssertEqual(steps.first?["duration"]?.int, 95 * index)
            XCTAssertEqual(steps[3]["duration"]?.int, 45)
        }
    }

    func testStableGroupedResultAvoidsTheFixedTapPause() async throws {
        let (core, wda) = await fixture(calculator: true)
        wda.delay("GET /source", 0.045)
        let ref = try XCTUnwrap(core.computer.refs.first { $0.value.label == "1" }?.key)
        wda.set("POST /actions") { _ in
            wda.source([("StaticText", "111")] + (0...9).map { ("Key", String($0)) }, app: "Calculator")
            wda.set("GET /screenshot") { _ in (200, ["value": "bmV3"]) }
            return (200, ["value": .null])
        }
        let start = now()
        let result = await core.tool("do", arguments: #"{"actions":[{"tap":\#(ref)},{"tap":\#(ref)},{"tap":\#(ref)}]}"#)
        print("Mock stable keypad round trip \(Int((now() - start) * 1000)) ms")
        XCTAssertFalse(result.isError, result.text)
        XCTAssertTrue(result.text.contains("111"))
        XCTAssertTrue(result.text.contains("the screen had changed and held still"), result.text)
        XCTAssertEqual(wda.bodies("POST /actions").count, 1)
    }

    func testVoiceFollowTimingOnAnAlreadyChangedPage() async {
        let (core, wda) = await fixture()
        wda.source([("Button", "Loaded")])
        let first = wda.sent.count
        let start = now()
        let follow = await core.tool("look", arguments: #"{"follow_ms":1200}"#)
        print("Mock changed layout round trip \(Int((now() - start) * 1000)) ms")
        XCTAssertTrue(follow.text.contains("consecutive probes"), follow.text)
        XCTAssertEqual(wda.sent.dropFirst(first).filter { $0 == "GET /source" }.count, 3)
    }

    func testCalculatorStopsWhenLayoutChangesOrDeliveryIsUncertain() async throws {
        for changed in [true, false] {
            let (core, wda) = await fixture(calculator: true)
            let ref = try XCTUnwrap(core.computer.refs.first { $0.value.label == "2" }?.key)
            if changed { wda.source([("Alert", "OK")]) }
            else { wda.delay("GET /source", 0.045); wda.set("POST /actions") { _ in (500, ["value": ["error": "unknown error", "message": "delivery failed"]]) } }
            let answer = await core.tool("do", arguments: #"{"actions":[{"tap":\#(ref)},{"tap":\#(ref)}]}"#)
            XCTAssertTrue(answer.isError, answer.text)
            XCTAssertTrue(wda.bodies("POST /wda/tap").isEmpty)
            XCTAssertEqual(wda.bodies("POST /actions").count, changed ? 0 : 1)
        }
    }

    func testNoBatchForOtherAppsLongSequencesOrCoordinates() async throws {
        let (core, _) = await fixture(calculator: true)
        let ref = try XCTUnwrap(core.computer.refs.first { $0.value.label == "1" }?.key)
        let key: JSON = ["tap": .number(Double(ref))]
        for actions: [JSON] in [[key], Array(repeating: key, count: 7), [key, ["tap": [18, 160]]],
                                [key, ["tap": 9999]], [key, ["button": "home"]]] {
            let grouped = await core.computer.voiceKeypad(actions, until: now() + 4)
            XCTAssertNil(grouped)
        }
        core.computer.lastForeground = Foreground(bundleID: "org.example.phone")
        let other = await core.computer.voiceKeypad([key, key], until: now() + 4)
        XCTAssertNil(other)
    }

    func testShortcutLaunchRequiresKnownAppAndNoOtherInput() async {
        let (core, wda, _) = makeCore {
            $0.resolveInstalledApp = { $0 == "com.apple.calculator" ? $0 : nil }
        }
        wda.set("GET /wda/locked") { _ in (200, ["value": false]) }
        for json in [#"{"actions":[{"launch":"com.apple.mobiletimer"}]}"#,
                     #"{"actions":[{"launch":"com.example.other"}]}"#,
                     #"{"actions":[{"launch":"com.apple.calculator"},{"tap":1}]}"#] {
            let refusal = await VoiceGlance.$navigation.withValue(true) { await core.tool("do", arguments: json) }
            XCTAssertTrue(refusal.isError)
        }
        XCTAssertTrue(wda.bodies("POST /wda/apps/activate").isEmpty)
        wda.set("POST /wda/apps/activate") { _ in
            wda.set("GET /wda/activeAppInfo") { _ in (200, ["value": ["bundleId": "com.apple.calculator"]]) }
            wda.source([("Key", "1")], app: "Calculator")
            return (200, ["value": .null])
        }
        let answer = await VoiceGlance.$navigation.withValue(true) {
            await core.tool("do", arguments: #"{"actions":[{"launch":"com.apple.calculator"}]}"#)
        }
        XCTAssertFalse(answer.isError, answer.text)
        XCTAssertEqual(wda.bodies("POST /wda/apps/activate").count, 1)
        XCTAssertTrue(wda.bodies("POST /wda/tap").isEmpty)
        XCTAssertEqual(answer.readApp, "com.apple.calculator")
    }

    func testNavigationFailsClosedWhenLockedAndScrollChecksCurrentScreen() async {
        let (core, wda) = await fixture()
        wda.set("GET /wda/locked") { _ in (200, ["value": true]) }
        let blocked = await VoiceGlance.$navigation.withValue(true) {
            await core.tool("do", arguments: #"{"actions":[{"button":"home"}]}"#)
        }
        XCTAssertTrue(blocked.isError)
        XCTAssertFalse(wda.sent.contains("POST /wda/unlock"))
        XCTAssertFalse(wda.sent.contains("POST /wda/homescreen"))
        wda.set("GET /wda/locked") { _ in (200, ["value": false]) }
        let swipe = await VoiceGlance.$navigation.withValue(true) {
            await core.tool("do", arguments: #"{"actions":[{"swipe":"up"}]}"#)
        }
        XCTAssertFalse(swipe.isError, swipe.text)
        XCTAssertEqual(wda.sent.filter { $0 == "POST /wda/pressAndDragWithVelocity" }.count, 1)
    }
}
