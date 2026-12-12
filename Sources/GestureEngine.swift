import Foundation

public enum GestureOutput: Equatable {
    case trigger(slot: GestureSlot, action: ActionSpec)
    case holdDown(slot: GestureSlot, action: ActionSpec)
    case holdUp(slot: GestureSlot, action: ActionSpec)
}

public struct GestureTimings: Codable, Equatable {
    public var doubleClickWindow: TimeInterval
    public var confirmLongPress: TimeInterval
    public var dialLongPress: TimeInterval
    public var thirdLongPress: TimeInterval
    public var voiceRePressCooldown: TimeInterval

    public init(
        doubleClickWindow: TimeInterval = 0.28,
        confirmLongPress: TimeInterval = 0.45,
        dialLongPress: TimeInterval = 1.20,
        thirdLongPress: TimeInterval = 0.40,
        voiceRePressCooldown: TimeInterval = 0.62
    ) {
        self.doubleClickWindow = doubleClickWindow
        self.confirmLongPress = confirmLongPress
        self.dialLongPress = dialLongPress
        self.thirdLongPress = thirdLongPress
        self.voiceRePressCooldown = voiceRePressCooldown
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.doubleClickWindow = try c.decodeIfPresent(TimeInterval.self, forKey: .doubleClickWindow) ?? 0.28
        self.confirmLongPress = try c.decodeIfPresent(TimeInterval.self, forKey: .confirmLongPress) ?? 0.45
        self.dialLongPress = try c.decodeIfPresent(TimeInterval.self, forKey: .dialLongPress) ?? 1.20
        self.thirdLongPress = try c.decodeIfPresent(TimeInterval.self, forKey: .thirdLongPress) ?? 0.40
        self.voiceRePressCooldown = try c.decodeIfPresent(TimeInterval.self, forKey: .voiceRePressCooldown) ?? 0.62
    }

    public func longPressDuration(for button: PhysicalButton) -> TimeInterval {
        switch button {
        case .confirm: return confirmLongPress
        case .dialPress: return dialLongPress
        case .third: return thirdLongPress
        default: return confirmLongPress
        }
    }
}

public final class GestureEngine {
    public var bindings: [GestureSlot: ActionSpec]
    public var timings: GestureTimings
    public var onOutput: ((GestureOutput) -> Void)?

    private var pressed: Set<PhysicalButton> = []
    private var activeHolds: [PhysicalButton: (GestureSlot, ActionSpec)] = [:]
    private var pendingHoldDowns: [PhysicalButton: (slot: GestureSlot, action: ActionSpec, deadline: TimeInterval)] = [:]
    private var lastHoldUpAt: [PhysicalButton: TimeInterval] = [:]
    private var longFired: Set<PhysicalButton> = []
    private var chordConsumed: Set<PhysicalButton> = []

    // Multi-tap state: tracks tap count (1..3) and optional pending timer between releases
    private var tapCounts: [PhysicalButton: Int] = [:]
    private var pendingTapDeadlines: [PhysicalButton: TimeInterval] = [:]

    // Long-press & hold-repeat state
    private var longPressDeadlines: [PhysicalButton: (slot: GestureSlot, action: ActionSpec, deadline: TimeInterval)] = [:]
    private var repeatDeadlines: [PhysicalButton: (slot: GestureSlot, action: ActionSpec, interval: TimeInterval, deadline: TimeInterval)] = [:]
    private var lastThrottleAt: [GestureSlot: TimeInterval] = [:]

    public init(bindings: [GestureSlot: ActionSpec] = [:], timings: GestureTimings = GestureTimings()) {
        self.bindings = bindings
        self.timings = timings
    }

    public var nextDeadline: TimeInterval? {
        let candidates = [
            pendingHoldDowns.values.map(\.deadline).min(),
            pendingTapDeadlines.values.min(),
            longPressDeadlines.values.map(\.deadline).min(),
            repeatDeadlines.values.map(\.deadline).min()
        ].compactMap { $0 }
        return candidates.min()
    }

    public func action(for slot: GestureSlot) -> ActionSpec {
        bindings[slot] ?? .disabled
    }

    public func handle(_ transition: KeyTransition, at now: TimeInterval) {
        advanceTimers(to: now)
        if transition.button.isRotation {
            guard transition.down else { return }
            handleRotation(isRight: transition.button == .dialRight, at: now)
            return
        }

        let btn = transition.button
        if transition.down {
            handleButtonDown(btn, at: now)
        } else {
            handleButtonUp(btn, at: now)
        }
    }

