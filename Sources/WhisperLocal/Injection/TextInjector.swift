import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Describe editing capabilities without retrieving the contents of a field.
struct EditorCapabilities {
    var role: String
    var secure = false
    var enabled: Bool?
    var editable: Bool?
    var selectionWritable = false
    var valueWritable = false
    var wordDocument = false
    var webEditor = false

    enum Route: Equatable { case selection, selectionOnly, typing }

    var route: Route? {
        guard !secure else { return nil }
        // Word reports the document page as disabled even with an active caret.
        if wordDocument { return .typing }
        guard enabled != false, editable != false else { return nil }
        let textRole = role == kAXTextFieldRole || role == kAXTextAreaRole
        let richEditor = (role == kAXGroupRole || role == "AXWebArea" || role == kAXComboBoxRole)
            && (editable == true || valueWritable)
        guard textRole || richEditor else { return selectionWritable ? .selectionOnly : nil }
        return selectionWritable && !webEditor ? .selection : .typing
    }
}

/// Keep references to the original controls, never their text or clipboard contents.
struct InsertionTarget: Equatable {
    let pid: pid_t
    let window: AXUIElement
    let field: AXUIElement
    var route: EditorCapabilities.Route = .selection

    // A Messages window can reuse its composer when switching conversations.
    // Keep only process-local hashes of its context, never the chat or draft.
    struct Chat: Equatable {
        let title: Int?
        let help: Int?
    }
    var chat: Chat? = nil

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pid == rhs.pid && lhs.route == rhs.route && lhs.chat == rhs.chat
            && CFEqual(lhs.window, rhs.window) && CFEqual(lhs.field, rhs.field)
    }

    /// Chromium apps may expose just the whole window until accessibility is
    /// requested. Request it once at dictation start, never while sending text.
    @MainActor
    static func capture() -> Self? {
        guard AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication else { return nil }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        if front.bundleIdentifier == "com.openai.codex" ||
            front.bundleURL.map({ FileManager.default.fileExists(atPath:
                $0.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path) }) == true {
            let key = "AXManualAccessibility"
            if value(app, key) as? Bool != true {
                AXUIElementSetAttributeValue(app, key as CFString, kCFBooleanTrue)
            }
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == front.processIdentifier else { return nil }
        return focused()
    }

    @MainActor
    static func focused() -> Self? {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              let front = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = front.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let window = element(app, kAXFocusedWindowAttribute),
              let field = element(app, kAXFocusedUIElementAttribute),
              let role = value(field, kAXRoleAttribute) as? String else { return nil }

        var fieldPID: pid_t = 0
        guard AXUIElementGetPid(field, &fieldPID) == .success, fieldPID == pid else { return nil }
        var subrole: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(field, kAXSubroleAttribute as CFString, &subrole)
        guard status == .attributeUnsupported || status == .noValue || status == .success else { return nil }
        let secure = subrole as? String == kAXSecureTextFieldSubrole ||
            value(field, "AXProtectedContent") as? Bool == true
        guard !secure else { return nil }

        let owner = element(field, kAXWindowAttribute)
        if let owner, !CFEqual(owner, window) { return nil }
        if front.bundleIdentifier == "com.apple.MobileSMS" {
            guard UnicodeInput.isComposer(bundleID: front.bundleIdentifier, path: front.bundleURL?.path,
                                          role: role, identifier: value(field, kAXIdentifierAttribute) as? String)
            else { return nil }
            let chat = Chat(title: (value(window, kAXTitleAttribute) as? String)?.hashValue,
                            help: (value(field, kAXHelpAttribute) as? String)?.hashValue)
            return Self(pid: pid, window: window, field: field, route: .typing, chat: chat)
        }

        let isWord = front.bundleIdentifier == "com.microsoft.Word"
        let pane = isWord ? wordPane(field, role: role) : nil
        // Some web editors omit AXWindow. Confirm ownership using the parent
        // chain instead of accepting arbitrary controls from the same process.
        guard owner != nil || belongsToWindow(field, window) else { return nil }
        let editor = EditorCapabilities(
            role: role, secure: secure,
            enabled: value(field, kAXEnabledAttribute) as? Bool,
            editable: value(field, "AXIsEditable") as? Bool,
            selectionWritable: writable(field, kAXSelectedTextAttribute),
            valueWritable: writable(field, kAXValueAttribute),
            wordDocument: pane != nil,
            webEditor: front.bundleIdentifier == "com.openai.codex" ||
                value(field, "AXDOMIdentifier") != nil || value(field, "AXEditableAncestor") != nil)
        guard let route = editor.route else { return nil }
        return Self(pid: pid, window: window, field: pane ?? field, route: route)
    }

    /// The Word caret can alternate between its page text and document
    /// scroll area. Avoid unrelated scroll areas such as the Copilot sidebar.
    private static func wordPane(_ field: AXUIElement, role: String) -> AXUIElement? {
        guard role == kAXTextAreaRole || role == kAXScrollAreaRole else { return nil }
        var node = field
        for _ in 0..<6 {
            if value(node, kAXRoleAttribute) as? String == kAXScrollAreaRole {
                guard let parent = element(node, kAXParentAttribute),
                      value(parent, kAXRoleAttribute) as? String == kAXSplitGroupRole else { return nil }
                let documentPane = [kAXTitleAttribute, kAXDescriptionAttribute].contains {
                    value(parent, $0) as? String == "Document Pane"
                }
                return documentPane || role == kAXTextAreaRole ? node : nil
            }
            guard let parent = element(node, kAXParentAttribute) else { break }
            node = parent
        }
        return nil
    }

    private static func belongsToWindow(_ field: AXUIElement, _ window: AXUIElement) -> Bool {
        var node = field
        for _ in 0..<24 {
            guard let parent = element(node, kAXParentAttribute) else { return false }
            if CFEqual(parent, window) { return true }
            node = parent
        }
        return false
    }

    private static func writable(_ field: AXUIElement, _ attribute: String) -> Bool {
        var flag = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(field, attribute as CFString, &flag) == .success && flag.boolValue
    }

    private static func value(_ parent: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &result) == .success else { return nil }
        return result
    }

    private static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let result = value(parent, attribute), CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
        return (result as! AXUIElement)
    }
}

@MainActor
struct TextInjector {
    var capture: @MainActor () -> InsertionTarget? = InsertionTarget.focused
    var write: @MainActor (AXUIElement, String) -> AXError = { field, text in
        AXUIElementSetAttributeValue(field, kAXSelectedTextAttribute as CFString, text as CFString)
    }
    var initialCapture: (@MainActor () -> InsertionTarget?)?
    var send: @MainActor (pid_t, String) -> Bool = UnicodeInput.sendText

    func startTarget() -> InsertionTarget? {
        (initialCapture ?? capture)()
    }

    func inject(_ text: String, into target: InsertionTarget?) async -> Bool {
        guard let target else {
            Log.info("Insertion: no supported editor at start")
            return false
        }
        if target.route != .typing {
            guard capture() == target else {
                Log.info("Insertion: target changed")
                return false
            }
            let status = write(target.field, text)
            if status == .success { return true }
            // An unresponsive app might still complete the write. Never
            // duplicate it by typing after a timeout or ambiguous error.
            guard target.route == .selection,
                  status == .attributeUnsupported || status == .notImplemented || status == .illegalArgument
            else {
                Log.info("Insertion: selection write failed (\(status.rawValue))")
                return false
            }
        }
        let sent = await UnicodeInput.insert(text, into: target, capture: capture, send: send)
        Log.info(sent ? "Insertion: Unicode events posted" : "Insertion: typing stopped or target changed")
        return sent
    }
}
