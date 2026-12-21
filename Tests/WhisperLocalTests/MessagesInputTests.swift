import AppKit
import XCTest
@testable import WhisperLocal

final class MessagesInputTests: XCTestCase {
    func testOnlyAppleMessagesBodyIsEligible() {
        func allowed(_ id: String, _ path: String = "/System/Applications/Messages.app",
                     bundleID: String = "com.apple.MobileSMS", role: String = kAXTextFieldRole) -> Bool {
            UnicodeInput.isComposer(bundleID: bundleID, path: path, role: role, identifier: id)
        }
        XCTAssertTrue(allowed("messageBodyField"))
        XCTAssertFalse(allowed("To:"))
        XCTAssertFalse(allowed("CKBalloonTextView"))
        XCTAssertFalse(allowed("messageBodyField", "/tmp/Messages.app"))
        XCTAssertFalse(allowed("messageBodyField", bundleID: "other"))
        XCTAssertFalse(allowed("messageBodyField", role: kAXButtonRole))
    }

    func testTextOnlyChunksPreserveGraphemes() throws {
        let start = String(repeating: "ä", count: 19)
        let parts = try XCTUnwrap(UnicodeInput.chunks(start + "👨‍👩‍👧‍👦\r\nGrüße\tÖl\u{2028}ß"))
        XCTAssertEqual(parts.first, start)
        XCTAssertEqual(parts.joined(), start + "👨‍👩‍👧‍👦 Grüße Öl ß")
        XCTAssertTrue(parts.allSatisfy { $0.utf16.count <= 20 })
        for input in ["", "\r\n", "a\u{1B}b", "\u{F701}", "\u{7F}"] {
            XCTAssertNil(UnicodeInput.chunks(input))
        }
    }

    @MainActor
    func testChatChangeInterruptsTypingEvenWithSameWindowAndField() async {
        var original = InsertionTarget.stub(pid: 9)
        original.route = .typing
        original.chat = .init(title: 42, help: 4)
        var current = original
        var sent = ""
        let ok = await UnicodeInput.insert(String(repeating: "x", count: 42), into: original, capture: { current }) { pid, part in
            XCTAssertEqual(pid, 9)
            sent += part
            current.chat = .init(title: 42, help: 5)
            return true
        }
        XCTAssertFalse(ok)
        XCTAssertEqual(sent.count, 20)
        let missing = await UnicodeInput.insert("Hi", into: original, capture: { nil }) { _, _ in
            XCTFail("No focus")
            return true
        }
        XCTAssertFalse(missing)
    }

    @MainActor
    func testCaptureAndFailedWritesOfferManualCopyWithoutAutomaticClipboardAccess() async {
        for hasField in [false, true] {
            let recorder = MockRecorder()
            recorder.stubbedSamples = Array(repeating: 0.1, count: 16_000)
            let overlay = OverlayWindow()
            let transcriber = MockTranscriber()
            var writes = 0
            let injector = TextInjector(capture: { hasField ? .stub() : nil }, write: { _, _ in
                writes += 1
                return .cannotComplete
            })
            let controller = DictationController(recorder: recorder, transcriber: transcriber,
                                                 postProcessor: nil, injector: injector, overlay: overlay)
            await controller.handleHotKey(pressed: true)
            XCTAssertEqual(controller.state, .recording)
            await controller.handleHotKey(pressed: true)
            XCTAssertEqual(writes, hasField ? 1 : 0)
            XCTAssertEqual(controller.state, .idle)
            XCTAssertEqual(overlay.state.phase, .result)
            XCTAssertEqual(overlay.state.result, transcriber.output)
            if hasField {
                overlay.state.dismissResult?()
                XCTAssertEqual(overlay.state.phase, .hidden)
            } else {
                await controller.handleHotKey(pressed: true)
                XCTAssertEqual(controller.state, .recording)
            }
            XCTAssertTrue(overlay.state.result.isEmpty)
            overlay.hide()
        }
    }
}