    public func advanceTimers(to now: TimeInterval) {
        // 0. Deferred hold-downs (re-press cooldown guard so rapid voice re-presses never get dropped by IME)
        let dueHolds = pendingHoldDowns
            .filter { $0.value.deadline <= now }
            .sorted { $0.value.deadline < $1.value.deadline }
        for (btn, entry) in dueHolds {
            pendingHoldDowns.removeValue(forKey: btn)
            guard pressed.contains(btn) else { continue }
            activeHolds[btn] = (entry.slot, entry.action)
            emit(.holdDown(slot: entry.slot, action: entry.action))
        }

        // 1. Long-press triggers
        let expiredLong = longPressDeadlines
            .filter { $0.value.deadline <= now }
            .sorted { $0.value.deadline < $1.value.deadline }
        for (btn, entry) in expiredLong {
            longPressDeadlines.removeValue(forKey: btn)
            guard pressed.contains(btn), !chordConsumed.contains(btn) else { continue }
            longFired.insert(btn)
            tapCounts.removeValue(forKey: btn)
            pendingTapDeadlines.removeValue(forKey: btn)
            emit(.trigger(slot: entry.slot, action: entry.action))
            if case .repeatShortcut(_, let ms) = entry.action.kind {
                let interval = max(0.03, TimeInterval(ms) / 1000.0)
                repeatDeadlines[btn] = (entry.slot, entry.action, interval, entry.deadline + interval)
            }
        }

        // 2. Hold-repeat ticks (e.g. continuous Backspace deletion while holding key)
        var guardIterations = 0
        while guardIterations < 32 {
            guardIterations += 1
            let dueRepeats = repeatDeadlines
                .filter { $0.value.deadline <= now }
                .sorted { $0.value.deadline < $1.value.deadline }
            if dueRepeats.isEmpty { break }
            for (btn, entry) in dueRepeats {
                guard pressed.contains(btn), !chordConsumed.contains(btn) else {
                    repeatDeadlines.removeValue(forKey: btn)
                    continue
                }
                emit(.trigger(slot: entry.slot, action: entry.action))
                repeatDeadlines[btn] = (entry.slot, entry.action, entry.interval, entry.deadline + entry.interval)
            }
        }

        // 3. Multi-tap window expirations (only fire if button is NOT currently held down)
        let expiredTaps = pendingTapDeadlines
            .filter { $0.value <= now }
            .sorted { $0.value < $1.value }
        for (btn, _) in expiredTaps {
            pendingTapDeadlines.removeValue(forKey: btn)
            guard !pressed.contains(btn) else { continue }
            let count = tapCounts.removeValue(forKey: btn) ?? 0
            fireTap(count: count, for: btn)
        }
    }

    public func reset() {
        pendingHoldDowns.removeAll()
        longPressDeadlines.removeAll()
        repeatDeadlines.removeAll()
        pendingTapDeadlines.removeAll()
        tapCounts.removeAll()
        let holds = activeHolds.sorted { $0.key.rawValue < $1.key.rawValue }
        activeHolds.removeAll()
        pressed.removeAll()
        longFired.removeAll()
        chordConsumed.removeAll()
        for (_, pair) in holds {
            emit(.holdUp(slot: pair.0, action: pair.1))
        }
    }

    private func handleButtonDown(_ btn: PhysicalButton, at now: TimeInterval) {
        pressed.insert(btn)
        longFired.remove(btn)
        chordConsumed.remove(btn)
        repeatDeadlines.removeValue(forKey: btn)

        // Voice key: 0ms hold-through normally; if re-pressed faster than IME release cooldown,
        // queue holdDown until cooldown elapses so rapid consecutive speech never drops!
        if btn == .voice {
            let spec = action(for: .voiceHold)
            if spec.isEnabled {
                if case .holdModifier = spec.kind {
                    let cooldown = max(0, timings.voiceRePressCooldown)
                    if cooldown > 0, let lastUp = lastHoldUpAt[btn], (now - lastUp) < cooldown {
                        pendingHoldDowns[btn] = (.voiceHold, spec, lastUp + cooldown)
                    } else {
                        activeHolds[btn] = (.voiceHold, spec)
                        emit(.holdDown(slot: .voiceHold, action: spec))
                    }
                } else {
                    emit(.trigger(slot: .voiceHold, action: spec))
                }
            }
            return
        }

        // Cancel pending multi-tap timer immediately on press-down so holding across
        // the window boundary NEVER misfires an earlier click!
        let existingCount = tapCounts[btn] ?? 0
        if existingCount > 0 {
            pendingTapDeadlines.removeValue(forKey: btn)
            return
        }

        // Only arm long-press on the initial press (tapCount == 0)
        if let longSlot = slots(for: btn)?.long {
            let longSpec = action(for: longSlot)
            if longSpec.isEnabled {
                longPressDeadlines[btn] = (longSlot, longSpec, now + timings.longPressDuration(for: btn))
            }
        }
    }

