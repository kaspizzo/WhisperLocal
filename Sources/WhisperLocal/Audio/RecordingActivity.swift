import Foundation

/// Times are monotonic seconds from the beginning of a take.
struct RecordingActivity {
    static let limitMinutes = 5
    static let limitSeconds = limitMinutes * 60

    private var candidate: TimeInterval?
    private(set) var hasSpeech = false
    private(set) var lastSound: TimeInterval?

    mutating func observe(level: Float, at time: TimeInterval) {
        guard level >= AudioTrimming.threshold else { return }
        lastSound = time
        // A single click should not shorten the initial thinking time.
        guard !hasSpeech else { return }
        if let candidate, time - candidate <= 0.4 {
            hasSpeech = time - candidate >= 0.08
        } else {
            candidate = time
        }
    }

    func remaining(at time: TimeInterval, lead: Int, pause: Int, limit: TimeInterval) -> TimeInterval {
        let deadline: TimeInterval
        if hasSpeech, let lastSound {
            deadline = pause > 0 ? lastSound + Double(pause) : limit
        } else {
            // Let speech that starts right before the deadline establish itself.
            deadline = lead > 0 ? max(Double(lead), (lastSound ?? 0) + 0.5) : limit
        }
        return min(limit, deadline) - time
    }
}
