import Carbon

enum Shortcut: String, CaseIterable, Identifiable {
    case space = "Space", d = "D", v = "V"
    var id: Self { self }
    var key: UInt32 {
        switch self { case .space: UInt32(kVK_Space); case .d: UInt32(kVK_ANSI_D); case .v: UInt32(kVK_ANSI_V) }
    }
    var label: String { "⌃⌥" + rawValue }
}

struct ShortcutLatch {
    private var down: Set<UInt32> = []
    mutating func firstPress(_ key: UInt32, pressed: Bool) -> Bool {
        if pressed { return down.insert(key).inserted }
        down.remove(key)
        return false
    }
}

@MainActor
final class Shortcuts {
    static let shared = Shortcuts()
    var event: ((UInt32, Bool) -> Void)?
    private var keys: [UInt32: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    private let signature: OSType = 0x56464C57

    func configure(_ shortcut: Shortcut) -> Bool {
        if handler == nil {
            var types = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                         EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
            let status = InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                               nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard status == noErr, id.signature == 0x56464C57 else { return OSStatus(eventNotHandledErr) }
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                MainActor.assumeIsolated { Shortcuts.shared.event?(id.id, pressed) }
                return noErr
            }, types.count, &types, nil, &handler)
            guard status == noErr else { return false }
        }
        remove(1)
        remove(2)
        let modifiers = UInt32(controlKey | optionKey)
        let primary = register(1, key: shortcut.key, modifiers: modifiers)
        if primary { _ = register(2, key: shortcut.key, modifiers: modifiers | UInt32(shiftKey)) }
        return primary
    }

    func allowCancel(_ enabled: Bool) {
        if enabled && keys[3] == nil { _ = register(3, key: UInt32(kVK_Escape), modifiers: 0) }
        if !enabled { remove(3) }
    }

    func unregisterAll() {
        for id in Array(keys.keys) { remove(id) }
    }

    private func register(_ id: UInt32, key: UInt32, modifiers: UInt32) -> Bool {
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(key, modifiers, EventHotKeyID(signature: signature, id: id),
                                         GetEventDispatcherTarget(), 0, &reference)
        keys[id] = reference
        return status == noErr
    }

    private func remove(_ id: UInt32) {
        if let key = keys.removeValue(forKey: id) { UnregisterEventHotKey(key) }
    }
}
