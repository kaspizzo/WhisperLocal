import Foundation

/// Remove long pauses at the edges without cutting pauses between words.
enum AudioTrimming {
    static let threshold: Float = 0.007

    /// Keep a short lead-in for soft consonants and for language detection.
    static func trimLeadingSilence(_ samples: [Float], sampleRate: Int = 16_000) -> [Float] {
        let size = max(1, sampleRate / 100)
        for start in stride(from: 0, to: samples.count, by: size) {
            let frame = samples[start..<min(start + size, samples.count)]
            let energy = frame.reduce(Float.zero) { $0 + $1 * $1 }
            if energy >= threshold * threshold * Float(frame.count) {
                let cut = max(0, start - sampleRate / 2)
                return cut == 0 ? samples : Array(samples.dropFirst(cut))
            }
        }
        return samples
    }

    /// Require 60 ms of activity within 250 ms, allowing gaps between
    /// consonants while rejecting isolated keyboard clicks.
    static func containsSignal(
        _ samples: [Float],
        sampleRate: Int = 16_000,
        threshold: Float = AudioTrimming.threshold
    ) -> Bool {
        let size = max(1, sampleRate / 100)
        var recent: UInt32 = 0
        for start in stride(from: 0, to: samples.count, by: size) {
            let frame = samples[start..<min(start + size, samples.count)]
            let energy = frame.reduce(Float.zero) { $0 + $1 * $1 }
            recent = (recent << 1) & ((1 << 25) - 1)
            if energy >= threshold * threshold * Float(frame.count) { recent |= 1 }
            if recent.nonzeroBitCount >= 6 { return true }
        }
        return false
    }

    /// Returns `samples` with trailing silence removed. A clip with no signal at
    /// all is returned unchanged; check it with `containsSignal`.
    ///
    /// - Parameters:
    ///   - samples: 16 kHz mono float32 PCM.
    ///   - sampleRate: samples per second (default 16 000).
    ///   - threshold: RMS level below which a window counts as silence.
    ///   - keepTailSeconds: silence to keep after the last loud window, so the
    ///     final word isn't clipped and the decoder gets a natural tail.
    static func trimTrailingSilence(
        _ samples: [Float],
        sampleRate: Int = 16_000,
        threshold: Float = AudioTrimming.threshold,
        keepTailSeconds: Double = 0.3
    ) -> [Float] {
        guard let lastLoudEnd = lastLoudEnd(in: samples, sampleRate: sampleRate, threshold: threshold) else {
            return samples
        }

        let keepTail = Int(Double(sampleRate) * keepTailSeconds)
        let cutoff = min(samples.count, lastLoudEnd + keepTail)
        if cutoff >= samples.count { return samples }
        return Array(samples[0..<cutoff])
    }

    /// End index of the last 10 ms window whose RMS reaches `threshold`.
    private static func lastLoudEnd(in samples: [Float], sampleRate: Int, threshold: Float) -> Int? {
        let windowSize = max(1, sampleRate / 100) // 10 ms windows
        var idx = samples.count

        // Walk backward from the end, skipping silent windows until we hit the
        // first window whose RMS is at or above the threshold.
        while idx > 0 {
            let start = max(0, idx - windowSize)
            var sum: Float = 0
            for i in start..<idx {
                let s = samples[i]
                sum += s * s
            }
            let rms = (sqrtf(sum / Float(idx - start)))
            if rms >= threshold {
                return idx
            }
            idx = start
        }
        return nil
    }
}
