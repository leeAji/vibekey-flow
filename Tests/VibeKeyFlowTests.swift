import Foundation

private var passedCount = 0

func expect(_ condition: Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
    if !condition {
        fputs("FAIL [\(file):\(line)]: \(message)\n", stderr)
        exit(1)
    }
    passedCount += 1
}

// MARK: - 1. HID Protocol & Battery & Preferences

func testHIDProtocol() {
    // Round-trip TEA encrypt/decrypt
    let payload: [UInt8] = [1, 11, 0x89, 4, 1]
    let report = BatteryProtocol.report(payload: payload)
    expect(report.count == 64 && report[0] == 0x55, "Encoded report must be 64 bytes with 0x55 header")
    let decoded = BatteryProtocol.decodeReport(report)
    expect(decoded != nil && Array(decoded!.prefix(5)) == payload, "TEA round-trip mismatch")

    // Battery parsing (query reply format)
    let batPayload: [UInt8] = [1, 1, 2, 0x11, 0x50, 0x10, 96, 0, 0, 0, 1, 0] // 0x1050 = 4176mV, 96%, charging
    let batReport = BatteryProtocol.report(payload: batPayload)
    let reading = BatteryProtocol.parseBattery(batReport)
    expect(reading == BatteryReading(percent: 96, millivolts: 4176, charging: true, full: false), "Battery query parse failed")

    // VendorKeyDecoder: 3 buttons + dial press + consecutive rotary pulses
    var decoder = VendorKeyDecoder()
    let voiceDown = BatteryProtocol.report(payload: [0x8b, 0x10, 0x6f, 1, 0])
    let voiceUp   = BatteryProtocol.report(payload: [0x8b, 0x10, 0x6f, 0, 0])
    expect(decoder.consume(voiceDown) == [KeyTransition(button: .voice, down: true)], "Voice down decode")
    expect(decoder.consume(voiceDown).isEmpty, "Duplicate voice down must be suppressed")
    expect(decoder.consume(voiceUp) == [KeyTransition(button: .voice, down: false)], "Voice up decode")

    // Rotary right pulses must NOT be suppressed on repeat
    let rotRight = BatteryProtocol.report(payload: [0x8b, 0x10, 0x72, 1, 4])
    expect(decoder.consume(rotRight) == [KeyTransition(button: .dialRight, down: true), KeyTransition(button: .dialRight, down: false)], "Dial right pulse 1")
    expect(decoder.consume(rotRight) == [KeyTransition(button: .dialRight, down: true), KeyTransition(button: .dialRight, down: false)], "Dial right pulse 2")

    // Preferences parse & payload bounds
    var prefs = DevicePreferences()
    let lightReply = BatteryProtocol.report(payload: [1, 11, 0x88, 0x11, 1, 0, 2])
    expect(prefs.consume(lightReply) && prefs.lightMode == 2, "Light preference parse")
    expect(DevicePreferences.lightPayload(mode: 2) != nil && DevicePreferences.lightPayload(mode: 3) == nil, "Light payload bounds")
    expect(DevicePreferences.sleepPayload(seconds: 0) != nil && DevicePreferences.sleepPayload(seconds: 999) == nil, "Sleep payload bounds")

    // Hooks ACK & Heartbeat
    expect(VendorSession.hooksAcknowledgement([1, 11, 0x89, 0x10, 1]) == true, "Hooks ACK true")
    expect(VendorSession.hooksAcknowledgement([1, 11, 0x89, 0x10, 0]) == false, "Hooks ACK false")
    expect(VendorSession.isHeartbeatReply([6, 1, 0x23, 0, 1]), "Heartbeat reply detection")
}

// MARK: - 2. GestureEngine (Zero-latency, Double/Long, Chords, Throttle, Reset)

