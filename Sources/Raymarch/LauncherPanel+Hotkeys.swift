import AppKit
import RaymarchCore

extension LauncherPanel {
    // MARK: Hotkeys and messages

    /// Both global and launcher hotkeys can use the text already typed in the root search.
    func runHotkey(_ command: Command) {
        if isVisible, mode.name == AgentRows.rootMode, let withText = command.withText {
            let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if !typed.isEmpty { return withText(typed) }
        }
        if isVisible && !command.keepsOpen && !command.keepsOpenOnHotkey { dismiss() }
        command.run()
    }

    /// Gets the hidden panel ready for its next opening: searches, lays out and draws `mode` with nothing
    /// typed. Opening it then finds every row already drawn and only has to put the window on screen.
    func prewarm(_ mode: PanelMode, query: String = "") {
        guard !isVisible else { return }
        self.mode = mode
        chooseInput()
        setPlaceholder()
        if self.query != query || inputText != query { input.stringValue = query }
        self.query = query
        results = mode.search(query)
        selected = 0
        offset = 0
        scrollRemainder = 0
        overlay = .none
        statusText = ""
        refresh()
        // A hidden window lays out and draws nothing by itself, so it is told to.
        contentView?.layoutSubtreeIfNeeded()
        for row in rows where !row.isHidden { row.drawIfStale() }
    }

    /// Lays the panel out off screen without taking keyboard focus, for --snapshot: rendering it
    /// must never steal what the user is typing elsewhere.
    func preview(_ mode: PanelMode, query: String = "", actions: Bool = false, record: Bool = false) {
        self.mode = mode
        chooseInput()
        setPlaceholder()
        // Match present(_:query:) on a warm open. Assigning even the same text
        // would reset the editor and measure work that a hotkey never does.
        if self.query != query { input.stringValue = query }
        self.query = query
        results = mode.search(query)
        selected = 0
        offset = 0
        overlay = .none
        // As when presenting, a panel already this size keeps it, along with what is drawn in it.
        let target = NSRect(x: -20000, y: -20000, width: config.appearance.width, height: max(1, frame.height))
        if target != frame { setFrame(target, display: false) }
        if actions && !results.isEmpty { overlay = .actions }
        if record, let item = results.first, let target = item.hotkeyTarget {
            overlay = .recording(target, title: item.title)
            recordingHint = "Press a shortcut"
        }
        refresh()
        orderFrontRegardless()
    }

    /// Starts recording a hotkey for the selected item, as the set_hotkey keybind does.
    func recordHotkeyForSelected() { recordSelected() }

    /// Opens the actions menu for the selected item, as the actions keybind does.
    func openActions() {
        guard !results.isEmpty else { return }
        overlay = .actions
        menuSelected = 0
        refresh()
    }

    func startRecording(_ target: HotkeyTarget, title: String) {
        overlay = .recording(target, title: title)
        onRecording(true)
        recordingHint = "Press a shortcut"
        showStatus("")
        refresh()
    }

    func recordSelected() {
        guard selected < results.count else { return }
        let item = results[selected]
        guard let target = item.hotkeyTarget else { showStatus("\(item.title) can't have a hotkey"); return }
        startRecording(target, title: item.title)
    }

    func record(_ combo: KeyCombo, for target: HotkeyTarget) {
        if config.keybinds.close.contains(combo) { return finishRecording("Cancelled") }
        if let first = pendingRecording?.key {
            if first.acceptsSecondPress(combo) { return finishRecording(onSetHotkey(target, first.doublePress)) }
            if config.keybinds.launch.contains(combo) { return finishRecording(onSetHotkey(target, first)) }
            pendingRecording?.save.cancel()
            pendingRecording = nil
        }
        guard !combo.modifiers.isEmpty || combo.isFunctionKey else {
            recordingHint = "Add a modifier: ⌃ ⌥ ⇧ ⌘"
            return refresh()
        }
        guard combo.configString != nil else { recordingHint = "That key can't be used"; return refresh() }
        let save = DispatchWorkItem { [weak self] in
            guard let self, isRecordingHotkey else { return }
            finishRecording(onSetHotkey(target, combo))
        }
        pendingRecording = (combo, save)
        recordingHint = "\(combo.symbols.joined()) · Tap again for a double press"
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + KeyCombo.doublePressInterval, execute: save)
    }

    func finishRecording(_ message: String) {
        overlay = .none
        showStatus(message)
        refresh()
    }

    /// Shows a message in the footer; it clears itself after a few seconds unless sticky.
    func showStatus(_ text: String, sticky: Bool = false, accent: Bool = false) {
        statusClear?.cancel()
        statusText = text
        status.textColor = NSColor(accent ? config.appearance.accent : config.appearance.dimmed)
        layoutFooter(height: frame.height)
        guard !sticky, !text.isEmpty else { return }
        let clear = DispatchWorkItem { [weak self] in self?.statusText = "" }
        statusClear = clear
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: clear)
    }
}
