import XCTest
@testable import SatoCore

final class VoiceInputTraceTests: XCTestCase {
    func testWeChatShortcutWaitsForTheDriverAndReadsBackTheApp() async throws {
        let bundle = VoiceLaunchApp.weChat.rawValue
        let (core, wda, _) = makeCore { $0.resolveInstalledApp = { $0 == bundle ? $0 : nil } }
        wda.set("GET /wda/locked") { _ in (200, ["value": false]) }
        wda.set("POST /wda/apps/activate") { [weak wda] _ in
            try await Task.sleep(for: .milliseconds(20))
            wda?.set("GET /wda/activeAppInfo") { _ in (200, ["value": ["bundleId": .string(bundle)]]) }
            wda?.source([("Button", "Search")], app: "WeChat")
            return (200, ["value": .null])
        }
        let trace = VoiceInputTrace()
        let result = await VoiceInputTrace.$current.withValue(trace) {
            await VoiceGlance.$navigation.withValue(true) {
                await core.tool("do", arguments: #"{"actions":[{"launch":"com.tencent.xin"}]}"#)
            }
        }
        XCTAssertFalse(result.isError, result.text)
        XCTAssertEqual(result.readApp, bundle)
        XCTAssertTrue(wda.bodies("POST /wda/tap").isEmpty)
        let timing = trace.snapshot
        XCTAssertEqual(timing.attempts, 1)
        let sent = try XCTUnwrap(timing.attemptedMS)
        let received = try XCTUnwrap(timing.acknowledgedMS)
        XCTAssertGreaterThanOrEqual(received, sent + 19)
        XCTAssertNil(VoiceInputTrace.current)
    }

    func testProtectedAppUnknownAppAndCompoundCommandNeverReachDriver() async {
        let (core, wda, _) = makeCore {
            $0.resolveInstalledApp = { $0 }
            $0.sensitive.guardedApps = ["com.tencent.xin"]
        }
        wda.set("GET /wda/locked") { _ in (200, ["value": false]) }
        let trace = VoiceInputTrace()
        await VoiceInputTrace.$current.withValue(trace) {
            _ = await core.tool("look", arguments: "{}")
            for command in [#"{"actions":[{"launch":"com.tencent.xin"}]}"#,
                            #"{"actions":[{"launch":"com.example.untrusted"}]}"#,
                            #"{"actions":[{"launch":"com.apple.mobilenotes"},{"tap":1}]}"#] {
                let result = await VoiceGlance.$navigation.withValue(true) {
                    await core.tool("do", arguments: command)
                }
                XCTAssertTrue(result.isError, result.text)
            }
        }
        XCTAssertEqual(trace.snapshot.attempts, 0)
        XCTAssertNil(trace.snapshot.acknowledgedMS)
        XCTAssertTrue(wda.bodies("POST /wda/apps/activate").isEmpty)
    }

    func testFailedInputCannotReportAcknowledgment() async {
        let (core, wda, _) = makeCore()
        wda.set("GET /wda/locked") { _ in (200, ["value": false]) }
        wda.set("POST /wda/homescreen") { _ in (500, ["value": ["error": "unknown error"]]) }
        let trace = VoiceInputTrace()
        let result = await VoiceInputTrace.$current.withValue(trace) {
            await VoiceGlance.$navigation.withValue(true) {
                await core.tool("do", arguments: #"{"actions":[{"button":"home"}]}"#)
            }
        }
        XCTAssertTrue(result.isError, result.text)
        XCTAssertNotNil(trace.snapshot.attemptedMS)
        XCTAssertNil(trace.snapshot.acknowledgedMS)
    }
}
