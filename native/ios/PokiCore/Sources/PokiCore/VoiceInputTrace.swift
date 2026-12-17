import Foundation

/// Only owner-voice navigation can use these installed apps. The regular
/// approval checks and the device's protected app list still apply.
public enum VoiceLaunchApp: String, Sendable, CaseIterable {
    case calculator = "com.apple.calculator"
    case clock = "com.apple.mobiletimer"
    case weChat = "com.tencent.xin"
    case notes = "com.apple.mobilenotes"
    case calendar = "com.apple.mobilecal"
    case reminders = "com.apple.reminders"
    case safari = "com.apple.mobilesafari"
    case settings = "com.apple.Preferences"
}

/// Elapsed time is measured at the runner boundary, independently of model
/// output. An acknowledged request alone cannot establish a screen change.
public final class VoiceInputTrace: Sendable {
    public struct Snapshot: Sendable {
        public fileprivate(set) var attemptedMS: UInt64?
        public fileprivate(set) var acknowledgedMS: UInt64?
        public fileprivate(set) var attempts = 0
    }

    @TaskLocal public static var current: VoiceInputTrace?
    private let storage = LockedBox(Snapshot())
    public init() {}
    public var snapshot: Snapshot { storage.value }

    func submitted() {
        let time = DispatchTime.now().uptimeNanoseconds / 1_000_000
        storage.update {
            $0.attempts += 1
            if $0.attemptedMS == nil { $0.attemptedMS = time }
        }
    }

    func acknowledged() {
        let time = DispatchTime.now().uptimeNanoseconds / 1_000_000
        storage.update {
            if $0.attemptedMS != nil, $0.acknowledgedMS == nil { $0.acknowledgedMS = time }
        }
    }
}
