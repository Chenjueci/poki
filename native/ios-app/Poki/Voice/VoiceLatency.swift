import Foundation
import PokiCore

/// A timing hint from the existing 48 kHz capture callback. This never
/// authorizes a command, ends an utterance or stores audio.
struct VoiceSignalWindow {
    private var onset: UInt64?
    private var last: UInt64?
    private var activeFrames = 0

    mutating func sample(peak: Float, frames: Int, at now: UInt64) {
        guard peak >= 0.025, frames > 0 else { return }
        let duration = UInt64(frames / 48)
        let began = now >= duration ? now - duration : 0
        if let last, now >= last, began <= last + 400 {
            activeFrames = min(4800, activeFrames + frames)
        } else {
            onset = began
            activeFrames = frames
        }
        last = now
    }

    func estimatedStart(at now: UInt64, after previous: UInt64?) -> UInt64? {
        guard activeFrames >= 1920, let onset, let last, now >= last, now - last <= 2500,
              now - onset <= 30_000, previous.map({ $0 < onset }) ?? true else { return nil }
        return onset
    }
}

/// Timestamps are monotonic milliseconds. No app identifiers, transcript,
/// tool arguments or captured content are included in timing fields.
struct VoiceLatency {
    /// Display the first attempted input only. The receipt and the result
    /// have separate timestamps, and neither guarantees task success.
    struct FirstInput: Equatable {
        let local: Bool
        let signalToFinal: Int?
        let finalToTool: Int
        let toolToInput: Int
        let inputToResult: Int
        var finalToInput: Int { finalToTool + toolToInput }

        init?(turn: Turn, local: Bool, dispatch: UInt64, input: UInt64?, end: UInt64) {
            guard let input, turn.final <= dispatch, dispatch <= input, input <= end else { return nil }
            self.local = local
            signalToFinal = turn.signal.map { Int(turn.final - $0) }
            finalToTool = Int(dispatch - turn.final)
            toolToInput = Int(input - dispatch)
            inputToResult = Int(end - input)
        }
    }

    struct Turn {
        let signal: UInt64?
        let partial: UInt64?
        let final: UInt64

        var origin: UInt64 { signal ?? partial ?? final }
        var originKind: String { signal != nil ? "mic_estimate" : partial != nil ? "first_partial" : "final_only" }

        var transcriptFields: [(String, String)] {
            var fields = [("origin", originKind)]
            if let signal { fields.append(("signal_to_final_ms", String(final - signal))) }
            if let partial { fields.append(("partial_to_final_ms", String(final - partial))) }
            return fields
        }

        func inputFields(local: Bool, dispatch: UInt64, end: UInt64,
                         runner: VoiceInputTrace.Snapshot, failed: Bool, confirmed: Bool) -> [(String, String)] {
            guard dispatch >= final, end >= dispatch else { return [] }
            var fields = [
                ("route", local ? "local" : "model"), ("origin", originKind),
                ("final_to_tool_ms", String(dispatch - final)), ("tool_ms", String(end - dispatch)),
                ("attempts", String(runner.attempts)), ("failed", failed ? "1" : "0"),
                ("confirmed", !failed && confirmed ? "1" : "0")
            ]
            guard let start = runner.attemptedMS, (dispatch...end).contains(start) else { return fields }
            fields.append(("tool_to_input_ms", String(start - dispatch)))
            fields.append(("final_to_input_ms", String(start - final)))
            if let signal { fields.append(("signal_to_input_ms", String(start - signal))) }
            if let partial { fields.append(("partial_to_input_ms", String(start - partial))) }
            if let receipt = runner.acknowledgedMS, (start...end).contains(receipt) {
                fields.append(("input_to_ack_ms", String(receipt - start)))
                fields.append(("ack_to_result_ms", String(end - receipt)))
            }
            return fields
        }
    }

    private var firstPartial: UInt64?
    private var partialItem: String?
    private(set) var previousFinal: UInt64?

    mutating func notePartial(item: String?, at now: UInt64) {
        if firstPartial == nil || (item != nil && partialItem != nil && partialItem != item) {
            firstPartial = now
            partialItem = item
        } else if let item { partialItem = item }
    }

    mutating func finish(item: String?, at now: UInt64, signal: UInt64?) -> Turn {
        defer {
            firstPartial = nil
            partialItem = nil
            previousFinal = now
        }
        let partial = firstPartial.flatMap { time in
            now >= time && now - time < 60_000 && (item == nil || partialItem == nil || item == partialItem) ? time : nil
        }
        let onset = signal.flatMap { time in
            time <= (partial ?? now) && time > (previousFinal ?? 0) ? time : nil
        }
        return Turn(signal: onset, partial: partial, final: now)
    }
}
