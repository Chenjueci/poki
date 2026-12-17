import SwiftUI
import UIKit

enum SatoMood: String, CaseIterable {
    case ready, thinking
    case onYourPhone = "on-your-phone"
    case checking
    case needsYou = "needs-you"
    case yourTurn = "your-turn"
    case done, tripped, paused
    case cantReach = "cant-reach"
    case listening, speaking, hello

    /// The status word for this face, from the one table of them (`StatusWord`, Shared, which the
    /// widget extension reads too). Standard product language with no subject: "Ready", "Paused".
    var word: String { status.text }

    var status: StatusWord {
        switch self {
        case .ready: .ready
        case .thinking: .thinking
        case .onYourPhone: .running
        case .checking: .checking
        // A step waits for the owner's Allow (an approval).
        case .needsYou: .needsApproval
        case .yourTurn: .needsYourAction
        case .done: .done
        case .tripped: .error
        // The owner's pause: it starts again when you or an agent asks.
        case .paused: .paused
        case .cantReach: .disconnected
        case .listening: .listening
        case .speaking: .speaking
        case .hello: .notSetUp
        }
    }

    /// Blue while it is Sato's own business; amber when it waits for you, green for done, red for a
    /// problem, grey asleep.
    var dot: Color {
        switch self {
        case .needsYou, .yourTurn: Tint.amber
        case .done: Tint.green
        case .tripped, .cantReach: Tint.red
        case .paused: Color(.tertiaryLabel)
        default: Tint.blue
        }
    }

    var ground: Color { Color(hex: 0x101931) }

    static func image(_ mood: SatoMood, small: Bool) -> UIImage? {
        UIImage(named: "SatoIcon")
    }

    static func cutout(_ mood: SatoMood, small: Bool) -> UIImage? {
        UIImage(named: "Signal")
    }

}

/// What the bear shows and says now.
struct SatoStatus: Equatable {
    var mood: SatoMood
    var word: String

    init(_ mood: SatoMood, word: String? = nil) {
        self.mood = mood
        self.word = word ?? mood.word
    }

    /// Read from what the app already knows, most pressing first: a live voice turn, a step waiting for
    /// your answer, a hand-over, a task under way, a problem, and at rest whether Sato is on.
    @MainActor static func current(model: AppModel, chat: ChatModel) -> SatoStatus {
        // The demo conversation (`-satoChat demo`) has no phone behind it: its own script says what shows.
        if chat.isDemo {
            if chat.demoAsk != nil { return SatoStatus(.needsYou) }
            if chat.running { return SatoStatus(running(chat.entries)) }
            return SatoStatus(DoneLinger.shared.showing ? .done : .ready)
        }
        if let sample = sample() { return sample }
        if model.preparingPhone, model.approvals.isEmpty, model.handoffText == nil {
            return SatoStatus(.thinking, word: AppLocalization.text("Preparing"))
        }
        let voice = model.voice
        // During a talk the picture stays the three-dimensional bear, with the talk's word beside it: the
        // flat listening and speaking faces carry sound waves the model does not have.
        if voice.isOn, let talk = voice.talkState {
            switch talk {
            case .connecting, .failed: break
            case .thinking: return SatoStatus(.thinking)
            case .acting: return SatoStatus(.onYourPhone)
            case .listening, .hearing, .speaking, .interrupted: return SatoStatus(.ready, word: talk.word)
            }
        }
        if !model.approvals.isEmpty { return SatoStatus(.needsYou) }
        if model.handoffText != nil { return SatoStatus(.yourTurn) }
        // The model asked the owner something and waits: the thinking bear, Sato's blue dot, its own word.
        if chat.waitingQuestion != nil { return SatoStatus(.thinking, word: StatusWord.needsAnswer.text) }
        if chat.running { return SatoStatus(running(chat.entries)) }
        // An outside agent has the phone (its own MCP session, or a task it handed to Sato).
        if model.currentCaller != nil { return SatoStatus(.onYourPhone) }
        if SetupIssueHint.runnerIssue(model: model) != nil { return SatoStatus(.cantReach) }
        if chat.canRetry { return SatoStatus(.tripped) }
        if DoneLinger.shared.showing { return SatoStatus(.done) }
        // Setup is open, unless only the loopback is missing and Sato can start without it (main's rule for Home).
        if !model.canStartTasks { return SatoStatus(.hello) }
        if !(model.sessionOn || model.wantsOn) { return SatoStatus(.paused, word: StatusWord.off.text) }
        // Standing by (after Turn On, after the idle minute, or after the owner's pause) is Ready: the
        // next task or agent request wakes it, and nothing is yours to do (the owner, 2026-11-13).
        return SatoStatus(.ready)
    }

    /// During a task: thinking until its first step shows, checking while the model weighs a sensitive
    /// step, on the phone for the rest. Not from `awaitingModel`, which flips at every step.
    private static func running(_ entries: [ChatEntry]) -> SatoMood {
        var acted = false
        for entry in entries.reversed() {
            switch entry.kind {
            case .you, .request, .answer: return acted ? .onYourPhone : .thinking
            case .note(.modelChecking): if !acted { return .checking }
            case .note(.approval(let note)): if !acted, note.state == .asking, note.byModel { return .checking }
            case .plan, .step: acted = true
            default: continue
            }
        }
        return acted ? .onYourPhone : .thinking
    }

    /// The boards' sample conversations (`-satoChat`), for screenshots: the face their scene shows.
    private static func sample() -> SatoStatus? {
        guard let scene = UserDefaults.standard.string(forKey: "satoChat") else { return nil }
        switch scene {
        case "empty", "rested": return SatoStatus(.ready)
        case "working": return SatoStatus(.onYourPhone)
        case "approval": return SatoStatus(.needsYou)
        case "handoff": return SatoStatus(.yourTurn)
        case "question", "questionApps", "questionMeaning": return SatoStatus(.thinking, word: StatusWord.needsAnswer.text)
        case "answered": return SatoStatus(.onYourPhone)
        case "failed", "setupHint": return SatoStatus(.tripped)
        case "paused": return SatoStatus(.paused)
        default: return SatoStatus(.done)
        }
    }
}

/// A task that ended well keeps the bear happy for a moment (the prototype's 4.5 s), then it is ready again.
@MainActor
@Observable
final class DoneLinger {
    static let shared = DoneLinger()
    private(set) var showing = false
    private var task: Task<Void, Never>?

    func celebrate() {
        showing = true
        task?.cancel()
        task = Task {
            try? await Task.sleep(for: .seconds(4.5))
            if !Task.isCancelled { showing = false }
        }
    }
}

/// The bear's face, square, on its own blue. `small` takes the avatar set.
struct SatoMark: View {
    var mood: SatoMood
    var small = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            mood.ground
            if let image = SatoMood.image(mood, small: small) {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
                    .id(mood)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.86).combined(with: .opacity))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.3, bounce: 0.55), value: mood)
        .accessibilityHidden(true)
    }
}

/// The bear as an avatar: its face on a rounded square with the app icon's corner (28 % of the side).
/// In dark, a hairline keeps the blue block's edge where a shadow would glow.
struct SatoAvatar: View {
    var size: CGFloat
    var mood: SatoMood = .ready

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        SatoMark(mood: mood, small: size <= 64)
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Tint.ring, lineWidth: 1))
    }
}

/// A dot and the status word: "● Ready".
struct SatoStatusLine: View {
    var status: SatoStatus
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(status.mood.dot).frame(width: 6, height: 6)
            Text(verbatim: status.word).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}
