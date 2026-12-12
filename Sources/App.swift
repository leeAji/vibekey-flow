import AppKit
import IOKit.hid
import ApplicationServices
import ServiceManagement
import UniformTypeIdentifiers

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    var window: NSWindow?
    var statusLabel: NSTextField?
    var editingProfilePopup: NSPopUpButton?
    var editingProfileMetaLabel: NSTextField?
    var profileLockPopup: NSPopUpButton?
    var gestureValueLabels: [GestureSlot: NSTextField] = [:]
    var gestureRecordButtons: [GestureSlot: NSButton] = [:]
    var gestureQuickPopups: [GestureSlot: NSPopUpButton] = [:]
    var noisePopup: NSPopUpButton?
    var sleepPopup: NSPopUpButton?
    var lightPopup: NSPopUpButton?
    var loginCheck: NSButton?
    var percentCheck: NSButton?
    var hudCheck: NSButton?
    var apiCheck: NSButton?
    var preferenceLabel: NSTextField?

    let store = ProfileStore()
    let hid = HIDDeviceManager()
    let dispatcher = EventDispatcher()
    let hud = HUDController()
    let apiServer = LocalAPIServer(port: 41905)
    let shortcutCapture = ShortcutCapturePanel()

    var decoder = VendorKeyDecoder()
    lazy var engine = GestureEngine(bindings: [:], timings: store.config.timings)
    var activeProfile: AppProfile!
    var editingProfileID: String = "antigravity"
    var frontmostBundleID: String?

    var sessionActive = false
    var sessionRequested = false
    var lastHeartbeat = Date.distantPast
    var lastHeartbeatReply = Date.distantPast
    var sessionRequestedAt = Date.distantPast
    var lastReconnect = Date.distantPast
    var lastPreferenceQuery = Date.distantPast

    var status = "等待 AU05 连接"
    var latestEvent = "等待按键"
    var paused = false
    var sleeping = false
    var menuIsOpen = false

    var preferences = DevicePreferences()
    var preferenceStatus = "等待设备设置"
    var preferenceUpdated: Date?
    var pendingCommand: UInt8?
    var pendingCheck: ((DevicePreferences) -> Bool)?
    var pendingTimeout: DispatchWorkItem?

    var tickTimer: Timer?
    var gestureTimer: DispatchWorkItem?
    var signalSources: [DispatchSourceSignal] = []

    var showPercent: Bool { !UserDefaults.standard.bool(forKey: "hideBatteryPercent") }
    var hudEnabled: Bool {
        if UserDefaults.standard.object(forKey: "hudEnabled") == nil { return true }
        return UserDefaults.standard.bool(forKey: "hudEnabled")
    }
    var apiEnabled: Bool {
        if UserDefaults.standard.object(forKey: "apiEnabled") == nil { return true }
        return UserDefaults.standard.bool(forKey: "apiEnabled")
    }
    var lockedProfileID: String? {
        get {
            let val = UserDefaults.standard.string(forKey: "lockedProfileID")
            return (val?.isEmpty ?? true) ? nil : val
        }
        set {
            UserDefaults.standard.set(newValue ?? "", forKey: "lockedProfileID")
        }
    }

    var officialRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "ulanzi.UlanziStudio").isEmpty
    }

    var logURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/VibeKey Flow.log")
    }

    func log(_ message: String) {
        if let attrs = try? FileManager.default.attributesOfItem(atPath: logURL.path),
           let size = attrs[.size] as? Int, size > 512_000 {
            try? Data().write(to: logURL)
        }
        let data = "\(Date().ISO8601Format()) \(message)\n".data(using: .utf8)!
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        if let f = try? FileHandle(forWritingTo: logURL) {
            defer { try? f.close() }
            _ = try? f.seekToEnd()
            try? f.write(contentsOf: data)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let bid = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bid).count > 1 {
            NSApp.terminate(nil)
            return
        }

        paused = UserDefaults.standard.bool(forKey: "paused")
        hud.enabled = hudEnabled
        frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        activeProfile = store.resolveProfile(forBundleID: frontmostBundleID, lockedProfileID: lockedProfileID)
        editingProfileID = activeProfile.id
        applyProfileToEngine(activeProfile, announce: false)

        engine.onOutput = { [weak self] output in
            self?.handleGestureOutput(output)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "dial.medium.fill", accessibilityDescription: "VibeKey Flow")
        buildMenu()

        hid.onChange = { [weak self] in
            guard let self else { return }
            if !self.hid.connected {
                self.detach()
                self.status = "AU05 已断开"
                self.preferences = DevicePreferences()
                self.preferenceUpdated = nil
            }
            self.refresh()
        }
        hid.onRawReport = { [weak self] report in
            self?.receiveVendorReport(report)
        }
        hid.start()

        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        if let tickTimer {
            RunLoop.main.add(tickTimer, forMode: .common)
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(frontmostAppChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)

        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { NSApp.terminate(nil) }
            src.resume()
            signalSources.append(src)
        }

        setupLocalAPI()
        if apiEnabled { _ = apiServer.start() }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.queryPreferences()
            self?.tick()
        }

        log("started · profile=\(activeProfile.id)")

        if !UserDefaults.standard.bool(forKey: "shownWelcome") || CommandLine.arguments.contains("--settings") || !AXIsProcessTrusted() {
            UserDefaults.standard.set(true, forKey: "shownWelcome")
            showSettings()
        }
    }

    // MARK: - Profile Routing

    @objc func frontmostAppChanged(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        frontmostBundleID = app.bundleIdentifier
        recomputeActiveProfile(announce: true)
    }

    func recomputeActiveProfile(announce: Bool) {
        let next = store.resolveProfile(forBundleID: frontmostBundleID, lockedProfileID: lockedProfileID)
        let changed = next.id != activeProfile?.id
        activeProfile = next
        applyProfileToEngine(next, announce: announce && changed)
        refresh()
    }

    func applyProfileToEngine(_ profile: AppProfile, announce: Bool) {
        engine.reset()
        dispatcher.releaseAllModifiers()
        engine.timings = store.config.timings
        engine.bindings = profile.typedBindings()
        scheduleNextGestureTimer()
        if announce && sessionActive && !paused {
            hud.show(title: "预设：\(profile.name)", subtitle: "VibeKey Flow", duration: 0.95)
            log("profile switched -> \(profile.id)")
        }
    }

    // MARK: - Gesture Dispatch

    private func handleGestureOutput(_ output: GestureOutput) {
        dispatcher.perform(output)
        switch output {
        case .holdDown(let slot, let action):
            latestEvent = "[\(activeProfile.name)] \(slot.displayName) · 按下 · \(action.summary)"
            log(latestEvent)
        case .holdUp(let slot, let action):
            latestEvent = "[\(activeProfile.name)] \(slot.displayName) · 松开 · \(action.summary)"
            log(latestEvent)
        case .trigger(let slot, let action):
            latestEvent = "[\(activeProfile.name)] \(slot.displayName) · \(action.summary)"
            log(latestEvent)
            if action.showHUD {
                hud.show(title: action.label.isEmpty ? action.kind.displayString : action.label, subtitle: activeProfile.name, duration: 0.95)
            }
        }
        refresh()
    }

    private func scheduleNextGestureTimer() {
        gestureTimer?.cancel()
        gestureTimer = nil
        guard let deadline = engine.nextDeadline else { return }
        let delay = max(0.005, deadline - ProcessInfo.processInfo.systemUptime)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.engine.advanceTimers(to: ProcessInfo.processInfo.systemUptime)
            self.scheduleNextGestureTimer()
        }
        gestureTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: - HID Session

    func beginSession() {
        guard !paused, !sleeping, !officialRunning, hid.connected, AXIsProcessTrusted(), !sessionRequested else { return }
        sessionRequested = true
        sessionRequestedAt = Date()
        lastHeartbeatReply = Date()
        lastHeartbeat = Date()
        _ = hid.send(BatteryProtocol.report(payload: VendorSession.handshake(UInt32.random(in: 0...UInt32.max))))
        _ = hid.send(BatteryProtocol.report(payload: VendorSession.heartbeat))
        let result = hid.send(BatteryProtocol.report(payload: VendorSession.hooks(true)))
        if result != kIOReturnSuccess {
            detach()
            status = "按键通道开启失败，请重试"
        } else {
            status = "正在连接 AU05 按键通道…"
        }
        refresh()
    }

    func detach(restoreDevice: Bool = true) {
        gestureTimer?.cancel()
        gestureTimer = nil
        engine.reset()
        dispatcher.releaseAllModifiers()
        _ = decoder.reset()
        if sessionRequested && restoreDevice && hid.connected {
            _ = hid.send(BatteryProtocol.report(payload: VendorSession.hooks(false)))
        }
        sessionRequested = false
        sessionActive = false
    }

    func receiveVendorReport(_ report: [UInt8]) {
        guard let d = BatteryProtocol.decodeReport(report) else { return }
        if VendorSession.isHeartbeatReply(d) {
            lastHeartbeatReply = Date()
            return
        }
        if let enabled = VendorSession.hooksAcknowledgement(d), sessionRequested {
            sessionActive = enabled
            if enabled {
                status = "AU05 已连接 · 当前预设：\(activeProfile.name)"
                log("session active")
            } else {
                detach(restoreDevice: false)
                status = "设备按键模式已关闭"
            }
            refresh()
            return
        }
        if d[0] == 0x8b, d[1] == 0x10 {
            guard sessionRequested, !paused, !sleeping, !officialRunning, AXIsProcessTrusted() else { return }
            sessionActive = true
            lastHeartbeatReply = Date()
            status = "AU05 已连接 · 当前预设：\(activeProfile.name)"
            let now = ProcessInfo.processInfo.systemUptime
            for transition in decoder.consume(report) {
                engine.handle(transition, at: now)
            }
            scheduleNextGestureTimer()
            return
        }
        receivePreferences(report)
    }

    func tick() {
        guard !sleeping else { return }
        if officialRunning {
            detach(restoreDevice: false)
            status = "Ulanzi Studio 正在运行 · 已礼让控制权"
        } else if paused {
            status = "已暂停 · 恢复设备原生按键"
        } else if !AXIsProcessTrusted() {
            detach()
            status = "请开启辅助功能权限（开启后自动建连）"
        } else if !hid.connected {
            detach()
            status = "未检测到 AU05 接收器"
        } else if !sessionRequested {
            if Date().timeIntervalSince(lastReconnect) > 1.5 {
                lastReconnect = Date()
                beginSession()
            }
        } else {
            if Date().timeIntervalSince(lastHeartbeat) >= 1 {
                lastHeartbeat = Date()
                let res = hid.send(BatteryProtocol.report(payload: VendorSession.heartbeat))
                if res != kIOReturnSuccess {
                    detach()
                    status = "设备通信中断 · 自动重连中"
                }
            }
            if (sessionActive && Date().timeIntervalSince(lastHeartbeatReply) > 5) ||
                (!sessionActive && Date().timeIntervalSince(sessionRequestedAt) > 4) {
                detach()
                status = "设备未响应心跳 · 自动重连中"
            }
        }
        if hid.connected, Date().timeIntervalSince(lastPreferenceQuery) > 60 {
            queryPreferences()
        }
        refresh()
    }

    // MARK: - Device Preferences

    @objc func refreshDevice() {
        hid.queryBattery()
        queryPreferences()
    }

    func queryPreferences() {
        guard !sleeping, hid.connected else { return }
        lastPreferenceQuery = Date()
        for (i, payload) in DevicePreferences.queries.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.2) { [weak self] in
                guard let self, !self.sleeping else { return }
                _ = self.hid.send(BatteryProtocol.report(payload: payload))
            }
        }
    }

    func receivePreferences(_ report: [UInt8]) {
        guard let data = BatteryProtocol.decodeReport(report) else { return }
        _ = preferences.consume(report)
        if data[0] & 0x1f == 1, [0x90, 0x42, 0x88].contains(data[2]), data[3] & 0x1f == 0x11 {
            preferenceUpdated = Date()
            if let cmd = pendingCommand, cmd == data[2], let check = pendingCheck {
                if check(preferences) {
                    pendingTimeout?.cancel()
                    pendingCommand = nil
                    pendingCheck = nil
                    preferenceStatus = "已保存并从设备确认"
                }
            } else if pendingCommand == nil {
                preferenceStatus = "硬件参数已同步"
            }
        }
        refresh()
    }

    func writePreference(_ payload: [UInt8], check: @escaping (DevicePreferences) -> Bool) {
        guard pendingCommand == nil, hid.connected else { return }
        pendingCommand = payload[2]
        pendingCheck = check
        preferenceStatus = "正在写入设备并确认…"
        let res = hid.send(BatteryProtocol.report(payload: payload))
        if res != kIOReturnSuccess {
            pendingCommand = nil
            pendingCheck = nil
            preferenceStatus = "写入失败，请检查接收器连接"
            refresh()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.queryPreferences()
        }
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.pendingCommand != nil else { return }
            self.pendingCommand = nil
            self.pendingCheck = nil
            self.preferenceStatus = "未能确认保存结果，请点击刷新"
            self.refresh()
        }
        pendingTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: timeout)
        refresh()
    }

    // MARK: - Local HTTP API

    private func setupLocalAPI() {
        apiServer.handler = { [weak self] req in
            guard let self else { return .badRequest("App terminating") }
            switch (req.method, req.path) {
            case ("GET", "/status"):
                return .ok([
                    "ok": true,
                    "app": "VibeKey Flow",
                    "connected": self.hid.connected,
                    "sessionActive": self.sessionActive,
                    "paused": self.paused,
                    "activeProfile": self.activeProfile.id,
                    "activeProfileName": self.activeProfile.name,
                    "lockedProfile": self.lockedProfileID ?? "",
                    "batteryPercent": self.hid.reading?.percent ?? -1,
                    "charging": self.hid.reading?.charging ?? false,
                    "lightMode": self.preferences.lightMode.map(Int.init) ?? -1,
                    "noiseEnabled": self.preferences.noiseLevel.map { $0 == 1 } ?? false,
                    "sleepSeconds": self.preferences.sleepSeconds.map(Int.init) ?? -1
                ])
            case ("POST", "/light"):
                guard let body = req.jsonObject(), let mode = body["mode"] as? Int,
                      (0...2).contains(mode),
                      let payload = DevicePreferences.lightPayload(mode: UInt8(mode)) else {
                    return .badRequest("Provide JSON {\"mode\": 0|1|2}")
                }
                guard self.hid.connected else {
                    return .badRequest("AU05 not connected")
                }
                self.writePreference(payload) { $0.lightMode == UInt8(mode) }
                return .ok(["ok": true, "mode": mode])
            case ("POST", "/hud"):
                guard let body = req.jsonObject(), let title = body["title"] as? String, !title.isEmpty else {
                    return .badRequest("Provide JSON {\"title\": \"...\"}")
                }
                let sub = body["subtitle"] as? String ?? ""
                let dur = body["duration"] as? Double ?? 1.05
                self.hud.show(title: title, subtitle: sub, duration: min(max(dur, 0.3), 5.0))
                return .ok(["ok": true])
            case ("POST", "/profile"):
                guard let body = req.jsonObject(), let id = body["id"] as? String else {
                    return .badRequest("Provide JSON {\"id\": \"auto\"|\"antigravity\"|\"codex\"|\"wechat\"|\"default\"}")
                }
                if id == "auto" || id.isEmpty {
                    self.lockedProfileID = nil
                } else if self.store.profile(byID: id) != nil {
                    self.lockedProfileID = id
                } else {
                    return .badRequest("Unknown profile id: \(id)")
                }
                self.recomputeActiveProfile(announce: true)
                return .ok(["ok": true, "activeProfile": self.activeProfile.id])
            default:
                return .notFound(req.path)
            }
        }
    }

    // MARK: - Menu & Actions

    func buildMenu() {
        guard !menuIsOpen else { return }
        let menu = NSMenu()
        menu.delegate = self

        menu.addItem(NSMenuItem(title: status, action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: hid.batteryDisplay, action: nil, keyEquivalent: ""))
        menu.addItem(.separator())

        let profileItem = NSMenuItem(title: "预设：\(activeProfile.name)\(lockedProfileID == nil ? "（自动）" : "（已锁定）")", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        let autoOpt = NSMenuItem(title: "自动按前台 App 切换", action: #selector(menuSelectProfile(_:)), keyEquivalent: "")
        autoOpt.target = self
        autoOpt.representedObject = ""
        autoOpt.state = lockedProfileID == nil ? .on : .off
        sub.addItem(autoOpt)
        sub.addItem(.separator())
        for p in store.config.profiles {
            let opt = NSMenuItem(title: p.name, action: #selector(menuSelectProfile(_:)), keyEquivalent: "")
            opt.target = self
            opt.representedObject = p.id
            opt.state = lockedProfileID == p.id ? .on : .off
            sub.addItem(opt)
        }
        profileItem.submenu = sub
        menu.addItem(profileItem)

        menu.addItem(.separator())
        let entries: [(String, Selector)] = [
            ("设置与手势…", #selector(showSettings)),
            ("将 AU05 设为系统麦克风", #selector(selectMicrophone)),
            ("刷新电量与硬件状态", #selector(refreshDevice)),
            ("重新连接", #selector(reconnect)),
            (paused ? "恢复映射" : "暂停映射", #selector(togglePause)),
            ("退出 VibeKey Flow", #selector(quit))
        ]
        for (title, sel) in entries {
            let row = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            row.target = self
            menu.addItem(row)
        }
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) { menuIsOpen = true }
    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    @objc func menuSelectProfile(_ sender: NSMenuItem) {
        let id = sender.representedObject as? String ?? ""
        lockedProfileID = id.isEmpty ? nil : id
        recomputeActiveProfile(announce: true)
    }

    @objc func selectEditingProfile(_ sender: NSPopUpButton) {
        shortcutCapture.stop()
        let idx = sender.indexOfSelectedItem
        guard store.config.profiles.indices.contains(idx) else { return }
        editingProfileID = store.config.profiles[idx].id
        refresh()
    }

    @objc func recordShortcutForSlot(_ sender: NSButton) {
        let idx = sender.tag
        guard GestureSlot.allCases.indices.contains(idx) else { return }
        let slot = GestureSlot.allCases[idx]
        shortcutCapture.start(for: sender, onCapture: { [weak self] shortcut in
            guard let self, var profile = self.store.profile(byID: self.editingProfileID) else { return }
            var existing = profile.action(for: slot)
            existing.kind = .shortcut(shortcut)
            if existing.label.isEmpty { existing.label = shortcut.displayString }
            profile.set(existing, for: slot)
            self.store.updateProfile(profile)
            if profile.id == self.activeProfile.id {
                self.activeProfile = profile
                self.applyProfileToEngine(profile, announce: false)
            }
            self.refresh()
        }, onCancel: { [weak self] in
            self?.refresh()
        })
    }

    @objc func quickAssignSlot(_ sender: NSPopUpButton) {
        let slotIdx = sender.tag
        let choice = sender.indexOfSelectedItem
        sender.selectItem(at: 0)
        guard choice > 0,
              GestureSlot.allCases.indices.contains(slotIdx),
              var profile = store.profile(byID: editingProfileID) else { return }
        let slot = GestureSlot.allCases[slotIdx]
        let newSpec: ActionSpec
        switch choice {
        case 1: newSpec = .disabled
        case 2: newSpec = ActionSpec(kind: .holdModifier(.fn), label: "语音输入")
        case 3: newSpec = ActionSpec(kind: .scroll(pixels: 56), label: "向上滚动")
        case 4: newSpec = ActionSpec(kind: .scroll(pixels: -56), label: "向下滚动")
        case 5: newSpec = ActionSpec(kind: .scrollToBottom, label: "一键回到底部")
        case 6: newSpec = ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.returnKey)), label: "确认")
        case 7: newSpec = ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.escapeKey)), label: "Esc")
        case 8: newSpec = ActionSpec(kind: .cycleApps(apps: ["com.google.antigravity", "com.openai.codex", "com.tencent.xinWeChat"]), label: "轮切 AGY → Codex → 微信")
        case 9: newSpec = ActionSpec(kind: .repeatShortcut(shortcut: KeyShortcut(keyCode: KeyCodeCatalog.deleteKey), intervalMs: 180), label: "连续退格删字")
        default: return
        }
        profile.set(newSpec, for: slot)
        store.updateProfile(profile)
        if profile.id == activeProfile.id {
            activeProfile = profile
            applyProfileToEngine(profile, announce: false)
        }
        refresh()
    }

    @objc func exportProfiles() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "vibekey-flow-profiles.json"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.exportJSON(to: url)
                hud.show(title: "预设已导出", subtitle: url.lastPathComponent)
            } catch {
                showError("导出失败：\(error.localizedDescription)")
            }
        }
    }

    @objc func importProfiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.importJSON(from: url)
                recomputeActiveProfile(announce: false)
                hud.show(title: "预设已导入", subtitle: url.lastPathComponent)
            } catch {
                showError("导入失败：\(error.localizedDescription)")
            }
        }
    }

    @objc func resetProfiles() {
        store.resetToBuiltIn()
        recomputeActiveProfile(announce: false)
        hud.show(title: "已恢复内置默认预设", subtitle: "Antigravity / Codex / 微信 / 全局默认")
    }

    @objc func chooseProfileMode(_ sender: NSPopUpButton) {
        let id = sender.selectedItem?.representedObject as? String ?? ""
        lockedProfileID = id.isEmpty ? nil : id
        recomputeActiveProfile(announce: true)
    }

    @objc func chooseNoise(_ sender: NSPopUpButton) {
        let enabled = sender.indexOfSelectedItem == 1
        guard let payload = preferences.noisePayload(enabled: enabled) else { return }
        writePreference(payload) { $0.noiseLevel == (enabled ? 1 : 0) }
    }

    @objc func chooseSleep(_ sender: NSPopUpButton) {
        let seconds = UInt32(sender.selectedTag())
        guard let payload = DevicePreferences.sleepPayload(seconds: seconds) else { return }
        writePreference(payload) { $0.sleepSeconds == seconds }
    }

    @objc func chooseLight(_ sender: NSPopUpButton) {
        let mode = UInt8(sender.selectedTag())
        guard let payload = DevicePreferences.lightPayload(mode: mode) else { return }
        writePreference(payload) { $0.lightMode == mode }
    }

    @objc func togglePercent(_ sender: NSButton) {
        UserDefaults.standard.set(sender.state != .on, forKey: "hideBatteryPercent")
        refresh()
    }

    @objc func toggleHUD(_ sender: NSButton) {
        let enabled = sender.state == .on
        UserDefaults.standard.set(enabled, forKey: "hudEnabled")
        hud.enabled = enabled
        if enabled { hud.show(title: "HUD 轻提示已开启", subtitle: "VibeKey Flow") }
    }

    @objc func toggleLocalAPI(_ sender: NSButton) {
        let enabled = sender.state == .on
        UserDefaults.standard.set(enabled, forKey: "apiEnabled")
        if enabled { _ = apiServer.start() } else { apiServer.stop() }
        refresh()
    }

    @objc func toggleLogin(_ sender: NSButton) {
        do {
            if sender.state == .on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            showError("无法更改登录启动：\(error.localizedDescription)")
        }
        refresh()
    }

    @objc func togglePause() {
        paused.toggle()
        UserDefaults.standard.set(paused, forKey: "paused")
        if paused {
            detach()
            status = "已暂停 · 恢复设备原生按键"
        } else {
            reconnect()
        }
        refresh()
    }

    @objc func reconnect() {
        detach()
        lastReconnect = Date()
        guard !paused, !sleeping else {
            status = "映射已暂停"
            refresh()
            return
        }
        guard !officialRunning else {
            status = "Ulanzi Studio 正在运行 · 已礼让控制权"
            refresh()
            return
        }
        if !hid.connected { status = "未检测到 AU05 接收器" }
        else if !AXIsProcessTrusted() { status = "请开启辅助功能权限（开启后自动建连）" }
        else { beginSession() }
        refresh()
    }

    @objc func selectMicrophone() {
        if AudioInput.selectAU05() != noErr {
            showError("未能切换系统麦克风为 AU05，请确认 2.4G 接收器已插入。")
        } else {
            hud.show(title: "系统麦克风已切为 AU05", subtitle: "48kHz USB 音频")
        }
        refresh()
    }

    @objc func requestPermissions() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func revealConfigFile() {
        try? store.save()
        NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
    }

    @objc func revealLogFile() {
        if !FileManager.default.fileExists(atPath: logURL.path) { log("log opened") }
        NSWorkspace.shared.activateFileViewerSelecting([logURL])
    }

    @objc func willSleep() {
        sleeping = true
        detach()
        pendingTimeout?.cancel()
        pendingCommand = nil
        pendingCheck = nil
        hid.stop()
    }

    @objc func didWake() {
        sleeping = false
        hid.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.reconnect()
            self?.queryPreferences()
        }
    }

    func showError(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.runModal()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    @objc func showSettings() {
        if window == nil { window = makeSettingsWindow() }
        refresh()
        queryPreferences()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func refresh() {
        let apiState = apiServer.isRunning ? "API :41905" : "API 关闭"
        statusLabel?.stringValue = "\(status) · \(hid.batteryDisplay) · 辅助功能：\(AXIsProcessTrusted() ? "已开启" : "未开启") · \(apiState)\n最近事件：\(latestEvent)"
        statusItem?.button?.title = (!showPercent || hid.shortBatteryDisplay.isEmpty) ? "" : " \(hid.shortBatteryDisplay)"
        statusItem?.button?.toolTip = "VibeKey Flow · \(activeProfile.name) · \(hid.batteryDisplay)"
        refreshSettingsControls()
        if statusItem != nil { buildMenu() }
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        shortcutCapture.stop()
        tickTimer?.invalidate()
        apiServer.stop()
        detach()
        hid.stop()
        log("stopped")
    }
}

@main
struct VibeKeyFlowMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
