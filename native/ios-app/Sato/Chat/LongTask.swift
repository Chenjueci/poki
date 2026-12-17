import Foundation

enum LongTask {
    static let normal = 500
    static let extended = 1500

    static func limit(for request: String, personal: Bool) -> Int {
        let parts = request.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
        guard personal, parts.count == 2, ["/long", "/长任务"].contains(String(parts[0])),
              parts[1].contains(where: { !$0.isWhitespace }) else { return normal }
        return extended
    }

    static let instructions = """
    /long and /长任务 select an extended turn budget for this request only.
    Work in milestones. Keep a concise plan with verified progress and the next unfinished item.
    Recheck the screen after navigation. Prefer current numbered controls over guessed coordinates.
    Verify changes before moving on. Never retry a submission with uncertain outcome.
    Before finishing, check each requested result and report any unverified items separately.
    """
    static let warning = """
    Repeated calls led to the same screens. Check the current state and your last verified milestone.
    Change approach or report the blocker. Do not repeat a potentially committed action.
    """
}

// Keep only a bounded window of exact call/result pairs. A changing page at any
// position in the cycle counts as progress, even when navigation repeats.
final class StallWatch: @unchecked Sendable {
    enum Decision { case proceed, redirect, stop }
    static let singleLimit = 6
    static let pairLimit = 4
    private struct Step: Equatable {
        let call: String
        let screen: String
        let navigation: Bool
    }
    private let lock = NSLock()
    private var steps: [Step] = []
    private var extended = false
    private var reminder: String?

    func beginTurn(_ turn: Int) {
        lock.withLock {
            guard extended else { return }
            if turn == LongTask.extended - 10 {
                reminder = "Ten model turns remain after this one. Verify results and report unfinished work before the limit."
            } else if turn > 0 && turn < LongTask.extended && turn.isMultiple(of: 50) {
                reminder = "Progress check at turn \(turn). Update report_plan with verified milestones and the next incomplete item. Do not redo finished work."
            }
        }
    }

    func takeReminder() -> String? {
        lock.withLock {
            defer { reminder = nil }
            return reminder
        }
    }

    func reset(extended: Bool? = nil) {
        lock.withLock {
            steps.removeAll()
            reminder = nil
            if let extended { self.extended = extended }
        }
    }

    func record(call: String, screen: String, navigation: Bool) -> Decision {
        lock.withLock {
            steps.append(Step(call: call, screen: screen, navigation: navigation))
            let longest = extended ? 5 : 2
            if steps.count > longest * Self.pairLimit { steps.removeFirst() }
            for period in 1...longest {
                let limit = period == 1 ? Self.singleLimit : Self.pairLimit
                let copies = min(limit, steps.count / period)
                guard copies >= 3 else { continue }
                let tail = steps.suffix(period * copies)
                let sameScreen = tail.allSatisfy { $0.screen == screen }
                guard (period <= 2 && sameScreen) || (extended && tail.allSatisfy(\.navigation)) else { continue }
                guard tail.dropFirst(period).elementsEqual(tail.dropLast(period)) else { continue }
                if copies == limit { return .stop }
                if extended && copies == 3 {
                    // Warn only at the first boundary of this repeating suffix.
                    if tail.startIndex == 0 || steps[tail.startIndex - 1] != steps.last { return .redirect }
                }
            }
            return .proceed
        }
    }
}
