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
    let range: CFRange
    private let window: AXUIElement

    static func capture() -> Self? {
        // macOS can authorize individual editors. The AX calls below check the
        // frontmost app's actual permission and return no target if denied.
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let blocked = ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "org.alacritty"]
        guard !blocked.contains(app.bundleIdentifier ?? "") else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.15)
        guard let focused = attribute(root, kAXFocusedUIElementAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID(),
              let host = attribute(root, kAXFocusedWindowAttribute), CFGetTypeID(host) == AXUIElementGetTypeID()
        else { return nil }
        let element = focused as! AXUIElement
        let role = attribute(element, kAXRoleAttribute) as? String
        guard ["AXTextField", "AXTextArea", "AXComboBox"].contains(role ?? ""),
              (attribute(element, kAXSubroleAttribute) as? String) != "AXSecureTextField",
              let selected = attribute(element, kAXSelectedTextRangeAttribute), CFGetTypeID(selected) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(selected as! AXValue, .cfRange, &range), range.location >= 0 else { return nil }
        return Self(pid: app.processIdentifier, element: element, range: range, window: host as! AXUIElement)
    }

    private func matches(_ other: Self?) -> Bool {
        guard let other else { return false }
        return pid == other.pid && CFEqual(window, other.window) && CFEqual(element, other.element)
            && range.location == other.range.location && range.length == other.range.length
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

    func insert(_ raw: String, locale: Locale) async -> Bool {
        guard matches(Self.capture()) else { return false }
        let text = Self.spaced(raw, before: neighbor(at: range.location - 1),
                               after: neighbor(at: range.location + range.length), locale: locale)
        guard matches(Self.capture()) else { return false }
        var writable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &writable) == .success, writable.boolValue {
            return AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFString) == .success
        }
        // Only borrow a plain-text or empty clipboard. Rich, promised, and private
        // clipboard items are left alone. The user can explicitly choose Copy instead.
        let board = NSPasteboard.general
        let initialCount = board.changeCount
        let types = board.types ?? []
        guard types.isEmpty || (types == [.string] && board.pasteboardItems?.count == 1) else { return false }
        let previous = board.string(forType: .string)
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false),
              initialCount == board.changeCount, matches(Self.capture()) else { return false }
        board.clearContents()
        guard board.setString(text, forType: .string) else {
            if let previous { board.setString(previous, forType: .string) }
            return false
        }
        let stamp = board.changeCount
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)
        // Avoid reading the document. Verify the selection advanced as expected.
        let end = range.location + (text as NSString).length
        var confirmed = false
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(40))
            if let after = Self.capture(), after.pid == pid, CFEqual(after.element, element),
               after.range.length == 0, after.range.location == end,
               end != range.location || range.length > 0 { confirmed = true; break }
        }
        if board.changeCount == stamp {
            board.clearContents()
            if let previous { board.setString(previous, forType: .string) }
        }
        return confirmed
    }
}
