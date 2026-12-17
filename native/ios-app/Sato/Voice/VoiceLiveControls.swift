#if os(iOS) && canImport(ScreenCaptureKit)
import SwiftUI

@available(iOS 27, *)
struct VoiceLiveControls: View {
    let voice: VoiceModel
    let call: UUID
    private let share = VoiceScreenShare.shared
    @State private var confirming = false
    @State private var choosingLimit = false

    var body: some View {
        let selected = share.owner == call
        VStack(alignment: .leading, spacing: 4) {
            if !voice.goalTracker.parked.isEmpty {
                Label {
                    if voice.goalTracker.parked.count == 1 {
                        Text("1 task paused. Say “back to the previous task”.")
                    } else {
                        Text("2 tasks paused. Say “back to the previous task”.")
                    }
                } icon: {
                    Image(systemName: "square.stack")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("composer.talk.parkedTasks")
            }
            if let stage = voice.contactStage { ContactProgress(stage: stage) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions(selected) }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 4) { actions(selected) }
            }
            Button {
                choosingLimit = true
            } label: {
                Label {
                    idleLabel(voice.backgroundWait)
                } icon: {
                    Image(systemName: "timer")
                }
            }
            .buttonStyle(.borderless)
            .font(.footnote)
            .accessibilityIdentifier("composer.talk.backgroundWait")
            .confirmationDialog("Background idle time", isPresented: $choosingLimit, titleVisibility: .visible) {
                ForEach(VoiceIdlePolicy.Limit.allCases, id: \.rawValue) { limit in
                    Button {
                        voice.setBackgroundWait(limit, for: call)
                    } label: {
                        idleLabel(limit)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("For this call, the microphone and any active screen sharing can stay on during silence in the background. The next call resets to 1 minute.")
            }
            if let sample = voice.firstInputLatency {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 3) {
                        if sample.local { Text("On-device shortcut") }
                        else { Text("Model request") }
                        if let estimate = sample.signalToFinal {
                            Text("Mic activity to transcript (estimated) \(estimate) ms")
                        }
                        Text("Transcript to tool \(sample.finalToTool) ms")
                        Text("Checks before input \(sample.toolToInput) ms")
                        Text("First input to tool result \(sample.inputToResult) ms")
                        Text("Timing shows an input attempt. Check the screen for the outcome.")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Label("Transcript to first input \(sample.finalToInput) ms", systemImage: "speedometer")
                }
                .font(.footnote.monospacedDigit())
                .accessibilityIdentifier("composer.talk.firstInputTiming")
            }
            if share.failed {
                Text("Screen sharing unavailable. Voice is still on.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .alert("Share this display with ChatGPT?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Choose Display") {
                guard voice.chatGPTScreenSession == call, !voice.phoneActionsPaused else { return }
                share.choose(for: call)
            }
        } message: {
            Text("Sato keeps up to six seconds of display images in memory, including notifications and other apps. When ChatGPT requests a previous view, it receives one earlier image with the current screen. Stop sharing clears the buffer. Ordinary phone tools can still read the current screen.")
        }
    }

    @ViewBuilder private func idleLabel(_ limit: VoiceIdlePolicy.Limit) -> some View {
        switch limit {
        case .standard: Text("1 min idle in background")
        case .fiveMinutes: Text("5 min idle in background")
        case .fifteenMinutes: Text("15 min idle in background")
        }
    }

    @ViewBuilder private func actions(_ selected: Bool) -> some View {
        Button {
            if selected { share.stop(for: call) } else { confirming = true }
        } label: {
            if selected {
                if share.running {
                    Label("Stop Sharing", systemImage: "stop.circle.fill")
                } else {
                    Label("Cancel Sharing", systemImage: "xmark.circle")
                }
            } else {
                Label("Share Screen", systemImage: "rectangle.on.rectangle")
            }
        }
        .tint(selected ? Color.red : Color.accentColor)
        .disabled(!selected && (voice.phoneActionsPaused || share.owner != nil))
        .accessibilityIdentifier("composer.talk.share")
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        Button {
            voice.togglePhoneActions()
        } label: {
            if voice.phoneActionsPaused {
                Label("Resume Actions", systemImage: "play.fill")
            } else {
                Label("Pause Actions", systemImage: "pause.fill")
            }
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(voice.phoneActionsPaused ? .green : .primary)
        .accessibilityIdentifier("composer.talk.pauseActions")
    }
}
#endif
