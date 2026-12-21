import AppKit

/// Messages exposes a Catalyst composer without a writable AXSelectedText.
/// Only its message body may receive process-directed Unicode text.
enum MessagesInput {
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
                       capture: () -> InsertionTarget?,
                       send: (pid_t, String) -> Bool = sendText) -> Bool {
        guard target.chat != nil, let parts = chunks(text) else { return false }
        for part in parts {
            guard capture() == target, send(target.pid, part) else { return false }
        }
        return true
    }

    private static func sendText(pid: pid_t, part: String) -> Bool {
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
