import Foundation

/// `-satoInProcess web -satoProbeModelURL URL -satoProbeModel ID -satoProbeTask TEXT`: Sato's own browser
/// end to end in the app (ESP-145), with no phone automation. The chat is pointed at an
/// OpenAI-compatible endpoint (or, with `-satoProbeProvider gemini`, at that provider as the owner sets
/// it up in Accounts & Models), gets the task as if the owner had typed it, and the agent works the
/// website in Sato's browser on screen. The tool calls, replies and browser steps go to
/// Documents/web-probe.json. `-satoProbeTakeOver S` takes the page over S seconds after the task starts
/// and hands it back `-satoProbeHold` seconds later; `-satoProbeStop S` presses Stop S seconds in. Both
/// run what the panel's buttons run.
@MainActor
enum WebDemo {
    static func run() async {
        let defaults = UserDefaults.standard
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        if let provider = defaults.string(forKey: "satoProbeProvider").flatMap(ModelProvider.init(rawValue:)) {
            // On a simulator debug build, a key left in Documents/probe-key by whoever runs the probe goes
            // to the keychain, as pasting it in Accounts & Models would; the file goes at once. Elsewhere
            // the probe uses the key the owner already saved.
            #if DEBUG && targetEnvironment(simulator)
            let file = documents.appendingPathComponent("probe-key")
            if let key = try? String(contentsOf: file, encoding: .utf8) { try? ModelKeys.save(key, for: provider) }
            try? FileManager.default.removeItem(at: file)
            #endif
            ModelKeys.selectedProvider = provider
            if let model = defaults.string(forKey: "satoProbeModel") { ModelKeys.selectedModel = model }
        } else {
            ModelKeys.customURL = defaults.string(forKey: "satoProbeModelURL") ?? "http://127.0.0.1:8765/v1"
            ModelKeys.customModel = defaults.string(forKey: "satoProbeModel") ?? "sato-mock"
            ModelKeys.selectedProvider = .custom
        }
        guard let chat = AskSato.chat else { write(["error": "no chat"]); return }
        // Time for the screen recording to start on a calm chat.
        try? await Task.sleep(for: .seconds(max(1, defaults.double(forKey: "satoProbeWait"))))
        chat.newConversation()
        let task = defaults.string(forKey: "satoProbeTask") ?? "Find showtimes for Dune on Fandango."
        let started = Date()
        chat.send(task)
        var events: [String] = []
        let takeOver = defaults.double(forKey: "satoProbeTakeOver"), stop = defaults.double(forKey: "satoProbeStop")
        if takeOver > 0 {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(takeOver))
                SatoBrowser.shared.takeOver()
                events.append("took over at \(Int(Date().timeIntervalSince(started))) s")
                try? await Task.sleep(for: .seconds(max(2, defaults.double(forKey: "satoProbeHold"))))
                SatoBrowser.shared.handBack()
                events.append("handed back at \(Int(Date().timeIntervalSince(started))) s")
            }
        }
        if stop > 0 {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(stop))
                chat.stop()
                SatoBrowser.shared.taskStopped()
                events.append("stopped at \(Int(Date().timeIntervalSince(started))) s")
            }
        }
        for _ in 0..<2400 where chat.running { try? await Task.sleep(for: .milliseconds(250)) }
        let seconds = Date().timeIntervalSince(started)
        write([
            "task": task,
            "seconds": seconds,
            "running": chat.running,
            "provider": ModelKeys.selectedProvider.rawValue,
            "model": ModelKeys.selectedModel,
            "hasKey": ModelKeys.hasUsableKey,
            "events": events,
            "calls": chat.savedCalls.map { ["name": $0.name, "ok": $0.ok, "ms": $0.ms, "arguments": String($0.arguments.prefix(300)), "answer": String($0.answer.prefix(600))] },
            "replies": chat.entries.compactMap { if case .sato(let text) = $0.kind { text } else { nil } },
            "problems": chat.entries.compactMap { if case .note(.problem(let why)) = $0.kind { why } else { nil } },
            "steps": SatoBrowser.shared.steps.map { ["text": $0.text, "state": "\($0.state)", "ms": $0.ms] },
            "page": SatoBrowser.shared.webView.url?.absoluteString ?? "",
        ])
    }

    private static func write(_ object: [String: Any]) {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: documents.appendingPathComponent("web-probe.json"))
    }
}
