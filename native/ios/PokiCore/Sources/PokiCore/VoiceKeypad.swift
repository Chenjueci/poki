import Foundation

extension Computer {
    struct VoiceKeypadResult {
        let sent: [String]
        let error: String?
    }

    /// nil means this is an ordinary batch. Once a calculator sequence has been
    /// recognized, a failed freshness check or an uncertain delivery never falls
    /// back to tapping the same keys individually.
    func voiceKeypad(_ actions: [JSON], until: Double) async -> VoiceKeypadResult? {
        guard config.supportsVoiceKeypadBatch, config.quickRead(), (2...6).contains(actions.count),
              lastForeground?.bundleID == "com.apple.calculator", !hasSelectedVoicePane,
              Self.isNumericKeypad(lastAll), Self.safeVoiceLayout(lastAll),
              !lastAll.contains(where: { $0.type == "Keyboard" }), !config.sensitive.isGuardedApp(lastForeground?.bundleID)
        else { return nil }

        let allowed = Set("0123456789.+−-×÷=".map(String.init))
        var paths: [JSON] = []
        var labels: [String] = []
        for (index, action) in actions.enumerated() {
            guard action.object?.count == 1, case .number(let n) = action["tap"],
                  let ref = Int(exactly: n), let element = refs[ref], element.enabled, !element.fromPicture,
                  Self.keypadControlTypes.contains(element.type), let label = element.label, allowed.contains(label),
                  lastAll.filter({ Self.keypadControlTypes.contains($0.type) && $0.label == label }).count == 1,
                  let p = try? point(action["tap"]), element.frame.contains(p) else { return nil }
            // InProcessWDA treats each source as one path, so every tap has its
            // own down and up. Repeated downs on one path would form a drag.
            let steps: [JSON] = [
                ["type": "pause", "duration": .number(Double(index * 95))],
                ["type": "pointerMove", "duration": 0, "x": .number(p.x), "y": .number(p.y)],
                ["type": "pointerDown", "button": 0],
                ["type": "pause", "duration": 45],
                ["type": "pointerUp", "button": 0]
            ]
            paths.append(["type": "pointer", "id": .string("key-\(index)"),
                          "parameters": ["pointerType": "touch"], "actions": .array(steps)])
            labels.append("tap \(ref) \"\(label)\" (sent, grouped)")
        }
        let state = host.currentRunner
        guard availableToVoice(), until - now() > 2, await followUnlocked(),
              let fresh = try? await runner.tree(timeout: 0.55, format: config.treeFormat, countsAsMiss: false, appAfterSource: true),
              fresh.foreground.pokiPane == nil, fresh.foreground.bundleID == "com.apple.calculator",
              fresh.elements == lastAll, availableToVoice(), host.currentRunner == state,
              sensitiveSteps(actions).isEmpty, await followUnlocked(), host.currentRunner == state,
              until - now() > 0.9, !PhoneOperationCancellation.stopped else {
            return VoiceKeypadResult(sent: [], error: "not_sent: calculator keys could not be verified. Read again before continuing.")
        }
        do {
            _ = try await runner.input("/actions", ["actions": .array(paths)], timeout: min(3, until - now()))
            for action in actions {
                if let recorded = recordable(action) { trace.append(recorded) }
            }
            return VoiceKeypadResult(sent: labels, error: nil)
        } catch {
            return VoiceKeypadResult(sent: [], error: "unknown: calculator input interrupted. Read the result before retrying. Some keys may have landed.")
        }
    }
}
