import XCTest
import ApplicationServices
@testable import WhisperLocal

extension InsertionTarget {
    static func stub(pid: pid_t = 1, window: pid_t = 2, field: pid_t = 3) -> Self {
        Self(pid: pid, window: AXUIElementCreateApplication(window), field: AXUIElementCreateApplication(field))
    }
}

extension TextInjector {
    static func stub() -> Self {
        Self(capture: { .stub() }, write: { _, _ in true })
    }
}

final class TextInjectorTests: XCTestCase {
    @MainActor
    func testMissingOrChangedFocusNeverWrites() async {
        let cases: [InsertionTarget?] = [nil, .stub(pid: 4), .stub(window: 4), .stub(field: 4)]
        for current in cases {
            let injector = TextInjector(capture: { current }, write: { _, _ in
                XCTFail("Unexpected insert")
                return true
            })
            XCTAssertFalse(injector.inject("test", into: .stub()))
            XCTAssertFalse(injector.inject("test", into: nil))
        }
    }

    @MainActor
    func testOnlyWritesToCapturedElementAndReportsRejection() async {
        let original = InsertionTarget.stub()
        var writes = 0
        let injector = TextInjector(capture: { .stub() }, write: { field, text in
            XCTAssertTrue(CFEqual(field, original.field))
            XCTAssertEqual(text, "Grüße")
            writes += 1
            return false
        })
        XCTAssertFalse(injector.inject("Grüße", into: original))
        XCTAssertEqual(writes, 1)
    }
}
