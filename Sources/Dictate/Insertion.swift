import AppKit
import ApplicationServices

private func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
    return result
}

@MainActor
struct InsertionTarget {
    let pid: pid_t
    let element: AXUIElement
    private let range: NSRange?
    private let selectedText: String?
    private let window: AXUIElement

    static func capture(in app: NSRunningApplication? = NSWorkspace.shared.frontmostApplication) -> Self? {
        // macOS can authorize individual editors. The AX calls below check the
        // frontmost app's actual permission and return no target if denied.
        guard let app,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let terminals = ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "org.alacritty"]
        guard !terminals.contains(app.bundleIdentifier ?? "") else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.15)
        guard let focused = accessibilityElement(attribute(root, kAXFocusedUIElementAttribute)),
              let element = textField(for: focused),
              let window = accessibilityElement(attribute(root, kAXFocusedWindowAttribute))
                  ?? accessibilityElement(attribute(element, kAXWindowAttribute)) else { return nil }
        let range = selection(in: element)
        let text = range == nil ? attribute(element, kAXSelectedTextAttribute) as? String : nil
        return Self(pid: app.processIdentifier, element: element, range: range, selectedText: text, window: window)
    }

    private static func textField(for focused: AXUIElement) -> AXUIElement? {
        guard (attribute(focused, kAXSubroleAttribute) as? String) != "AXSecureTextField" else { return nil }
        if isTextField(focused) { return focused }
        // Web editors can expose the caret inside a child of the editable field.
        guard let ancestor = accessibilityElement(attribute(focused, "AXEditableAncestor")),
              isTextField(ancestor) else { return nil }
        return ancestor
    }

    private static func isTextField(_ element: AXUIElement) -> Bool {
        let role = attribute(element, kAXRoleAttribute) as? String
        return ["AXTextField", "AXTextArea", "AXComboBox"].contains(role ?? "")
            && (attribute(element, kAXSubroleAttribute) as? String) != "AXSecureTextField"
            && (attribute(element, kAXEnabledAttribute) as? Bool) != false
    }

    private static func accessibilityElement(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func selection(in element: AXUIElement) -> NSRange? {
        guard let value = attribute(element, kAXSelectedTextRangeAttribute), CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0, range.location != NSNotFound,
              range.length >= 0, range.location <= Int.max - range.length else { return nil }
        return NSRange(location: range.location, length: range.length)
    }

    private func matches(_ other: Self?) -> Bool {
        guard let other else { return false }
        return pid == other.pid && CFEqual(window, other.window) && CFEqual(element, other.element)
            && range == other.range && selectedText == other.selectedText
    }

    private func neighbor(at location: Int) -> Character? {
        guard location >= 0 else { return nil }
        var span = CFRange(location: location, length: 1)
        guard let parameter = AXValueCreate(.cfRange, &span) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString,
                                                         parameter, &value) == .success else { return nil }
        return (value as? String)?.first
    }

    static func spaced(_ raw: String, before: Character?, after: Character?, locale: Locale) -> String {
        guard !["ja", "zh", "th", "lo", "km", "my"].contains(locale.language.languageCode?.identifier ?? ""),
              let first = raw.first, let last = raw.last else { return raw }
        var text = raw
        if let before, (before.isLetter || before.isNumber || ".!?".contains(before)), first.isLetter || first.isNumber {
            text = " " + text
        }
        if let after, after.isLetter || after.isNumber, last.isLetter || last.isNumber || ".,!?".contains(last) {
            text += " "
        }
        return text
    }

    func insert(_ raw: String, locale: Locale, board: NSPasteboard, startingCount: Int?)
        -> (inserted: Bool, pasteboardChangeCount: Int?) {
        guard !raw.isEmpty, matches(Self.capture()) else { return (false, nil) }
        let text = range.map {
            Self.spaced(raw, before: neighbor(at: $0.location - 1),
                        after: neighbor(at: NSMaxRange($0)), locale: locale)
        } ?? raw
        var writable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &writable) == .success,
           writable.boolValue, matches(Self.capture()) {
            let result = AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFString)
            if result == .success { return (true, nil) }
            // A timed-out edit may have succeeded. Never retry it into the document.
            if result == .cannotComplete { return (false, nil) }
        }

        // Some editors only support Paste through their Edit menu. Ask that
        // specific process to perform its enabled Paste action.
        guard let paste = pasteMenuItem(), matches(Self.capture()),
              TranscriptPaste.write(text, to: board, ifUnchangedSince: startingCount) else { return (false, nil) }
        let stagedCount = board.changeCount
        guard matches(Self.capture()), board.changeCount == stagedCount else { return (false, stagedCount) }
        let inserted = AXUIElementPerformAction(paste, kAXPressAction as CFString) == .success
        return (inserted, stagedCount)
    }

    private func pasteMenuItem() -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        guard let menuBar = attribute(app, kAXMenuBarAttribute), CFGetTypeID(menuBar) == AXUIElementGetTypeID(),
              let headings = attribute(menuBar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        for heading in headings {
            guard let menu = (attribute(heading, kAXChildrenAttribute) as? [AXUIElement])?.first,
                  let items = attribute(menu, kAXChildrenAttribute) as? [AXUIElement] else { continue }
            if let paste = items.first(where: {
                (attribute($0, kAXMenuItemCmdCharAttribute) as? String)?.lowercased() == "v" &&
                (attribute($0, kAXMenuItemCmdModifiersAttribute) as? NSNumber)?.intValue == 0 &&
                (attribute($0, kAXEnabledAttribute) as? Bool) == true
            }) { return paste }
        }
        return nil
    }
}

@MainActor
enum TranscriptPaste {
    /// Writing one typed item also replaces the previous clipboard contents.
    /// The change count lets us respect a copy made while dictation was running.
    static func write(_ text: String, to board: NSPasteboard, ifUnchangedSince count: Int? = nil) -> Bool {
        guard !text.isEmpty, count == nil || count == board.changeCount else { return false }
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string) else { return false }
        board.clearContents()
        return board.writeObjects([item])
    }
}
