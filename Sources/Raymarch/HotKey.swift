import Carbon
import RaymarchCore

/// A system-wide hotkey via Carbon, which needs no accessibility permission.
@MainActor
final class HotKey {
    private var ref: EventHotKeyRef?
    private let id: UInt32
    private static var actions: [UInt32: () -> Void] = [:]
    private static var nextID: UInt32 = 1
    private static var handlerInstalled = false

    init?(combo: KeyCombo, action: @escaping () -> Void) {
        HotKey.installHandler()
        id = HotKey.nextID
        HotKey.nextID += 1
        var mods: UInt32 = 0
        if combo.modifiers.contains(.command) { mods |= UInt32(cmdKey) }
        if combo.modifiers.contains(.option) { mods |= UInt32(optionKey) }
        if combo.modifiers.contains(.control) { mods |= UInt32(controlKey) }
        if combo.modifiers.contains(.shift) { mods |= UInt32(shiftKey) }
        let hotKeyID = EventHotKeyID(signature: OSType(0x524D_4348), id: id) // 'RMCH'
        let status = RegisterEventHotKey(UInt32(combo.keyCode), mods, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr else { return nil }
        HotKey.actions[id] = action
    }

    private static func installHandler() {
        guard !handlerInstalled else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr else { return status }
            MainActor.assumeIsolated { HotKey.actions[hotKeyID.id]?() }
            return noErr
        }, 1, &spec, nil, nil)
        handlerInstalled = true
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        let id = self.id
        MainActor.assumeIsolated { _ = HotKey.actions.removeValue(forKey: id) }
    }
}
