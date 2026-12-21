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
        Self(capture: { .stub() }, write: { _, _ in .success })
    }
}

final class TextInjectorTests: XCTestCase {
    @MainActor
    func testMissingOrChangedFocusNeverWrites() async {
        let cases: [InsertionTarget?] = [nil, .stub(pid: 4), .stub(window: 4), .stub(field: 4)]
        for current in cases {
            let injector = TextInjector(capture: { current }, write: { _, _ in
                XCTFail("Unexpected insert")
                return .success
            })
            let changed = await injector.inject("test", into: .stub())
            XCTAssertFalse(changed)
            let missing = await injector.inject("test", into: nil)
            XCTAssertFalse(missing)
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
            return .cannotComplete
        })
        let inserted = await injector.inject("Grüße", into: original)
        XCTAssertFalse(inserted)
        XCTAssertEqual(writes, 1)
    }
}

extension TextInjectorTests {
    func testDocumentAndWebEditorsCanReceiveTextWithoutWritableSelection() {
        for role in [kAXScrollAreaRole, kAXTextAreaRole] {
            let word = EditorCapabilities(role: role, enabled: false, wordDocument: true)
            XCTAssertEqual(word.route, .typing)
        }
        for role in [kAXTextAreaRole, kAXTextFieldRole] {
            XCTAssertEqual(EditorCapabilities(role: role).route, .typing)
            XCTAssertEqual(EditorCapabilities(role: role, selectionWritable: true).route, .selection)
            XCTAssertEqual(EditorCapabilities(role: role, selectionWritable: true, webEditor: true).route, .typing)
        }
        XCTAssertEqual(EditorCapabilities(role: kAXGroupRole, editable: true).route, .typing)
        XCTAssertEqual(EditorCapabilities(role: "AXWebArea", valueWritable: true).route, .typing)
    }

    func testRejectsUnrelatedDisabledAndSecureControls() {
        for role in [kAXTextAreaRole, kAXTextFieldRole, kAXGroupRole] {
            XCTAssertNil(EditorCapabilities(role: role, secure: true, selectionWritable: true).route)
            XCTAssertNil(EditorCapabilities(role: role, editable: false).route)
            XCTAssertNil(EditorCapabilities(role: role, enabled: false).route)
        }
        XCTAssertNil(EditorCapabilities(role: kAXTextAreaRole, secure: true, wordDocument: true).route)
        for role in [kAXScrollAreaRole, kAXButtonRole, kAXGroupRole, "AXWebArea", kAXWindowRole] {
            XCTAssertNil(EditorCapabilities(role: role).route)
        }
    }

    @MainActor
    func testTypingFallbackOnlyAfterDefiniteRejection() async {
        for status in [AXError.attributeUnsupported, .success, .cannotComplete, .failure] {
            var sent = ""
            let injector = TextInjector(capture: { .stub() }, write: { _, _ in status },
                                        send: { _, input in sent += input; return true })
            let inserted = await injector.inject("ÄÖÜ", into: .stub())
            XCTAssertEqual(sent, status == .attributeUnsupported ? "ÄÖÜ" : "")
            XCTAssertEqual(inserted, status == .success || status == .attributeUnsupported)
        }
    }

    @MainActor
    func testTypingRejectsAnotherFieldAndStopsOnSidebarSwitch() async {
        var document = InsertionTarget.stub(pid: 88)
        document.route = .typing
        var sidebar = InsertionTarget.stub(pid: 88, field: 8)
        sidebar.route = .typing
        var current = sidebar
        var sent = ""
        let injector = TextInjector(capture: { current }, write: { _, _ in
            XCTFail("No selection write expected")
            return .failure
        }, send: { pid, input in
            XCTAssertEqual(pid, 88)
            sent += input
            if sent.count == 20 { current = sidebar }
            return true
        })
        let before = await injector.inject("Hallo", into: document)
        XCTAssertFalse(before)
        XCTAssertTrue(sent.isEmpty)
        current = document
        let during = await injector.inject(String(repeating: "W", count: 40), into: document)
        XCTAssertFalse(during)
        XCTAssertEqual(sent.count, 20)
    }

    @MainActor
    func testTypingPreservesGraphemesAndNeverPressesReturn() async {
        var target = InsertionTarget.stub()
        target.route = .typing
        var typed = [String]()
        let injector = TextInjector(capture: { target }, send: { _, input in typed.append(input); return true })
        let inserted = await injector.inject("Grüße aus Köln.\nDie Unterlagen sind da. 👋🏽", into: target)
        XCTAssertTrue(inserted)
        XCTAssertTrue(typed.allSatisfy { $0.count == 1 })
        XCTAssertEqual(typed.joined(), "Grüße aus Köln. Die Unterlagen sind da. 👋🏽")
    }
}
