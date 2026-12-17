// Early probes detect appearance only. Keep the first regular check anchored
// to the start time and skip probes too close together for the runner.
struct ReadBackoff {
    private static let checkpoints = [0.05, 0.12, 0.21]
    private let interval: Double
    private var index: Int

    init(quick: Bool, interval: Double = 0.25) {
        self.interval = interval
        index = quick ? 0 : Self.checkpoints.count + 1
    }

    mutating func next(remaining: Double, previousRead: Double = 0, elapsed: Double) -> Double {
        let left = max(0, remaining)
        if previousRead >= 0.15 { index = Self.checkpoints.count + 1 }
        // A moderately expensive first read can miss all fixed probes.
        // Fit one halfway check if both reads leave at least 25 ms to rest.
        let halfway = interval / 2
        if index == 0, previousRead >= interval / 5, max(elapsed, previousRead) + 0.025 <= halfway {
            index = Self.checkpoints.count
            return min(halfway - elapsed, left)
        }
        while index < Self.checkpoints.count {
            let target = Self.checkpoints[index]
            index += 1
            let gap = target - elapsed
            guard gap >= max(0.02, previousRead),
                  interval - target >= max(0.025, previousRead) else { continue }
            return min(gap, left)
        }
        if index == Self.checkpoints.count {
            index += 1
            return min(max(0.025, interval - elapsed), left)
        }
        return min(interval, left)
    }
}