func testGestureEngine() {
    let antigravity = ProfileStore.builtInProfiles().first { $0.id == "antigravity" }!
    let engine = GestureEngine(bindings: antigravity.typedBindings(), timings: GestureTimings())
    var outputs: [GestureOutput] = []
    engine.onOutput = { outputs.append($0) }

    // 2.1 Voice key: 0ms hold-through + reset release safety + rapid re-press cooldown guard
    engine.handle(KeyTransition(button: .voice, down: true), at: 1.0)
    expect(outputs.count == 1, "Voice down fires immediately")
    if case .holdDown(let slot, _) = outputs[0] { expect(slot == .voiceHold, "Slot is voiceHold") } else { expect(false, "Expected holdDown") }
    engine.reset()
    expect(outputs.count == 2, "Reset releases active Fn hold")
    if case .holdUp(let slot, _) = outputs[1] { expect(slot == .voiceHold, "Reset holdUp voiceHold") } else { expect(false, "Expected holdUp") }
    outputs.removeAll()

    // 2.1b Rapid re-press within 0.62s IME cooldown defers Fn down until 0.62s then fires cleanly
    engine.handle(KeyTransition(button: .voice, down: true), at: 1.10)
    engine.handle(KeyTransition(button: .voice, down: false), at: 1.30) // lastHoldUpAt = 1.30
    expect(outputs.count == 2, "Normal voice down/up")
    outputs.removeAll()
    engine.handle(KeyTransition(button: .voice, down: true), at: 1.40) // 0.10s after release (<0.62s)
    expect(outputs.isEmpty, "Rapid re-press waits for IME release cooldown")
    engine.advanceTimers(to: 1.93) // 1.30 + 0.62 = 1.92 -> fires clean Fn down while still held
    expect(outputs.count == 1, "Deferred Fn down fires automatically at cooldown boundary")
    if case .holdDown(let slot, _) = outputs[0] { expect(slot == .voiceHold, "Deferred voice holdDown") } else { expect(false, "Expected deferred holdDown") }
    engine.handle(KeyTransition(button: .voice, down: false), at: 2.05)
    expect(outputs.count == 2, "Deferred voice holdUp fires on release")
    outputs.removeAll()

    // 2.1c Rapid tap released BEFORE cooldown expires cancels cleanly (no stray Fn)
    engine.handle(KeyTransition(button: .voice, down: true), at: 2.10) // 0.05s after 2.05
    engine.handle(KeyTransition(button: .voice, down: false), at: 2.15) // released early
    engine.advanceTimers(to: 2.80)
    expect(outputs.isEmpty, "Aborted rapid voice tap must not fire stray Fn")
    outputs.removeAll()

    // 2.2 Confirm key: no double-click bound in v5 -> 0ms immediate single click on release (NEVER misfires send!)
    engine.handle(KeyTransition(button: .confirm, down: true), at: 3.0)
    engine.handle(KeyTransition(button: .confirm, down: false), at: 3.06)
    expect(outputs.count == 1, "Confirm single fires immediately with 0ms delay")
    if case .trigger(let slot, _) = outputs[0] { expect(slot == .confirmClick, "Confirm single click") } else { expect(false, "Expected confirmClick") }
    outputs.removeAll()

    // 2.2b Regression test for mechanical multi-tap:
    // 2nd press arrives at 0.22s (<0.28s window), held across deadline -> NEVER misfires two singleClicks!
    engine.handle(KeyTransition(button: .third, down: true), at: 3.10)
    engine.handle(KeyTransition(button: .third, down: false), at: 3.16)
    engine.handle(KeyTransition(button: .third, down: true), at: 3.38) // 0.22s after 1st release
    engine.advanceTimers(to: 3.48) // crosses 3.16 + 0.28 = 3.44 while 2nd press is still held!
    expect(outputs.isEmpty, "Holding 2nd press across deadline must NOT fire pending singleClick")
    engine.handle(KeyTransition(button: .third, down: false), at: 3.50)
    engine.advanceTimers(to: 3.85) // after 0.28s wait for potential 3rd tap -> fires thirdDouble
    expect(outputs.count == 1, "Double-click spanning deadline fires exactly once")
    if case .trigger(let slot, _) = outputs[0] { expect(slot == .thirdDouble, "Slot is thirdDouble (effort up)") } else { expect(false, "Expected thirdDouble") }
    outputs.removeAll()

    // 2.2c Triple-click on third key -> fires 0ms IMMEDIATELY on 3rd release (effort down ⌃⌥[)!
    engine.handle(KeyTransition(button: .third, down: true), at: 3.86)
    engine.handle(KeyTransition(button: .third, down: false), at: 3.88)
    engine.handle(KeyTransition(button: .third, down: true), at: 3.91)
    engine.handle(KeyTransition(button: .third, down: false), at: 3.93)
    engine.handle(KeyTransition(button: .third, down: true), at: 3.95)
    engine.handle(KeyTransition(button: .third, down: false), at: 3.97)
    expect(outputs.count == 1, "Third triple-click fires immediately at 0ms on 3rd release")
    if case .trigger(let slot, _) = outputs[0] { expect(slot == .thirdTriple, "Slot is thirdTriple (effort down)") } else { expect(false, "Expected thirdTriple") }
    outputs.removeAll()

    // 2.3 Confirm long press -> fires at >=0.45s, release does NOT double-fire single click
    engine.handle(KeyTransition(button: .confirm, down: true), at: 4.0)
    engine.advanceTimers(to: 4.46)
    expect(outputs.count == 1, "Confirm long fires on deadline")
    if case .trigger(let slot, _) = outputs[0] { expect(slot == .confirmLong, "Confirm long press") } else { expect(false, "Expected confirmLong") }
    engine.handle(KeyTransition(button: .confirm, down: false), at: 4.60)
    engine.advanceTimers(to: 4.95)
    expect(outputs.count == 1, "Release after long press must not fire single click")
    outputs.removeAll()

    // 2.4 Third key: single vs double vs long-repeat Backspace
    // Single click waits doubleClickWindow (0.28s)
    engine.handle(KeyTransition(button: .third, down: true), at: 5.0)
    engine.handle(KeyTransition(button: .third, down: false), at: 5.05)
    expect(outputs.isEmpty, "Third single click waits for double-click window")
    engine.advanceTimers(to: 5.36)
    expect(outputs.count == 1, "Third single click fires after window")
    if case .trigger(let slot, _) = outputs[0] { expect(slot == .thirdClick, "Third single click") } else { expect(false, "Expected thirdClick") }
    outputs.removeAll()

    // Double click within window (waits 0.28s for possible 3rd tap)
    engine.handle(KeyTransition(button: .third, down: true), at: 6.0)
    engine.handle(KeyTransition(button: .third, down: false), at: 6.05)
    engine.handle(KeyTransition(button: .third, down: true), at: 6.15)
    engine.handle(KeyTransition(button: .third, down: false), at: 6.20)
    engine.advanceTimers(to: 6.55)
    expect(outputs.count == 1, "Third double click fires once")
    if case .trigger(let slot, _) = outputs[0] { expect(slot == .thirdDouble, "Third double click") } else { expect(false, "Expected thirdDouble") }
    outputs.removeAll()

    // Long press (0.40s) -> continuous Backspace repeat every 180ms, stops IMMEDIATELY on release!
    engine.handle(KeyTransition(button: .third, down: true), at: 7.0)
    engine.advanceTimers(to: 7.35)
    expect(outputs.isEmpty, "Third long repeat must not fire before 0.40s")
    engine.advanceTimers(to: 7.41) // initial fire at 7.40
    expect(outputs.count == 1, "Third long repeat fires initial Backspace at 0.40s")
    engine.advanceTimers(to: 7.78) // +180ms (7.580), +180ms (7.760) -> total 3 deletes
    expect(outputs.count == 3, "Third long repeat fires smoothly every 180ms (got \(outputs.count))")
    engine.handle(KeyTransition(button: .third, down: false), at: 7.80)
    engine.advanceTimers(to: 8.30)
    expect(outputs.count == 3, "Repeat stops immediately on release and never fires single click")
    outputs.removeAll()

    // 2.5 Chord: hold dialPress (0.85s human pause < 1.20s) + rotate -> dialHoldLeft with 180ms throttle, suppresses dialClick & dialLong!
    engine.handle(KeyTransition(button: .dialPress, down: true), at: 10.0)
    engine.advanceTimers(to: 10.85) // human hesitation < 1.20s must NOT misfire dialLong!
    expect(outputs.isEmpty, "Dial press at 0.85s must not prematurely fire dialLong")
    engine.handle(KeyTransition(button: .dialLeft, down: true), at: 10.86)
    engine.handle(KeyTransition(button: .dialLeft, down: true), at: 10.92) // throttled (<180ms)
    engine.handle(KeyTransition(button: .dialLeft, down: true), at: 11.10) // allowed (>=180ms)
    engine.advanceTimers(to: 11.50) // past dialLongPress 1.20s - MUST NOT fire dialLong
    engine.handle(KeyTransition(button: .dialPress, down: false), at: 11.55)
    engine.advanceTimers(to: 12.00)
    expect(outputs.count == 2, "Dial hold+rotate fired twice (throttled) and suppressed click/long")
    for out in outputs {
        if case .trigger(let slot, _) = out { expect(slot == .dialHoldLeft, "Slot is dialHoldLeft") } else { expect(false, "Expected dialHoldLeft") }
    }
    outputs.removeAll()

    // 2.5b Once dialLong fires (>=1.20s), subsequent jitter rotation while still holding must NOT leak dialHold!
    engine.handle(KeyTransition(button: .dialPress, down: true), at: 12.05)
    engine.advanceTimers(to: 13.28)
    expect(outputs.count == 1, "Dial long fires at 1.20s")
    if case .trigger(let slot, _) = outputs[0] { expect(slot == .dialLong, "Slot is dialLong") } else { expect(false, "Expected dialLong") }
    engine.handle(KeyTransition(button: .dialRight, down: true), at: 13.30) // accidental twist after long-press
    engine.handle(KeyTransition(button: .dialPress, down: false), at: 13.35)
    expect(outputs.count == 1, "Rotation after dialLong must be suppressed")
    outputs.removeAll()

    // 2.6 Chord: hold third + rotate (custom binding test) -> thirdHoldRight with 200ms throttle, suppresses thirdClick & thirdLong!
    var chordBindings = antigravity.typedBindings()
    chordBindings[.thirdHoldRight] = ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.rightBracket, modifiers: [.control, .option])), label: "CustomChord", throttleMs: 200)
    let chordEngine = GestureEngine(bindings: chordBindings, timings: GestureTimings())
    var chordOutputs: [GestureOutput] = []
    chordEngine.onOutput = { chordOutputs.append($0) }
    chordEngine.handle(KeyTransition(button: .third, down: true), at: 12.0)
    chordEngine.handle(KeyTransition(button: .dialRight, down: true), at: 12.05)
    chordEngine.handle(KeyTransition(button: .dialRight, down: true), at: 12.10) // throttled (<200ms)
    chordEngine.advanceTimers(to: 12.75) // past thirdLongPress 0.60s - MUST NOT fire thirdLong
    chordEngine.handle(KeyTransition(button: .third, down: false), at: 12.80)
    chordEngine.advanceTimers(to: 13.20)
    expect(chordOutputs.count == 1, "Third hold+rotate fired once and suppressed Esc/Cancel")
    if case .trigger(let slot, _) = chordOutputs[0] { expect(slot == .thirdHoldRight, "Slot is thirdHoldRight") } else { expect(false, "Expected thirdHoldRight") }

    // 2.6b Built-in Antigravity v9 defaults: confirmDouble=disabled, thirdDouble=⌃⌥], thirdTriple=⌃⌥[, thirdLong=repeat ⌫, dialTriple=cycleApps
    let expectedCycle: ActionKind = .cycleApps(apps: ["com.google.antigravity", "com.openai.codex", "com.tencent.xinWeChat"])
    expect(!antigravity.action(for: .confirmDouble).isEnabled, "Confirm double disabled for 0ms safe send")
    expect(antigravity.action(for: .thirdDouble).kind == .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.rightBracket, modifiers: [.control, .option])), "Antigravity thirdDouble raises effort")
    expect(antigravity.action(for: .thirdTriple).kind == .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.leftBracket, modifiers: [.control, .option])), "Antigravity thirdTriple lowers effort")
    expect(antigravity.action(for: .thirdLong).kind == .repeatShortcut(shortcut: KeyShortcut(keyCode: KeyCodeCatalog.deleteKey), intervalMs: 180), "Antigravity thirdLong continuous Backspace")
    expect(antigravity.action(for: .dialTriple).kind == expectedCycle, "Antigravity dialTriple cycles AGY -> Codex -> WeChat")
    expect(!antigravity.action(for: .thirdHoldLeft).isEnabled && !antigravity.action(for: .thirdHoldRight).isEnabled, "Cross-key thirdHold disabled by default for one-hand ergonomics")

    // 2.7 Plain dial scroll in Antigravity: cursor-independent ⌃⌥, / ⌃⌥. with 0ms throttle
    engine.handle(KeyTransition(button: .dialRight, down: true), at: 14.00)
    engine.handle(KeyTransition(button: .dialRight, down: true), at: 14.02)
    expect(outputs.count == 2, "Plain scroll has zero throttle")
    if case .trigger(let slot, let spec) = outputs[0] {
        expect(slot == .dialRight && spec.kind == .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.period, modifiers: [.control, .option])), "Antigravity clockwise scroll sends ⌃⌥.")
    } else {
        expect(false, "Expected dialRight ⌃⌥.")
    }
}

