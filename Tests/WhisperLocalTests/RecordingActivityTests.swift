import XCTest
@testable import WhisperLocal

final class RecordingActivityTests: XCTestCase {
    func testClickDoesNotEndThinkingTime() {
        var activity = RecordingActivity()
        activity.observe(level: 0.1, at: 0.2)
        XCTAssertFalse(activity.hasSpeech)
        XCTAssertEqual(activity.remaining(at: 12, lead: 20, pause: 6, limit: 60), 8)
        XCTAssertEqual(activity.remaining(at: 20, lead: 20, pause: 6, limit: 60), 0)
    }

    func testLateSpeechAndMidSentencePause() {
        var activity = RecordingActivity()
        activity.observe(level: 0.008, at: 19.98)
        XCTAssertGreaterThan(activity.remaining(at: 20, lead: 20, pause: 6, limit: 60), 0)
        activity.observe(level: 0.008, at: 20.1)
        XCTAssertTrue(activity.hasSpeech)
        XCTAssertGreaterThan(activity.remaining(at: 25, lead: 20, pause: 6, limit: 60), 0)
        activity.observe(level: 0.05, at: 25)
        XCTAssertEqual(activity.remaining(at: 30, lead: 20, pause: 6, limit: 60), 1)
        XCTAssertEqual(activity.remaining(at: 31, lead: 20, pause: 6, limit: 60), 0)
    }

    func testFiveMinuteLimitMatchesAudioCapacity() {
        let limit = TimeInterval(RecordingActivity.limitSeconds)
        XCTAssertEqual(AudioRecorder.maxSamples, 4_800_000)
        var activity = RecordingActivity()
        XCTAssertEqual(activity.remaining(at: 60, lead: 0, pause: 0, limit: limit), 240)
        activity.observe(level: 0.02, at: 298)
        activity.observe(level: 0.04, at: 298.1)
        for pause in [0, 6] {
            XCTAssertEqual(activity.remaining(at: 299, lead: 0, pause: pause, limit: limit), 1)
            XCTAssertEqual(activity.remaining(at: 300, lead: 0, pause: pause, limit: limit), 0)
        }
    }

    func testTrimKeepsQuietWordsAndInternalPause() {
        let silence = [Float](repeating: 0, count: 16_000)
        let words = [Float](repeating: 0.008, count: 8_000)
        let audio = silence + words + silence + words + silence
        let trimmed = AudioTrimming.trimLeadingSilence(AudioTrimming.trimTrailingSilence(audio))
        XCTAssertEqual(trimmed, Array(silence.prefix(8_000)) + words + silence + words + Array(silence.prefix(4_800)))
        XCTAssertFalse(AudioTrimming.containsSignal(silence))
    }
}
