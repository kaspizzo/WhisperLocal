import AppKit
import ApplicationServices

/// Keep references to the original controls, never their text or clipboard contents.
struct InsertionTarget: Equatable {
    let pid: pid_t
    let window: AXUIElement
    let field: AXUIElement

    // A Messages window can reuse its composer when switching conversations.
    // Keep only process-local hashes of its context, never the chat or draft.
    struct Chat: Equatable {
        let title: Int?
        let help: Int?
    }
    var chat: Chat? = nil

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pid == rhs.pid && lhs.chat == rhs.chat && CFEqual(lhs.window, rhs.window) && CFEqual(lhs.field, rhs.field)
    }

    @MainActor
    static func focused() -> Self? {
        guard AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = front.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let window = element(app, kAXFocusedWindowAttribute),
              let field = element(app, kAXFocusedUIElementAttribute) else { return nil }

        var fieldPID: pid_t = 0
        guard AXUIElementGetPid(field, &fieldPID) == .success, fieldPID == pid else { return nil }
        var subrole: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(field, kAXSubroleAttribute as CFString, &subrole)
        guard status == .attributeUnsupported || status == .noValue ||
                (status == .success && subrole as? String != kAXSecureTextFieldSubrole) else { return nil }

        let owner = element(field, kAXWindowAttribute)
        if let owner, !CFEqual(owner, window) { return nil }
        if front.bundleIdentifier == "com.apple.MobileSMS" {
            guard MessagesInput.isComposer(bundleID: front.bundleIdentifier, path: front.bundleURL?.path,
                                           role: string(field, kAXRoleAttribute),
                                           identifier: string(field, kAXIdentifierAttribute)) else { return nil }
            let chat = Chat(title: string(window, kAXTitleAttribute)?.hashValue,
                            help: string(field, kAXHelpAttribute)?.hashValue)
            return Self(pid: pid, window: window, field: field, chat: chat)
        }

        var writable = DarwinBoolean(false)
        guard owner != nil,
              AXUIElementIsAttributeSettable(field, kAXSelectedTextAttribute as CFString, &writable) == .success,
              writable.boolValue else { return nil }
        return Self(pid: pid, window: window, field: field)
    }

    private static func string(_ parent: AXUIElement, _ attribute: String) -> String? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &result) == .success else { return nil }
        return result as? String
    }

    private static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &result) == .success,
              let result, CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
        return (result as! AXUIElement)
    }
}

@MainActor
struct TextInjector {
    var capture: @MainActor () -> InsertionTarget? = InsertionTarget.focused
    var write: @MainActor (AXUIElement, String) -> Bool = { field, text in
        AXUIElementSetAttributeValue(field, kAXSelectedTextAttribute as CFString, text as CFString) == .success
    }

    func inject(_ text: String, into target: InsertionTarget?) -> Bool {
        guard let target, capture() == target else { return false }
        if target.chat != nil {
            return MessagesInput.insert(text, into: target, capture: capture)
        }
        // Even a focus switch after validation cannot redirect this write to another control.
        return write(target.field, text)
    }
}
