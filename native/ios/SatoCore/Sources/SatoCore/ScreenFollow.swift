import Foundation

/// A single read-only long poll. Probe trees never replace the numbered controls
/// or count as action evidence. Only the final ordinary look can do that.
extension Computer {
    static let followLimitMS = 4000

    enum FollowResult {
        case changed, elapsed, unavailable, stop
    }

    func followLayout(milliseconds: Int, until: Double) async -> FollowResult {
        guard let screen = size, let bundle = lastForeground?.bundleID, !bundle.isEmpty,
              let baseline = lastTree, !baseline.isEmpty,
              let lastTreeAt, now() - lastTreeAt < 30 else { return .unavailable }
        let deadline = min(now() + Double(milliseconds) / 1000, until - config.readTimeout - 0.3)
        let runnerState = host.currentRunner
        var candidate: String?
        var delay = 0.055
        var samples = 0
        while deadline - now() > 0.045 {
            guard !PhoneOperationCancellation.stopped, !handoffWaiting, approvals.pending == nil,
                  host.currentRunner == runnerState, runnerState.isRunning, await followUnlocked() else { return .stop }
            let budget = min(config.readTimeout, deadline - now())
            guard budget > 0.04 else { break }
            guard let tree = try? await runner.tree(timeout: budget, format: config.treeFormat,
                                                    countsAsMiss: false, appAfterSource: true) else { return .unavailable }
            guard tree.foreground.bundleID == bundle, tree.foreground.satoPane == nil else { return .stop }
            let visible = listable(tree.elements, screen)
            let signature = visible.map { "\($0.key)\($0.stateMark)@\($0.frame.described)" }.joined(separator: "\n")
            samples += 1
            if !signature.isEmpty && signature != baseline {
                if candidate == signature { return .changed }
                candidate = signature
                // A second matching read is still mandatory. Confirm a candidate
                // quickly, backing off while the page stays unchanged.
                delay = 0.035
            } else {
                candidate = nil
            }
            await sleep(seconds: min(delay, max(0, deadline - now())))
            delay = min(0.20, delay * 1.6)
        }
        return samples > 0 ? .elapsed : .unavailable
    }

    /// Unlike an ordinary look, following requires positive evidence of an
    /// unlocked phone and never attempts to unlock it.
    func followUnlocked() async -> Bool {
        if let transport = runner.transport as? DirectAutomationTransport {
            return (try? await transport.fetchDirectLocked(timeout: 0.3)) == false
        }
        let state = try? await runner.raw("GET", "/wda/locked", timeout: 0.3, countsAsMiss: false)
        return state == .bool(false)
    }
}
