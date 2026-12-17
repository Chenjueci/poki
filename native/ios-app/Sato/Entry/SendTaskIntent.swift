import AppIntents

/// Starts a task in Sato's chat without opening Sato, the way a reply from Sato's notification does.
/// Ordinary tasks can open the chat if they need attention. Split View tasks report an error in the
/// shortcut itself so a failed start cannot replace one of the owner's two apps.
///
/// Siri AI (iOS 27.3, Siri AI Developer Preview) calls it as a tool: "Hey Siri, ask Sato to …" hands
/// the request over in the person's words. Siri reads the title and the descriptions below, so they
/// are written for someone who has never seen Sato. A tool makes Sato's App Shortcuts unavailable
/// to Siri (they stay in Spotlight, Shortcuts and the Action Button), so every action Siri used to
/// reach through them is a tool too: Talk to Sato and Sato Anytime.
struct SendTaskToSatoIntent: ForegroundContinuableIntent {
    private struct SplitViewStartError: LocalizedError {
        let words: LocalizedStringResource
        var errorDescription: String? { String(localized: words) }
    }

    static let title = LocalizedStringResource("Send Task to Sato", table: "Entry")
    static let description = IntentDescription(LocalizedStringResource("Gives Sato a task to do on this iPhone. Sato is an assistant that uses the apps on this iPhone the way you would, tapping and typing for you, and tells you when it is done.", table: "Entry"))
    static let openAppWhenRun = false
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }
    // The Action Button and the Lock Screen work while the iPhone is locked: no task starts before it is unlocked.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("Task", table: "Entry"),
               description: LocalizedStringResource("What Sato should do, in your own words, with every detail you gave, such as the app to use, names, times and amounts.", table: "Entry"),
               requestValueDialog: IntentDialog(LocalizedStringResource("What should Sato do?", table: "Entry")))
    var task: String

    @Parameter(title: LocalizedStringResource("Use Split View", table: "Entry"),
               description: LocalizedStringResource("Off unless you ask for Split View. When on, Sato works in the two apps open side by side.", table: "Entry"),
               default: false)
    var inSplitView: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Send \(\.$task) to Sato", table: "Entry") { \.$inSplitView }
    }

    init() {}

    // Started, it ends with nothing to answer: you tapped Done once for the task, and Sato's
    // notification says when it is done. A sentence back would wait for a second Done.
    @MainActor
    func perform() async throws -> some IntentResult {
        guard let chat = AskSato.chat, let app = AskSato.app else {
            return try await needsAttention(LocalizedStringResource("Sato wasn’t ready. Try again in a moment.", table: "Entry"))
        }
        if chat.running || ChatModel.delegatedBusy != nil || app.voice.isOn {
            let words = inSplitView ? LocalizedStringResource("Sato is busy. Wait for the current task to finish and try again.", table: "Entry")
                : LocalizedStringResource("Sato is still busy, so this task didn’t start. Here is what Sato is doing.", table: "Entry")
            return try await needsAttention(words)
        }
        if inSplitView, !app.sessionOn || app.automationPath != .inProcess {
            return try await needsAttention(LocalizedStringResource("Turn on Sato with on-device automation, then open the two apps in Split View and run the shortcut again.", table: "Entry"))
        }
        if inSplitView, !ModelKeys.hasUsableKey {
            return try await needsAttention(LocalizedStringResource("Choose a model in Sato’s settings, then return to Split View and try again.", table: "Entry"))
        }
        AppLog.shared.add("chat", "\(inSplitView ? "Split View task" : "task") from a shortcut (\(task.count) characters)")
        chat.send(task, inSplitView: inSplitView)
        guard chat.running else {
            return try await needsAttention(LocalizedStringResource("Sato couldn’t start the task. The chat says why.", table: "Entry"))
        }
        guard app.sessionOn else {
            return try await needsAttention(LocalizedStringResource("Sato started the task. Turn Sato on so it can act on the phone.", table: "Entry"))
        }
        return .result()
    }

    @MainActor
    private func needsAttention(_ words: LocalizedStringResource) async throws -> IntentResultContainer<Never, Never, Never, Never> {
        if inSplitView { throw SplitViewStartError(words: words) }
        SatoEntry.shared.ask(.show)
        if #available(iOS 26.0, *) {
            try await continueInForeground(IntentDialog(words), alwaysConfirm: false)
        } else {
            throw needsToContinueInForegroundError(IntentDialog(words), continuation: nil)
        }
        return .result()
    }
}

/// Sato's actions in Shortcuts, Spotlight and Siri, and the shortcuts the Action Button can run.
struct SatoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TalkToSatoIntent(),
                    phrases: ["Talk to \(.applicationName)", "Start talking to \(.applicationName)"],
                    shortTitle: LocalizedStringResource("Talk to Sato", table: "Entry"), systemImageName: "waveform.circle")
        AppShortcut(intent: TalkHereIntent(),
                    phrases: ["\(.applicationName) Anytime", "Talk to \(.applicationName) without leaving this app"],
                    shortTitle: LocalizedStringResource("Sato Anytime", table: "Entry"), systemImageName: "waveform.badge.mic")
        AppShortcut(intent: SendTaskToSatoIntent(),
                    phrases: ["Send a task to \(.applicationName)", "Give \(.applicationName) a task"],
                    shortTitle: LocalizedStringResource("Send Task", table: "Entry"), systemImageName: "paperplane")
    }

    static let shortcutTileColor: ShortcutTileColor = .blue
}

#if SATO_SIRI_TOOLS
// A tool for Siri AI. This is what @AppIntent(.tool) adds, written out: the macro needs iOS 27.3,
// and Sato runs from iOS 18, so only the conformance is limited to 27.3 and the intent stays
// available (with its App Shortcut and control) on earlier versions.
@available(iOS 27.3, *)
extension SendTaskToSatoIntent: ToolIntent {}
#endif
