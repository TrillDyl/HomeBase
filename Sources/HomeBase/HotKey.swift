import Carbon.HIToolbox

/// System-wide shortcuts. Carbon hot keys need no Accessibility permission.
@MainActor
final class HotKeys {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var installed = false
    private var refs: [EventHotKeyRef?] = []

    /// Returns false if macOS refused the shortcut.
    @discardableResult
    func register(key: Int, modifiers: Int, action: @escaping () -> Void) -> Bool {
        Self.installHandler()
        let id = UInt32(Self.actions.count + 1)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(key), UInt32(modifiers),
            EventHotKeyID(signature: OSType(0x484D4253), id: id),
            GetApplicationEventTarget(), 0, &ref)
        guard status == noErr else { return false }
        Self.actions[id] = action
        refs.append(ref)
        return true
    }

    private static func installHandler() {
        guard !installed else { return }
        installed = true
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let number = id.id
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKeys.actions[number]?() } }
            return noErr
        }, 1, &type, nil, nil)
    }
}
