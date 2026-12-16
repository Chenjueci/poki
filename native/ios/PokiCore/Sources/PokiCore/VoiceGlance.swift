import Foundation

/// A one-use read-ahead for a single utterance in a shared voice call.
/// Only the real look can number controls, update evidence or return a picture.
public final class VoiceGlance: Sendable {
    @TaskLocal public static var current: VoiceGlance?
    @TaskLocal public static var navigation = false
    static let lifetime = 0.7

    struct Sample: Sendable {
        let source: ObjectIdentifier
        let generation: UInt64
        let state: RunnerState
        let began: Double
        let foreground: Foreground
        let elements: [Element]
        let png: Data
    }

    private let storage = LockedBox<(closed: Bool, sample: Sample?)>((false, nil))
    public init() {}
    public func revoke() { storage.value = (true, nil) }
    var open: Bool { !storage.value.closed }

    func save(_ sample: Sample) {
        storage.update { if !$0.closed { $0.sample = sample } }
        let expiry = sample.began + Self.lifetime
        Task { [weak self] in
            await sleep(seconds: max(0, expiry - now()))
            self?.revoke()
        }
    }

    func take() -> Sample? {
        storage.update { state in
            defer { state.sample = nil }
            return state.closed ? nil : state.sample
        }
    }
}

extension Computer {
    func availableToVoice() -> Bool {
        !PhoneOperationCancellation.stopped && host.currentRunner.isRunning &&
            !handoffWaiting && approvals.pending == nil && !hasLocalWorkspace &&
            !hasSelectedVoicePane && (beginsTask() || (origin?.session == nil && recordingTask == "owner-voice"))
    }

    func voiceFront() async -> String? {
        guard let info = try? await runner.raw("GET", "/wda/activeAppInfo", timeout: 0.25, countsAsMiss: false),
              let bundle = info["bundleId"]?.string, !bundle.isEmpty, bundle != "com.apple.springboard",
              !config.isPoki(Foreground(bundleID: bundle)), !config.sensitive.isGuardedApp(bundle) else { return nil }
        return bundle
    }

    static func safeVoiceLayout(_ elements: [Element]) -> Bool {
        !elements.isEmpty && !elements.contains { $0.isSecure || ["Alert", "Sheet", "Popover"].contains($0.type) }
    }

    func prepareVoiceGlance(_ glance: VoiceGlance) async {
        let start = now(), state = host.currentRunner
        guard glance.open, availableToVoice(), runner.hasSession, runner.busyWith == nil,
              await followUnlocked(), let bundle = await voiceFront(), glance.open else { return }
        async let shot = try? runner.captureScreen(timeout: 0.4, countsAsMiss: false)
        guard let tree = try? await runner.tree(timeout: 0.4, format: config.treeFormat, countsAsMiss: false, appAfterSource: true),
              tree.foreground.bundleID == bundle, tree.foreground.pokiPane == nil, Self.safeVoiceLayout(tree.elements),
              let picture = await shot, picture.companion == nil, !picture.data.isEmpty, picture.data.count <= 8 * 1024 * 1024,
              availableToVoice(), state == host.currentRunner, now() - start < VoiceGlance.lifetime else { return }
        glance.save(.init(source: ObjectIdentifier(self), generation: actionGeneration, state: state,
                          began: start, foreground: tree.foreground, elements: tree.elements, png: picture.data))
    }

    /// A fresh screenshot is always required. A changed pixel, app, runner or input
    /// invalidates the speculative tree. On a miss the regular look runs normally.
    func consumeVoiceGlance() async -> Reading? {
        guard let glance = VoiceGlance.current, let sample = glance.take(),
              sample.source == ObjectIdentifier(self), actionGeneration == sample.generation,
              host.currentRunner == sample.state, availableToVoice(), runner.hasSession,
              now() - sample.began < VoiceGlance.lifetime else { return nil }
        let started = now()
        async let front = voiceFront()
        guard let shot = try? await runner.captureScreen(timeout: 0.35, countsAsMiss: false), shot.companion == nil, shot.data == sample.png,
              let bundle = await front, bundle == sample.foreground.bundleID, await followUnlocked(),
              glance.open, availableToVoice(), host.currentRunner == sample.state,
              now() - sample.began < VoiceGlance.lifetime else { return nil }
        var reading = Reading()
        reading.foreground = sample.foreground
        reading.elements = sample.elements
        reading.treeAt = sample.began
        reading.png = shot.data
        reading.firstPictureStartedAt = shot.startedAt
        reading.firstPictureAt = shot.finishedAt
        reading.ms = Int((now() - started) * 1000)
        return reading
    }
}

extension Computer {
    /// Only the app can enter this path. It has no MCP argument. The ordinary
    /// approval and fresh-screen rules continue to apply inside act().
    func voiceNavigationCheck(_ actions: [JSON], until: Double) async -> Bool {
        guard availableToVoice(), actions.count == 1, let action = actions.first,
              action.object?.count == 1, await followUnlocked() else { return false }
        if action["button"] == "home" { return true }
        if let app = action["launch"]?.string {
            return ["com.apple.calculator", "com.apple.mobiletimer"].contains(app) &&
                !config.sensitive.isGuardedApp(app) && config.resolveInstalledApp(app) == app
        }
        guard action["swipe"] == "up" || action["swipe"] == "down",
              let bundle = await voiceFront() else { return false }
        // A local scroll needs controls, not an image for the model. Only
        // capture before scrolling when validating an existing speculative read.
        let read = await look(full: false, local: true, localTask: "owner-voice",
                              wantPicture: VoiceGlance.current?.open == true)
        guard !read.isError, !read.waitingForOwner, read.readApp == bundle,
              Self.safeVoiceLayout(lastAll), let at = lastTreeAt, now() - at < 1, now() < until,
              availableToVoice() else { return false }
        return !PhoneOperationCancellation.stopped
    }
}
