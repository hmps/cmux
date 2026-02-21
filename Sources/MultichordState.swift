import AppKit

/// Result of feeding a key event into the multichord state machine.
enum MultichordResult {
    /// The event was consumed as part of a chord in progress; do not process further.
    case consumed
    /// A full chord sequence matched an action.
    case matched(KeyboardShortcutSettings.Action)
    /// The chord broke (unexpected key or timeout); state reset. Pass event through.
    case reset
    /// Not a chord leader; pass event through to normal shortcut handling.
    case passthrough
}

/// Tracks multi-key chord state for keyboard shortcuts.
/// Owned by AppDelegate; fed key events from `handleCustomShortcut`.
final class MultichordState {
    enum Phase {
        case idle
        case awaitingNextKey(collected: [StoredShortcut], timestamp: Date)
    }

    private(set) var phase: Phase = .idle

    /// How long to wait for the next chord key before resetting.
    var timeout: TimeInterval = 1.5

    /// Human-readable description of the current chord-in-progress (for UI indicator).
    var pendingDisplayText: String? {
        guard case .awaitingNextKey(let collected, _) = phase else { return nil }
        let prefix = collected.map(\.displayString).joined(separator: " ")
        return "\(prefix) …"
    }

    /// Callback fired when the chord display state changes (for UI indicator).
    var onPhaseChanged: (() -> Void)?

    private var timeoutTimer: Timer?

    // MARK: - Precomputed chord table

    /// Chord bindings indexed by their first step for fast leader lookup.
    /// Rebuilt when shortcuts change.
    private struct ChordEntry {
        let action: KeyboardShortcutSettings.Action
        let steps: [StoredShortcut]
    }

    private var chordTable: [ChordEntry] = []

    /// Rebuild the chord lookup table. Call after shortcut settings change.
    func rebuildChordTable() {
        chordTable = KeyboardShortcutSettings.Action.allCases.compactMap { action in
            let binding = KeyboardShortcutSettings.binding(for: action)
            guard case .chord(let steps) = binding, steps.count >= 2 else { return nil }
            return ChordEntry(action: action, steps: steps)
        }
    }

    // MARK: - Event handling

    /// Process a key-down event. Returns how the caller should handle it.
    func handleKeyDown(_ event: NSEvent) -> MultichordResult {
        switch phase {
        case .idle:
            return handleIdle(event)
        case .awaitingNextKey(let collected, let timestamp):
            // Check timeout (belt-and-suspenders; timer should have fired).
            if Date().timeIntervalSince(timestamp) > timeout {
                reset()
                return .reset
            }
            return handleAwaitingNextKey(event, collected: collected)
        }
    }

    func reset() {
        let wasActive = pendingDisplayText != nil
        timeoutTimer?.invalidate()
        timeoutTimer = nil
        phase = .idle
        if wasActive { onPhaseChanged?() }
    }

    // MARK: - Private

    private func handleIdle(_ event: NSEvent) -> MultichordResult {
        guard !chordTable.isEmpty else { return .passthrough }

        // Check if this event matches the first step of any chord.
        let matchingLeaders = chordTable.filter { entry in
            shortcutMatchesEvent(entry.steps[0], event: event)
        }

        guard !matchingLeaders.isEmpty else { return .passthrough }

        // Check if any chord is exactly 1 step (shouldn't happen, but safe).
        // Enter awaiting-next-key state.
        guard let step = StoredShortcut.from(event: event) else { return .passthrough }

        startAwaitingNextKey(collected: [step])
        return .consumed
    }

    private func handleAwaitingNextKey(_ event: NSEvent, collected: [StoredShortcut]) -> MultichordResult {
        guard let step = StoredShortcut.from(event: event) else {
            reset()
            return .reset
        }

        let newCollected = collected + [step]

        // Find chords that match the collected steps so far.
        let candidates = chordTable.filter { entry in
            guard entry.steps.count >= newCollected.count else { return false }
            for i in 0..<newCollected.count {
                if !shortcutsMatch(entry.steps[i], newCollected[i]) { return false }
            }
            return true
        }

        // Check for exact match.
        if let exact = candidates.first(where: { $0.steps.count == newCollected.count }) {
            reset()
            return .matched(exact.action)
        }

        // Still have candidates with more steps — keep waiting.
        if !candidates.isEmpty {
            startAwaitingNextKey(collected: newCollected)
            return .consumed
        }

        // No candidates — chord broke.
        reset()
        return .reset
    }

    private func startAwaitingNextKey(collected: [StoredShortcut]) {
        timeoutTimer?.invalidate()
        phase = .awaitingNextKey(collected: collected, timestamp: Date())
        onPhaseChanged?()

        timeoutTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self] _ in
            self?.reset()
        }
    }

    /// Compare two StoredShortcuts for equality (key + modifiers).
    private func shortcutsMatch(_ a: StoredShortcut, _ b: StoredShortcut) -> Bool {
        a.key.lowercased() == b.key.lowercased()
            && a.command == b.command
            && a.shift == b.shift
            && a.option == b.option
            && a.control == b.control
    }

    /// Check if a StoredShortcut matches an NSEvent.
    /// Uses the same normalization as AppDelegate.matchShortcut.
    private func shortcutMatchesEvent(_ shortcut: StoredShortcut, event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.numericPad, .function])
        guard flags == shortcut.modifierFlags else { return false }

        let shortcutKey = shortcut.key.lowercased()

        // Bracket keys — match by keyCode.
        if shortcutKey == "[" || shortcutKey == "]" {
            switch event.keyCode {
            case 33: return shortcutKey == "["
            case 30: return shortcutKey == "]"
            default: return false
            }
        }

        // Arrow keys — match by keyCode.
        switch shortcutKey {
        case "←": return event.keyCode == 123
        case "→": return event.keyCode == 124
        case "↓": return event.keyCode == 125
        case "↑": return event.keyCode == 126
        default: break
        }

        // Tab — match by keyCode.
        if shortcutKey == "\t" {
            return event.keyCode == 48
        }

        // Character match.
        if let chars = event.charactersIgnoringModifiers?.lowercased(), chars == shortcutKey {
            return true
        }

        // KeyCode fallback for control-modified keys.
        if let expectedKeyCode = Self.keyCodeForShortcutKey(shortcutKey) {
            return event.keyCode == expectedKeyCode
        }

        return false
    }

    /// KeyCode lookup (mirrors AppDelegate.keyCodeForShortcutKey).
    private static func keyCodeForShortcutKey(_ key: String) -> UInt16? {
        switch key {
        case "a": return 0;   case "s": return 1;   case "d": return 2
        case "f": return 3;   case "h": return 4;   case "g": return 5
        case "z": return 6;   case "x": return 7;   case "c": return 8
        case "v": return 9;   case "b": return 11;  case "q": return 12
        case "w": return 13;  case "e": return 14;  case "r": return 15
        case "y": return 16;  case "t": return 17;  case "1": return 18
        case "2": return 19;  case "3": return 20;  case "4": return 21
        case "6": return 22;  case "5": return 23;  case "=": return 24
        case "9": return 25;  case "7": return 26;  case "-": return 27
        case "8": return 28;  case "0": return 29;  case "o": return 31
        case "u": return 32;  case "i": return 34;  case "p": return 35
        case "l": return 37;  case "j": return 38;  case "'": return 39
        case "k": return 40;  case ";": return 41;  case "\\": return 42
        case ",": return 43;  case "/": return 44;  case "n": return 45
        case "m": return 46;  case ".": return 47;  case "`": return 50
        default: return nil
        }
    }
}
