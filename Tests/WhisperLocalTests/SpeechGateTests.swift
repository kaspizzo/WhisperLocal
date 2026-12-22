import XCTest
@testable import WhisperLocal

final class SpeechGateTests: XCTestCase {
    private let silence = [Float](repeating: 0, count: 16_000)

    func testIsolatedClicksDoNotCountAsSpeech() {
        let click = [Float](repeating: 0.1, count: 160)
        let keys = Array(repeating: click + silence.prefix(3_040), count: 10).flatMap { $0 }
        XCTAssertFalse(AudioTrimming.containsSignal(silence + click + silence))
        XCTAssertFalse(AudioTrimming.containsSignal(keys))
        XCTAssertTrue(SpeechGate.prepare(keys).isEmpty)
    }

    func testQuietSyllableWithBriefGapsPassesLevelCheck() {
        let sound = [Float](repeating: 0.008, count: 320)
        let syllable = Array(repeating: sound + silence.prefix(160), count: 4).flatMap { $0 }
        XCTAssertTrue(AudioTrimming.containsSignal(silence + syllable + silence))
    }

    func testSteadyHumIsRejectedEvenAboveTheVolumeThreshold() {
        let hum = (0..<32_000).map { i in
            Float(0.02 * sin(2 * Double.pi * 120 * Double(i) / 16_000))
        }
        XCTAssertTrue(AudioTrimming.containsSignal(hum))
        XCTAssertTrue(SpeechGate.prepare(hum).isEmpty)
    }

    func testShortResponsesAreNotBlacklisted() {
        for spoken in ["Thank you.", "Yeah!", "Ja.", "Vielen Dank."] {
            XCTAssertEqual(HallucinationFilter.strip(spoken), spoken)
        }
    }
}
