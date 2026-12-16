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
}
