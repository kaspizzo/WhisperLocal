import AppKit
import SwiftUI

@MainActor
final class OverlayWindow {
    let state = OverlayState()
    private let panel: NSPanel
    private var expiry: Task<Void, Never>?

    init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 44),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        state.dismissResult = { [weak self] in self?.dismissResult() }
        state.copyResult = { [weak self] in
            guard let self, self.state.phase == .result, !self.state.result.isEmpty else { return }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            if pasteboard.setString(self.state.result, forType: .string) { self.dismissResult() }
        }
        panel.contentView = NSHostingView(rootView: OverlayView(state: state))
        positionBottomCenter()
    }

    func offerCopy(_ text: String) {
        expiry?.cancel()
        state.result = text
        state.phase = .result
        show()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            self?.dismissResult()
        }
    }

    func dismissResult() {
        if state.phase == .result { hide() }
    }

    func show() {
        if state.phase == .recording || state.phase == .result {
            panel.setContentSize(NSSize(width: 510, height: 132))
        } else {
            panel.setContentSize(NSSize(width: 350, height: 54))
        }
        positionBottomCenter()
        panel.orderFrontRegardless()
    }

    func clearPreview() {
        state.preview = ""
        state.countdown = nil
        state.heardSpeech = false
        panel.setContentSize(NSSize(width: 350, height: 54))
        positionBottomCenter()
    }

    func hide() {
        expiry?.cancel()
        expiry = nil
        state.result = ""
        panel.orderOut(nil)
        state.phase = .hidden
        clearPreview()
    }

    private func positionBottomCenter() {
        guard let screen = NSScreen.main else { return }
        let frame = panel.frame
        let x = screen.visibleFrame.midX - frame.width / 2
        let y = screen.visibleFrame.minY + 80
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
