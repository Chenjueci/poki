// Only for positive evidence such as text appearing. A shorter gap between
// snapshots must never be used as proof of stability or disappearance.
struct ReadBackoff {
    private var delay: Double

    init(quick: Bool) {
        delay = quick ? 0.05 : 0.25
    }

    mutating func next(remaining: Double, previousRead: Double = 0) -> Double {
        // Avoid sending extra probes to a slow runner.
        if previousRead >= 0.15 { delay = 0.25 }
        defer { delay = min(0.25, delay * 2) }
        return min(delay, max(0, remaining))
    }
}
