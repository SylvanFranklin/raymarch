import Carbon
import RaymarchCore

/// A system-wide hotkey via Carbon, which needs no accessibility permission.
@MainActor
final class HotKey {
    private var ref: EventHotKeyRef?
    private let id: UInt32
    let combo: KeyCombo
    private let action: () -> Void
    private let release: (() -> Void)?
    private static var handlers: [UInt32: (Bool) -> Void] = [:]
    private static weak var pending: HotKey?
    private var timeout: DispatchWorkItem?
    private var completedPair = false
    private(set) var bareKey: HotKey?
    private static var nextID: UInt32 = 1
    private static var handlerInstalled = false
    /// Hotkeys currently held down. Holding a hotkey makes the system repeat its press events;
    /// only the first press of each hold runs the action, so the panel doesn't flicker open and shut.
    private static var held: Set<UInt32> = []
    /// A hotkey is held down now.
    static var anyHeld: Bool { !held.isEmpty }

    /// `release` runs when the key is let go after a press that ran `action`.
    init?(combo: KeyCombo, release: (() -> Void)? = nil, register: Bool = true, action: @escaping () -> Void) {
        self.combo = combo
        self.action = action
        self.release = release
        id = HotKey.nextID
        HotKey.nextID += 1
        // Exercise the same state machine in tests without taking over the user's keys.
        guard register else { return }
        HotKey.installHandler()
        var mods: UInt32 = 0
        if combo.modifiers.contains(.command) { mods |= UInt32(cmdKey) }
        if combo.modifiers.contains(.option) { mods |= UInt32(optionKey) }
        if combo.modifiers.contains(.control) { mods |= UInt32(controlKey) }
        if combo.modifiers.contains(.shift) { mods |= UInt32(shiftKey) }
        let hotKeyID = EventHotKeyID(signature: OSType(0x524D_4348), id: id) // 'RMCH'
        let status = RegisterEventHotKey(UInt32(combo.keyCode), mods, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr else { return nil }
        HotKey.handlers[id] = { [weak self] pressed in self?.receive(pressed: pressed) }
    }

    /// The Carbon handler delivers down/up pairs. A held key can send many downs.
    func receive(pressed: Bool) {
        if pressed {
            guard Self.held.insert(id).inserted else { return }
            if let waiting = Self.pending, self !== waiting && self !== waiting.bareKey { waiting.cancel() }
            if combo.isDoublePress {
                guard Self.pending === self else { return }
                cancel()
                completedPair = true
            }
            action()
        } else {
            guard Self.held.remove(id) != nil else { return }
            if combo.isDoublePress && !completedPair { return arm() }
            completedPair = false
            release?()
        }
    }

    /// Arm only after key-up. The original hotkey handles held modifiers. Register just
    /// the matching bare key briefly so the user can release the modifiers between taps.
    private func arm() {
        Self.pending?.cancel()
        Self.pending = self
        if !combo.modifiers.isEmpty {
            let key = KeyCombo(keyCode: combo.keyCode, modifiers: [])
            bareKey = HotKey(combo: key, release: { [weak self] in
                self?.bareKey = nil
                self?.release?()
            }, register: ref != nil) { [weak self] in
                guard let self, Self.pending === self else { return }
                // Keep the registration through key-up for hold-to-record commands.
                cancel(keepBareKey: true)
                action()
            }
        }
        let expire = DispatchWorkItem { [weak self] in self?.cancel() }
        timeout = expire
        DispatchQueue.main.asyncAfter(deadline: .now() + KeyCombo.doublePressInterval, execute: expire)
    }

    private func cancel(keepBareKey: Bool = false) {
        if Self.pending === self { Self.pending = nil }
        timeout?.cancel()
        timeout = nil
        if !keepBareKey { bareKey = nil }
    }

    private static func installHandler() {
        guard !handlerInstalled else { return }
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr else { return status }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            MainActor.assumeIsolated { HotKey.handlers[hotKeyID.id]?(pressed) }
            return noErr
        }, specs.count, &specs, nil, nil)
        handlerInstalled = true
    }

    /// Whether any modifier or other key is held down right now, anywhere in the session.
    static var keysDown: Bool {
        let modifiers: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn]
        if !CGEventSource.flagsState(.combinedSessionState).intersection(modifiers).isEmpty { return true }
        return (0..<128).contains { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0)) }
    }

    /// Returns when every key is let go, or after `seconds`. Returns whether a wait was necessary.
    @discardableResult
    static func keysReleased(within seconds: TimeInterval) async -> Bool {
        guard keysDown else { return false }
        let start = Date()
        while keysDown, Date().timeIntervalSince(start) < seconds { try? await Task.sleep(for: .milliseconds(20)) }
        return true
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        let id = self.id
        MainActor.assumeIsolated {
            _ = HotKey.handlers.removeValue(forKey: id)
            HotKey.held.remove(id)
        }
    }
}
