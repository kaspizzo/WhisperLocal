import AppKit

/// Process-directed text input for editors without writable AXSelectedText.
enum UnicodeInput {
    static func isComposer(bundleID: String?, path: String?, role: String?, identifier: String?) -> Bool {
        bundleID == "com.apple.MobileSMS" && path == "/System/Applications/Messages.app"
            && (role == kAXTextFieldRole || role == kAXTextAreaRole) && identifier == "messageBodyField"
    }

    /// Keep grapheme clusters together. Never type line breaks, control keys or
    /// AppKit function key characters into a chat.
    static func chunks(_ text: String) -> [String]? {
        let singleLine = text.split(whereSeparator: { $0.isNewline || $0 == "\t" }).joined(separator: " ")
        guard !singleLine.trimmingCharacters(in: .whitespaces).isEmpty,
              !singleLine.unicodeScalars.contains(where: {
                  $0.properties.generalCategory == .control || (0xf700...0xf8ff).contains($0.value)
              }) else { return nil }
        var result: [String] = []
        var part = ""
        for character in singleLine {
            guard character.utf16.count <= 20 else { return nil }
            if part.utf16.count + character.utf16.count > 20 {
                result.append(part)
                part = ""
            }
            part.append(character)
        }
        result.append(part)
        return result
    }

    @MainActor
    static func insert(_ text: String, into target: InsertionTarget,
                       capture: @MainActor () -> InsertionTarget?,
                       send: @MainActor (pid_t, String) -> Bool = sendText) async -> Bool {
        guard target.route != .selectionOnly, let parts = chunks(text) else { return false }
        for (index, part) in parts.enumerated() {
            if index > 0 {
                do { try await Task.sleep(for: .milliseconds(10)) } catch { return false }
            }
            guard !Task.isCancelled, capture() == target else { return false }
            if target.chat != nil {
                guard send(target.pid, part) else { return false }
            } else {
                // Some editors only consume the first character in a key event.
                for character in part {
                    guard send(target.pid, String(character)) else { return false }
                }
            }
        }
        return true
    }

    static func sendText(pid: pid_t, part: String) -> Bool {
        guard CGPreflightPostEventAccess(),
              CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { return false }
        let units = Array(part.utf16)
        down.flags = []
        up.flags = []
        down.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }
}
