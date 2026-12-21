import XCTest
import AppKit
import Carbon.HIToolbox
@testable import WhisperLocal

final class DoubleControlTests: XCTestCase {
    private var taps = DoubleControl()

    private func tap(_ time: Double, duration: Double = 0.08, count: UInt32 = 0, key: Int = kVK_Control) -> Bool {
        XCTAssertFalse(taps.update(key: UInt16(key), flags: .control, time: time, count: count))
        return taps.update(key: UInt16(key), flags: [], time: time + duration, count: count)
    }

    func testTwoTapsOnlyFireOnceAndReset() {
        XCTAssertFalse(tap(0))
        XCTAssertTrue(tap(0.2))
        XCTAssertFalse(tap(0.4, key: kVK_RightControl))
        XCTAssertTrue(tap(0.6, key: kVK_RightControl))
    }

    func testSlowLongAndInterruptedTapsDoNotTrigger() {
        XCTAssertFalse(tap(0))
        XCTAssertFalse(tap(1))
        XCTAssertFalse(tap(1.2, count: 1))
        XCTAssertFalse(tap(1.4, duration: 0.7, count: 1))
        XCTAssertFalse(tap(2.2))
        XCTAssertFalse(taps.update(key: UInt16(kVK_Shift), flags: .shift, time: 2.3, count: 0))
        XCTAssertFalse(tap(2.4))
        XCTAssertFalse(taps.update(key: UInt16(kVK_Control), flags: .control, time: 2.55, count: 0))
        XCTAssertFalse(taps.update(key: UInt16(kVK_Control), flags: [], time: 2.6, count: 1))
    }
}