    private func handleButtonUp(_ btn: PhysicalButton, at now: TimeInterval) {
        pressed.remove(btn)
        longPressDeadlines.removeValue(forKey: btn)
        repeatDeadlines.removeValue(forKey: btn)

        if pendingHoldDowns.removeValue(forKey: btn) != nil {
            return
        }

        if let hold = activeHolds.removeValue(forKey: btn) {
            lastHoldUpAt[btn] = now
            emit(.holdUp(slot: hold.0, action: hold.1))
            return
        }

        if btn == .voice {
            return
        }

        if chordConsumed.remove(btn) != nil {
            pendingTapDeadlines.removeValue(forKey: btn)
            tapCounts.removeValue(forKey: btn)
            longFired.remove(btn)
            return
        }

        if longFired.remove(btn) != nil {
            pendingTapDeadlines.removeValue(forKey: btn)
            tapCounts.removeValue(forKey: btn)
            return
        }

        let newCount = (tapCounts[btn] ?? 0) + 1
        let maxTaps = maxConfiguredTapCount(for: btn)

        if newCount >= maxTaps {
            // Reached highest bound tap count -> fire IMMEDIATELY (0ms extra wait!)
            tapCounts.removeValue(forKey: btn)
            pendingTapDeadlines.removeValue(forKey: btn)
            fireTap(count: newCount, for: btn)
        } else {
            // Wait briefly for possible next tap
            tapCounts[btn] = newCount
            pendingTapDeadlines[btn] = now + timings.doubleClickWindow
        }
    }

    private func fireTap(count: Int, for button: PhysicalButton) {
        guard let group = slots(for: button) else { return }
        let slot: GestureSlot?
        switch count {
        case 1: slot = group.single
        case 2: slot = group.double
        case 3: slot = group.triple
        default: slot = group.triple ?? group.double
        }
        if let slot {
            let spec = action(for: slot)
            if spec.isEnabled {
                emit(.trigger(slot: slot, action: spec))
                return
            }
        }
        // Fallback to single if higher tap is disabled
        let fallback = action(for: group.single)
        if fallback.isEnabled {
            emit(.trigger(slot: group.single, action: fallback))
        }
    }

    private func maxConfiguredTapCount(for button: PhysicalButton) -> Int {
        guard let group = slots(for: button) else { return 1 }
        if let triple = group.triple, action(for: triple).isEnabled { return 3 }
        if action(for: group.double).isEnabled { return 2 }
        return 1
    }

    private func handleRotation(isRight: Bool, at now: TimeInterval) {
        let slot: GestureSlot
        if pressed.contains(.dialPress) {
            if longFired.contains(.dialPress) { return }
            consumeChord(for: .dialPress)
            slot = isRight ? .dialHoldRight : .dialHoldLeft
        } else if pressed.contains(.third) {
            if longFired.contains(.third) { return }
            consumeChord(for: .third)
            slot = isRight ? .thirdHoldRight : .thirdHoldLeft
        } else {
            slot = isRight ? .dialRight : .dialLeft
        }

        let spec = action(for: slot)
        guard spec.isEnabled else { return }

        if spec.throttleMs > 0 {
            let interval = TimeInterval(spec.throttleMs) / 1000.0
            if let last = lastThrottleAt[slot], now - last < interval {
                return
            }
            lastThrottleAt[slot] = now
        }
        emit(.trigger(slot: slot, action: spec))
    }

    private func consumeChord(for button: PhysicalButton) {
        chordConsumed.insert(button)
        longPressDeadlines.removeValue(forKey: button)
        repeatDeadlines.removeValue(forKey: button)
        pendingTapDeadlines.removeValue(forKey: button)
        tapCounts.removeValue(forKey: button)
    }

    private func slots(for button: PhysicalButton) -> (single: GestureSlot, double: GestureSlot, triple: GestureSlot?, long: GestureSlot)? {
        switch button {
        case .confirm: return (.confirmClick, .confirmDouble, nil, .confirmLong)
        case .third: return (.thirdClick, .thirdDouble, .thirdTriple, .thirdLong)
        case .dialPress: return (.dialClick, .dialDouble, .dialTriple, .dialLong)
        default: return nil
        }
    }

    private func emit(_ output: GestureOutput) {
        if case .trigger(_, let action) = output, !action.isEnabled {
            return
        }
        onOutput?(output)
    }
}
