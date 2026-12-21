import AppKit
import ApplicationServices

/// Keep references to the original controls, never their text or clipboard contents.
struct InsertionTarget: Equatable {
    let pid: pid_t
    let window: AXUIElement
    let field: AXUIElement

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pid == rhs.pid && CFEqual(lhs.window, rhs.window) && CFEqual(lhs.field, rhs.field)
    }

    @MainActor
    static func focused() -> Self? {
        guard AXIsProcessTrusted(),
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let window = element(app, kAXFocusedWindowAttribute),
              let field = element(app, kAXFocusedUIElementAttribute),
              let owner = element(field, kAXWindowAttribute), CFEqual(owner, window)
        else { return nil }

        var fieldPID: pid_t = 0
        var subrole: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(field, kAXSubroleAttribute as CFString, &subrole)
        var writable = DarwinBoolean(false)
        guard AXUIElementGetPid(field, &fieldPID) == .success, fieldPID == pid,
              status == .attributeUnsupported || status == .noValue ||
                (status == .success && subrole as? String != kAXSecureTextFieldSubrole),
              AXUIElementIsAttributeSettable(field, kAXSelectedTextAttribute as CFString, &writable) == .success,
              writable.boolValue else { return nil }
        return Self(pid: pid, window: window, field: field)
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
        // Even a focus switch after validation cannot redirect this write to another control.
        return write(target.field, text)
    }
}