// MARK: - 3. ProfileStore Routing & JSON Persistence

func testProfileStore() {
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("vibekey-test-\(UUID().uuidString)")
    let cfgURL = tmpDir.appendingPathComponent("profiles.json")
    defer { try? FileManager.default.removeItem(at: tmpDir) }

    let store = ProfileStore(fileURL: cfgURL)
    let expectedCycle: ActionKind = .cycleApps(apps: ["com.google.antigravity", "com.openai.codex", "com.tencent.xinWeChat"])
    expect(store.resolveProfile(forBundleID: "com.google.antigravity").id == "antigravity", "Antigravity bundle route")
    expect(store.resolveProfile(forBundleID: "com.openai.codex").id == "codex", "Codex bundle route")
    expect(store.resolveProfile(forBundleID: "com.tencent.xinWeChat").id == "wechat", "WeChat bundle route")
    expect(store.resolveProfile(forBundleID: "com.apple.Safari").id == "default", "Unknown app routes to default")
    expect(store.resolveProfile(forBundleID: "com.apple.Safari", lockedProfileID: "antigravity").id == "antigravity", "Locked profile overrides auto route")

    // Codex profile defaults verification
    let codex = store.profile(byID: "codex")!
    expect(codex.action(for: .confirmLong).kind == .scrollToBottom, "Codex confirmLong scrolls to bottom")
    expect(codex.action(for: .thirdDouble).kind == .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.rightBracket, modifiers: [.control, .option])), "Codex thirdDouble raises effort")
    expect(codex.action(for: .thirdTriple).kind == .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.leftBracket, modifiers: [.control, .option])), "Codex thirdTriple lowers effort")
    expect(!codex.action(for: .dialClick).isEnabled && !codex.action(for: .dialLong).isEnabled, "Codex dialClick and dialLong disabled by default")
    expect(codex.action(for: .dialTriple).kind == expectedCycle, "Codex dialTriple cycles AGY -> Codex -> WeChat")

    // JSON round-trip after mutation
    var wechat = store.profile(byID: "wechat")!
    wechat.set(ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.keyM, modifiers: [.command])), label: "TestMute"), for: .dialDouble)
    store.updateProfile(wechat)

    let reloaded = ProfileStore(fileURL: cfgURL)
    expect(reloaded.profile(byID: "wechat")?.action(for: .dialDouble).label == "TestMute", "Persisted JSON reload")
    expect(reloaded.profile(byID: "wechat")?.action(for: .thirdDouble).kind == expectedCycle, "cycleApps Codable round-trip")
    expect(reloaded.profile(byID: "codex")?.action(for: .confirmLong).kind == .scrollToBottom, "scrollToBottom Codable round-trip")
    expect(reloaded.profile(byID: "wechat")?.action(for: .thirdLong).kind == .repeatShortcut(shortcut: KeyShortcut(keyCode: KeyCodeCatalog.deleteKey), intervalMs: 180), "repeatShortcut Codable round-trip")
    expect(reloaded.profile(byID: "wechat")?.action(for: .dialHoldLeft).kind == .invokeMenu(path: ["显示", "显示上一个会话"]), "invokeMenu Codable round-trip")

    // Legacy v1 config automatically upgrades to currentSchemaVersion
    let legacy = ProfileConfigFile(schemaVersion: 1, profiles: [AppProfile(id: "old", name: "Old", bundleIdentifiers: [], isDefault: true, bindings: [:])])
    let legacyData = try! JSONEncoder().encode(legacy)
    try! legacyData.write(to: cfgURL)
    let upgraded = ProfileStore(fileURL: cfgURL)
    expect(upgraded.config.schemaVersion == ProfileConfigFile.currentSchemaVersion, "Legacy schema v1 auto-migrates to latest")
    expect(upgraded.profile(byID: "antigravity") != nil, "Upgraded store contains Antigravity defaults")
    expect(upgraded.profile(byID: "codex") != nil, "Upgraded store contains Codex defaults")
    expect(upgraded.profile(byID: "wechat")?.action(for: .dialDouble).kind == .invokeMenu(path: ["显示", "显示下一个未读会话"]), "WeChat dialDouble next unread menu")
}

// MARK: - 4. Local HTTP Parser & Response

func testLocalHTTP() {
    let raw = Data("POST /light HTTP/1.1\r\nHost: 127.0.0.1:41905\r\nContent-Length: 10\r\n\r\n{\"mode\":2}".utf8)
    let req = LocalHTTPParser.parse(raw)
    expect(req?.method == "POST" && req?.path == "/light", "HTTP request line parsed")
    expect((req?.jsonObject()?["mode"] as? Int) == 2, "HTTP JSON body parsed")

    let res = LocalHTTPResponse.ok(["ok": true, "mode": 2])
    let wire = String(data: res.serialize(), encoding: .utf8) ?? ""
    expect(wire.hasPrefix("HTTP/1.1 200 OK\r\n") && wire.contains("\"mode\":2"), "HTTP response serialization")
    expect(LocalHTTPParser.parse(Data("INVALID".utf8)) == nil, "Malformed request rejected")
}

@main
struct TestRunner {
    static func main() {
        testHIDProtocol()
        testGestureEngine()
        testProfileStore()
        testLocalHTTP()
        print("ALL PASS (\(passedCount) assertions verified)")
    }
}
