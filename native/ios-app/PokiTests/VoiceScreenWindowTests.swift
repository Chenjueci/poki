import Foundation
import XCTest
@testable import Poki

final class VoiceScreenWindowTests: XCTestCase {
    func testOnlyAnExplicitLookCanAskForOneEarlierFrame() {
        XCTAssertEqual(VoiceScreenWindow.requestedSeconds(tool: "look", arguments: #"{"recent_seconds":2}"#), 2)
        XCTAssertNil(VoiceScreenWindow.requestedSeconds(tool: "do", arguments: #"{"recent_seconds":2}"#))
        for invalid in ["{}", "{", #"{"recent_seconds":true}"#, #"{"recent_seconds":-1}"#,
                        #"{"recent_seconds":6}"#, #"{"recent_seconds":"2"}"#, #"{"recent_seconds":1.3}"#] {
            XCTAssertNil(VoiceScreenWindow.requestedSeconds(tool: "look", arguments: invalid))
        }
    }

    func testRevokeWhileWaitingAndNeverUseFutureFrames() {
        var buffer = VoiceScreenWindow()
        buffer.append(Data([1]), at: 5)
        let ticket = buffer.request(seconds: 2, at: 7)
        buffer.append(Data([2]), at: 7)
        let content = buffer.history(for: ticket, at: 8)
        XCTAssertEqual(content.compactMap { $0["type"] as? String }, ["inputText", "inputImage", "inputText"])
        XCTAssertEqual(content.compactMap { $0["imageUrl"] as? String }, ["data:image/jpeg;base64,AQ=="])
        XCTAssertTrue((content.first?["text"] as? String)?.contains("3000 ms") == true)
        buffer = VoiceScreenWindow()
        buffer.append(Data([3]), at: 5)
        XCTAssertTrue(buffer.history(for: ticket, at: 8).isEmpty)
    }

    func testFreshnessFrameRateByteLimitAndExpiry() {
        var buffer = VoiceScreenWindow()
        buffer.append(Data([1]), at: 0)
        buffer.append(Data([2]), at: 0.1)
        buffer.append(Data(repeating: 3, count: VoiceScreenWindow.maxBytes + 1), at: 2)
        let ticket = buffer.request(seconds: 1, at: 1.5)
        XCTAssertEqual(buffer.history(for: ticket, at: 1.5).compactMap { $0["imageUrl"] as? String },
                       ["data:image/jpeg;base64,AQ=="])
        XCTAssertTrue(buffer.history(for: buffer.request(seconds: 1, at: 3), at: 3).isEmpty)
        XCTAssertTrue(buffer.history(for: ticket, at: 6).isEmpty)
        buffer.prune(at: 6)
        XCTAssertTrue(buffer.history(for: ticket, at: 1.5).isEmpty)
    }

    func testBurstExpiresAndConstraintsWinEvenAfterMoreActivity() {
        var sampler = VoiceFrameSampler()
        sampler.boost(at: 0)
        var samples = [Int]()
        for tick in 0...180 {
            let time = Double(tick) / 60
            if sampler.due(at: time, constrained: false) {
                samples.append(tick)
                sampler.sampled(at: time)
            }
        }
        XCTAssertEqual(Array(samples.prefix(8)), Array(stride(from: 0, to: 120, by: 15)))
        XCTAssertEqual(samples.count, 9)
        XCTAssertGreaterThanOrEqual(samples.last ?? 0, 162)
        sampler.boost(at: 3)
        XCTAssertFalse(sampler.due(at: 3.25, constrained: true))
        XCTAssertTrue(sampler.due(at: 3.25, constrained: false))
        XCTAssertTrue(sampler.due(at: 3.8, constrained: true))
        XCTAssertFalse(sampler.due(at: 1, constrained: false))
        XCTAssertFalse(sampler.due(at: .infinity, constrained: false))
    }

    func testBurstKeepsUsefulHistoryWithinTheOriginalByteBudget() {
        var small = VoiceScreenWindow()
        var large = VoiceScreenWindow()
        let jpeg = Data(repeating: 1, count: VoiceScreenWindow.maxBytes)
        for tick in 0..<48 {
            let time = Double(tick) / 4
            small.append(Data([UInt8(tick)]), at: time)
            large.append(jpeg, at: time)
            XCTAssertLessThanOrEqual(large.retainedBytes, 6 * VoiceScreenWindow.maxBytes)
            XCTAssertLessThanOrEqual(small.frameCount, 24)
        }
        XCTAssertEqual(small.frameCount, 24)
        XCTAssertEqual(large.frameCount, 6)
        let now = 11.875
        let past = small.history(for: small.request(seconds: 1, at: now), at: now)
        XCTAssertTrue((past.first?["text"] as? String)?.contains("1125 ms") == true)
        for seconds in 1...5 {
            let ticket = large.request(seconds: seconds, at: now)
            XCTAssertFalse(large.history(for: ticket, at: now).isEmpty)
        }
        small.prune(at: 17.75)
        XCTAssertEqual(small.retainedBytes, 0)
    }

    func testOnlyTheCurrentForegroundCallCanExtendTheIdleLimit() {
        var policy = VoiceIdlePolicy()
        let call = UUID(), other = UUID()
        XCTAssertEqual(policy.limit(for: call).duration, .seconds(60))
        policy.select(.fifteenMinutes, for: call, active: call, inBackground: true)
        policy.select(.fiveMinutes, for: call, active: other, inBackground: false)
        XCTAssertEqual(policy.limit(for: call), .standard)
        policy.select(.fiveMinutes, for: call, active: call, inBackground: false)
        XCTAssertEqual(policy.limit(for: call).duration, .seconds(300))
        policy.select(.fifteenMinutes, for: call, active: call, inBackground: false)
        XCTAssertEqual(policy.limit(for: call).duration, .seconds(900))
        XCTAssertEqual(policy.limit(for: other), .standard)
        XCTAssertEqual(policy.limit(for: nil), .standard)
        policy.select(.standard, for: call, active: call, inBackground: false)
        XCTAssertEqual(policy.limit(for: call), .standard)
    }
}
