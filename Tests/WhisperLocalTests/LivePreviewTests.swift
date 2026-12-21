import XCTest
@testable import WhisperLocal

private actor PreviewSpy: Transcribing {
    private(set) var previews = 0
    private(set) var overlaps = false
    private(set) var active = false
    private(set) var finalSamples = 0
    func ensureLoaded() async throws {}
    func preview(samples: [Float], language: String?) async throws -> String {
        previews += 1
        XCTAssertLessThanOrEqual(samples.count, 160_000)
        active = true
        defer { active = false }
        if previews > 1 {
            try? await Task.sleep(for: .seconds(5))
            return "stale partial"
        }
        return "temporary preview"
    }
    func transcribe(samples: [Float], language: String?) async throws -> String {
        overlaps = active
        finalSamples = samples.count
        return "final result"
    }
}

final class LivePreviewTests: XCTestCase {
    @MainActor
    func testDraftIsEphemeralAndFinalWaitsForCancellation() async throws {
        let rec = MockRecorder()
        rec.stubbedSamples = Array(repeating: 0.1, count: 16_000 * 12)
        let engine = PreviewSpy()
        let overlay = OverlayWindow()
        var writes: [String] = []
        let injector = TextInjector(capture: { .stub() }, write: { _, text in writes.append(text); return .success })
        let controller = DictationController(recorder: rec, transcriber: engine, postProcessor: nil,
                                             injector: injector, overlay: overlay)
        controller.defaults = UserDefaults(suiteName: UUID().uuidString)!
        await controller.handleHotKey(pressed: true)
        rec.sendLevel(0.1)
        try await Task.sleep(for: .milliseconds(130))
        rec.sendLevel(0.1)
        for _ in 0..<40 where overlay.state.preview.isEmpty {
            try await Task.sleep(for: .milliseconds(60))
        }
        XCTAssertEqual(overlay.state.preview, "temporary preview")
        XCTAssertTrue(writes.isEmpty)
        rec.sendLevel(0.1)
        for _ in 0..<40 {
            if await engine.active { break }
            try await Task.sleep(for: .milliseconds(60))
        }
        let active = await engine.active
        XCTAssertTrue(active)
        await controller.handleHotKey(pressed: true)
        let overlap = await engine.overlaps
        let finalSamples = await engine.finalSamples
        XCTAssertFalse(overlap)
        XCTAssertEqual(finalSamples, rec.stubbedSamples.count)
        XCTAssertEqual(writes, ["final result"])
        XCTAssertTrue(overlay.state.preview.isEmpty)
        XCTAssertFalse(LogStore.shared.asText.contains("temporary preview"))
        XCTAssertFalse(LogStore.shared.asText.contains("stale partial"))
    }
}
