import AVFoundation
import SoundAnalysis

/// A level spike isn't evidence of speech. WhisperKit's decoder currently
/// returns zero for noSpeechProb, so check the audio before both decodes.
enum SpeechGate {
    private static let rate = 16_000
    private static let padding = rate / 2

    /// Called on WhisperEngine, away from the UI and microphone queues.
    /// Keep pauses between words and a margin around the detected speech.
    static func prepare(_ samples: [Float]) -> [Float] {
        guard AudioTrimming.containsSignal(samples) else { return [] }
        let bounds: Range<Int>
        do {
            guard let detected = try speechBounds(samples) else { return [] }
            bounds = detected
        } catch {
            // Keep dictation usable if the system classifier is unavailable.
            // The sustained signal check above still rejects isolated clicks.
            Log.warn("Speech classification unavailable. Using sustained audio levels.")
            bounds = samples.indices
        }
        let audio = bounds == samples.indices ? samples : Array(samples[bounds])
        return AudioTrimming.trimLeadingSilence(AudioTrimming.trimTrailingSilence(audio))
    }

    private enum AnalysisError: Error { case unavailable }

    private static func speechBounds(_ samples: [Float]) throws -> Range<Int>? {
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        request.windowDuration = CMTime(seconds: 0.975, preferredTimescale: 16_000)
        request.overlapFactor = 0.5
        // Padding lets the classifier evaluate even a short word at either edge.
        let count = samples.count + padding * 2
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let channel = buffer.floatChannelData?[0] else { throw AnalysisError.unavailable }
        buffer.frameLength = buffer.frameCapacity
        channel.initialize(repeating: 0, count: padding)
        channel.advanced(by: padding).update(from: samples, count: samples.count)
        channel.advanced(by: padding + samples.count).initialize(repeating: 0, count: padding)

        let analyzer = SNAudioStreamAnalyzer(format: format)
        let observer = SpeechObserver()
        try analyzer.add(request, withObserver: observer)
        analyzer.analyze(buffer, atAudioFramePosition: 0)
        analyzer.completeAnalysis()
        guard observer.receivedResults, !observer.failed else { throw AnalysisError.unavailable }
        guard let start = observer.start, let end = observer.end else { return nil }
        // Remove the analysis padding and keep half a second on both sides.
        let lower = max(0, Int(start * Double(rate)) - padding * 2)
        let upper = min(samples.count, Int(end * Double(rate)))
        return lower < upper ? lower..<upper : nil
    }

    private final class SpeechObserver: NSObject, SNResultsObserving {
        var receivedResults = false
        var failed = false
        var start: Double?
        var end: Double?

        func request(_ request: SNRequest, didProduce result: SNResult) {
            guard let result = result as? SNClassificationResult else { return }
            receivedResults = true
            guard let speech = result.classification(forIdentifier: "speech"),
                  speech.confidence >= 0.45 else { return }
            start = start ?? result.timeRange.start.seconds
            end = result.timeRange.end.seconds
        }

        func request(_ request: SNRequest, didFailWithError error: any Error) {
            failed = true
        }
    }
}
