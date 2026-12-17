#if os(iOS) && canImport(ScreenCaptureKit)
import AVFoundation
import CoreImage
import Observation
import SatoCore
import ScreenCaptureKit
import UIKit

/// The system picker grants display capture for one ChatGPT voice call.
/// The media graph never carries microphone or system audio.
@available(iOS 27, *)
@MainActor
@Observable
final class VoiceScreenShare: NSObject, SCStreamDelegate {
    static let shared = VoiceScreenShare()
    private(set) var owner: UUID?
    private(set) var running = false
    private(set) var failed = false
    @ObservationIgnored private var observer: PickerObserver?
    @ObservationIgnored private var stream: SCStream?
    @ObservationIgnored private var output: Output?
    @ObservationIgnored private var window = VoiceScreenWindow()
    @ObservationIgnored private var glance: VoiceGlance?
    @ObservationIgnored private var preparing: Task<Void, Never>?

    func discardGlance() {
        glance?.revoke()
        glance = nil
        preparing?.cancel()
        preparing = nil
    }

    func noteActivity(for call: UUID) {
        guard owner == call, running, !HistoryCapture.shared.screenOff else { return }
        output?.boost()
    }

    func readAhead(for call: UUID, prepare: @escaping @MainActor (VoiceGlance) async -> Void) {
        guard owner == call, running, !HistoryCapture.shared.screenOff else { return }
        noteActivity(for: call)
        discardGlance()
        let ticket = VoiceGlance()
        glance = ticket
        preparing = Task { @MainActor in
            guard !Task.isCancelled else { return }
            await prepare(ticket)
        }
    }

    func activeGlance(for call: UUID) -> VoiceGlance? {
        guard owner == call, running, !HistoryCapture.shared.screenOff else { return nil }
        return glance
    }

    @ObservationIgnored private var cleanup: Task<Void, Never>?

    func choose(for call: UUID) {
        guard owner == nil else { return }
        let picker = SCContentSharingPicker.shared
        guard picker.isAvailable, !AppAudioCapture.shared.isTransitioning, AppAudioCapture.shared.buffer == nil,
              !HistoryCapture.shared.screenOff else { failed = true; return }
        failed = false
        owner = call
        var config = SCContentSharingPickerConfiguration()
        config.showsMicrophoneControl = false
        config.showsCameraControl = false
        picker.defaultConfiguration = config
        let observer = PickerObserver()
        self.observer = observer
        picker.add(observer)
        picker.isActive = true
        picker.present(using: .display)
    }

    private func start(_ filter: SCContentFilter) async {
        guard owner != nil, stream == nil else { return }
        guard filter.style == .display else { stop(failed: true); return }
        let config = SCStreamConfiguration()
        config.capturesAudio = false
        let capture = SCStream(filter: filter, configuration: config, delegate: self)
        let sink = Output()
        stream = capture
        output = sink
        do {
            try capture.addStreamOutput(sink, type: .screen, sampleHandlerQueue: sink.queue)
            try await capture.startCapture()
            guard stream === capture else {
                try? await capture.stopCapture()
                return
            }
            running = true
            sink.boost()
            cleanup = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard let self, self.running else { return }
                    if HistoryCapture.shared.screenOff { self.stop(); return }
                    self.window.prune(at: ProcessInfo.processInfo.systemUptime)
                }
            }
        } catch {
            if stream === capture { stop(failed: true) }
        }
    }

    func stop(for call: UUID?) {
        if let call, owner == call { stop() }
    }

    func stop(failed: Bool = false) {
        guard owner != nil else { return }
        discardGlance()
        let previous = stream
        owner = nil
        running = false
        self.failed = failed
        cleanup?.cancel()
        cleanup = nil
        window = VoiceScreenWindow()
        stream = nil
        output = nil
        let picker = SCContentSharingPicker.shared
        if let observer { picker.remove(observer) }
        observer = nil
        picker.isActive = false
        if let previous { Task { try? await previous.stopCapture() } }
    }

    func ticket(for call: UUID, seconds: Int) -> VoiceScreenWindow.Ticket? {
        guard owner == call, running, !HistoryCapture.shared.screenOff else { return nil }
        return window.request(seconds: seconds, at: ProcessInfo.processInfo.systemUptime)
    }

    func history(for call: UUID, ticket: VoiceScreenWindow.Ticket) -> [[String: Any]] {
        guard owner == call, running, !HistoryCapture.shared.screenOff else { return [] }
        return window.history(for: ticket, at: ProcessInfo.processInfo.systemUptime)
    }

    // Picker callbacks can already be queued when sharing stops. A new
    // presentation, even in the same call, must get its own selection.
    private final class PickerObserver: NSObject, SCContentSharingPickerObserver {
        func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
            Task { @MainActor in
                let share = VoiceScreenShare.shared
                if share.observer === self, share.stream == nil { share.stop() }
            }
        }

        func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
            Task { @MainActor in
                let share = VoiceScreenShare.shared
                guard share.observer === self else { return }
                if let stream {
                    if share.stream === stream { share.stop() }
                } else { await share.start(filter) }
            }
        }

        func contentSharingPickerStartDidFailWithError(_ error: Error) {
            Task { @MainActor in
                let share = VoiceScreenShare.shared
                if share.observer === self, share.stream == nil { share.stop(failed: true) }
            }
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            guard self.stream === stream else { return }
            stop(failed: (error as? SCStreamError)?.code != .userStopped)
        }
    }

    private final class Output: NSObject, SCStreamOutput {
        let queue = DispatchQueue(label: "Sato.VoiceScreen", qos: .utility)
        private let context = CIContext(options: [.cacheIntermediates: false])
        private var sampler = VoiceFrameSampler()

        func boost() {
            let now = ProcessInfo.processInfo.systemUptime
            queue.async { [weak self] in self?.sampler.boost(at: now) }
        }

        private var constrained: Bool {
            let system = ProcessInfo.processInfo
            if system.isLowPowerModeEnabled { return true }
            switch system.thermalState {
            case .nominal, .fair: return false
            case .serious, .critical: return true
            @unknown default: return true
            }
        }

        func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
            let time = ProcessInfo.processInfo.systemUptime
            // ScreenCaptureKit's minimumFrameInterval is unavailable on iPhone.
            // Drop excess samples before any pixel conversion or queue hopping.
            guard type == .screen, sampler.due(at: time, constrained: constrained), sample.isValid, CMSampleBufferDataIsReady(sample),
                  let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                    as? [[SCStreamFrameInfo: Any]],
                  let status = attachments.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
                  let buffer = sample.imageBuffer else { return }
            sampler.sampled(at: time)
            let image = CIImage(cvPixelBuffer: buffer)
            let size = max(image.extent.width, image.extent.height)
            guard size.isFinite, size > 0 else { return }
            let scale = min(1, 800 / size)
            let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let data = context.jpegRepresentation(of: small, colorSpace: space, options: [:]),
                  data.count <= VoiceScreenWindow.maxBytes else { return }
            Task { @MainActor in
                let share = VoiceScreenShare.shared
                guard share.running, share.stream === stream, !HistoryCapture.shared.screenOff,
                      ProcessInfo.processInfo.systemUptime - time < 1 else { return }
                share.window.append(data, at: time)
            }
        }
    }
}
#endif
