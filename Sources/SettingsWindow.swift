import AppKit
import ServiceManagement

final class ShortcutCapturePanel {
    private var monitor: Any?
    private weak var activeButton: NSButton?
    private var previousTitle: String = ""

    func start(for button: NSButton, onCapture: @escaping (KeyShortcut) -> Void, onCancel: @escaping () -> Void) {
        stop()
        activeButton = button
        previousTitle = button.title
        button.title = "按下组合键…"
        button.contentTintColor = .controlAccentColor

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let mods = self.extractModifiers(from: event.modifierFlags)
            if event.keyCode == KeyCodeCatalog.escapeKey && mods.isEmpty {
                self.stop()
                onCancel()
                return nil
            }
            let shortcut = KeyShortcut(keyCode: event.keyCode, modifiers: mods)
            self.stop()
            onCapture(shortcut)
            return nil
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if let btn = activeButton {
            btn.contentTintColor = nil
            if btn.title == "按下组合键…" {
                btn.title = previousTitle
            }
            activeButton = nil
        }
    }

    private func extractModifiers(from flags: NSEvent.ModifierFlags) -> KeyModifiers {
        var mods: KeyModifiers = []
        if flags.contains(.control) { mods.insert(.control) }
        if flags.contains(.option)  { mods.insert(.option) }
        if flags.contains(.shift)   { mods.insert(.shift) }
        if flags.contains(.command) { mods.insert(.command) }
        return mods
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

extension App {
    func makeSettingsWindow() -> NSWindow {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        w.title = "VibeKey Flow · 设置"
        w.isReleasedWhenClosed = false
        w.center()

        func makeText(_ value: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
            let t = NSTextField(wrappingLabelWithString: value)
            t.font = .systemFont(ofSize: size, weight: weight)
            t.textColor = color
            return t
        }

        func makeButtonRow(_ entries: [(String, Selector)]) -> NSStackView {
            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 8
            for (name, action) in entries {
                row.addArrangedSubview(NSButton(title: name, target: self, action: action))
            }
            return row
        }

        func makePopup(_ titles: [String], action: Selector, width: CGFloat = 210) -> NSPopUpButton {
            let p = NSPopUpButton()
            p.addItems(withTitles: titles)
            p.target = self
            p.action = action
            p.widthAnchor.constraint(equalToConstant: width).isActive = true
            return p
        }

        let root = w.contentView!
        let headerTitle = makeText("VibeKey Flow", size: 22, weight: .semibold)
        let headerSub = makeText("", size: 12, color: .secondaryLabelColor)
        self.statusLabel = headerSub

        let tabs = NSTabView()
        func addPage(_ name: String, content: NSView) {
            let item = NSTabViewItem(identifier: name)
            item.label = name
            let container = NSView()
            content.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 18),
                content.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
                content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18),
                content.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14)
            ])
            item.view = container
            tabs.addTabViewItem(item)
        }

        // MARK: Tab 1 · 预设与手势
        let gesturePage = NSStackView()
        gesturePage.orientation = .vertical
        gesturePage.alignment = .leading
        gesturePage.spacing = 12

        let profileBar = NSStackView()
        profileBar.orientation = .horizontal
        profileBar.alignment = .centerY
        profileBar.spacing = 10

        let profileSelector = NSPopUpButton()
        profileSelector.target = self
        profileSelector.action = #selector(selectEditingProfile(_:))
        profileSelector.widthAnchor.constraint(equalToConstant: 180).isActive = true
        self.editingProfilePopup = profileSelector

        let profileMeta = makeText("", size: 11.5, color: .secondaryLabelColor)
        self.editingProfileMetaLabel = profileMeta

        profileBar.addArrangedSubview(makeText("编辑预设：", size: 13, weight: .medium))
        profileBar.addArrangedSubview(profileSelector)
        profileBar.addArrangedSubview(profileMeta)

        let ioBar = makeButtonRow([
            ("导出 JSON…", #selector(exportProfiles)),
            ("导入 JSON…", #selector(importProfiles)),
            ("恢复内置默认", #selector(resetProfiles))
        ])

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.drawsBackground = true
        scroll.backgroundColor = NSColor.controlBackgroundColor

        let docView = FlippedView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        let rowsStack = NSStackView()
        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 8
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(rowsStack)

        self.gestureValueLabels.removeAll()
        self.gestureRecordButtons.removeAll()
        self.gestureQuickPopups.removeAll()

        for (index, slot) in GestureSlot.allCases.enumerated() {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 10

            let nameLbl = makeText(slot.displayName, size: 12.5, weight: .medium)
            nameLbl.widthAnchor.constraint(equalToConstant: 165).isActive = true

            let valueLbl = makeText("—", size: 12.5, color: .secondaryLabelColor)
            valueLbl.widthAnchor.constraint(equalToConstant: 215).isActive = true
            self.gestureValueLabels[slot] = valueLbl

            let recordBtn = NSButton(title: "录快捷键", target: self, action: #selector(recordShortcutForSlot(_:)))
            recordBtn.tag = index
            recordBtn.controlSize = .small
            recordBtn.widthAnchor.constraint(equalToConstant: 82).isActive = true
            self.gestureRecordButtons[slot] = recordBtn

            let quick = NSPopUpButton()
            quick.controlSize = .small
            quick.addItems(withTitles: ["快速设定…", "未绑定", "Fn 按住", "平滑上滚 (+56px)", "平滑下滚 (-56px)", "一键回到底部", "Enter ↩", "Esc ⎋", "轮切 AGY→Codex→微信", "连续退格删字 ⌫"])
            quick.tag = index
            quick.target = self
            quick.action = #selector(quickAssignSlot(_:))
            quick.widthAnchor.constraint(equalToConstant: 132).isActive = true
            self.gestureQuickPopups[slot] = quick

            row.addArrangedSubview(nameLbl)
            row.addArrangedSubview(valueLbl)
            row.addArrangedSubview(recordBtn)
            row.addArrangedSubview(quick)
            rowsStack.addArrangedSubview(row)
        }

        NSLayoutConstraint.activate([
            rowsStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor, constant: 12),
            rowsStack.topAnchor.constraint(equalTo: docView.topAnchor, constant: 10),
            rowsStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor, constant: -12),
            rowsStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor, constant: -10),
        ])

        scroll.documentView = docView
        scroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            docView.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 255)
        ])

        let hint = makeText("提示：确认键不绑双击时 0ms 瞬发；按住旋钮或第三键并旋转时，松手自动抑制单击/长按防误触。", size: 11.5, color: .secondaryLabelColor)
        gesturePage.addArrangedSubview(profileBar)
        gesturePage.addArrangedSubview(ioBar)
        gesturePage.addArrangedSubview(scroll)
        gesturePage.addArrangedSubview(hint)
        scroll.widthAnchor.constraint(equalTo: gesturePage.widthAnchor).isActive = true
        addPage("预设与手势", content: gesturePage)

        // MARK: Tab 2 · 麦克风与设备
        let devicePage = NSStackView()
        devicePage.orientation = .vertical
        devicePage.alignment = .leading
        devicePage.spacing = 14

        noisePopup = makePopup(["关闭", "开启（推荐近场降噪）"], action: #selector(chooseNoise(_:)), width: 240)
        lightPopup = makePopup(["全灭 / 省电模式", "全亮模式", "工作模式"], action: #selector(chooseLight(_:)), width: 240)
        for (i, item) in lightPopup!.itemArray.enumerated() { item.tag = i }

        sleepPopup = makePopup(["1 小时", "2 小时", "3 小时", "4 小时", "不自动关机（防首按唤醒吞键）"], action: #selector(chooseSleep(_:)), width: 240)
        for (item, sec) in zip(sleepPopup!.itemArray, [3600, 7200, 10800, 14400, 0]) { item.tag = sec }

        let devGrid = NSGridView(views: [
            [makeText("硬件降噪"), noisePopup!],
            [makeText("状态灯光"), lightPopup!],
            [makeText("休眠后关机"), sleepPopup!]
        ])
        devGrid.rowSpacing = 14
        devGrid.columnSpacing = 14
        devGrid.column(at: 0).xPlacement = .trailing

        let prefLbl = makeText("", size: 12, color: .secondaryLabelColor)
        self.preferenceLabel = prefLbl

        devicePage.addArrangedSubview(devGrid)
        devicePage.addArrangedSubview(prefLbl)
        devicePage.addArrangedSubview(makeButtonRow([
            ("将 AU05 设为系统麦克风", #selector(selectMicrophone)),
            ("刷新硬件状态", #selector(refreshDevice))
        ]))
        addPage("麦克风与设备", content: devicePage)

        // MARK: Tab 3 · 通用与联动
        let generalPage = NSStackView()
        generalPage.orientation = .vertical
        generalPage.alignment = .leading
        generalPage.spacing = 12

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        generalPage.addArrangedSubview(makeText("VibeKey Flow v\(version) · 纯原生 macOS 轻量控制台", size: 12.5, weight: .medium))

        loginCheck = NSButton(checkboxWithTitle: "登录 Mac 时自动启动", target: self, action: #selector(toggleLogin(_:)))
        percentCheck = NSButton(checkboxWithTitle: "菜单栏显示电量百分比", target: self, action: #selector(togglePercent(_:)))
        hudCheck = NSButton(checkboxWithTitle: "切预设与关键手势时显示底部轻提示（HUD）", target: self, action: #selector(toggleHUD(_:)))
        apiCheck = NSButton(checkboxWithTitle: "启用本地联动 API（http://127.0.0.1:41905，供 AI 工具控灯/状态查询）", target: self, action: #selector(toggleLocalAPI(_:)))

        let modeRow = NSStackView()
        modeRow.orientation = .horizontal
        modeRow.alignment = .centerY
        modeRow.spacing = 10
        let lockPopup = NSPopUpButton()
        lockPopup.target = self
        lockPopup.action = #selector(chooseProfileMode(_:))
        lockPopup.widthAnchor.constraint(equalToConstant: 240).isActive = true
        self.profileLockPopup = lockPopup
        modeRow.addArrangedSubview(makeText("预设路由模式："))
        modeRow.addArrangedSubview(lockPopup)

        generalPage.addArrangedSubview(loginCheck!)
        generalPage.addArrangedSubview(percentCheck!)
        generalPage.addArrangedSubview(hudCheck!)
        generalPage.addArrangedSubview(apiCheck!)
        generalPage.addArrangedSubview(modeRow)
        generalPage.addArrangedSubview(makeButtonRow([
            ("打开辅助功能权限", #selector(requestPermissions)),
            ("在 Finder 显示配置文件", #selector(revealConfigFile)),
            ("查看运行日志", #selector(revealLogFile))
        ]))
        generalPage.addArrangedSubview(makeText("隐私说明：零遥测、不录音、不联网；所有 HID 通信与配置均在本地完成。", size: 11.5, color: .secondaryLabelColor))
        addPage("通用与联动", content: generalPage)

        let footer = makeButtonRow([
            ("打开辅助功能", #selector(requestPermissions)),
            ("重新连接", #selector(reconnect)),
            ("暂停 / 恢复", #selector(togglePause)),
            ("退出", #selector(quit))
        ])

        for view in [headerTitle, headerSub, tabs, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }

        NSLayoutConstraint.activate([
            headerTitle.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),
            headerTitle.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            headerSub.leadingAnchor.constraint(equalTo: headerTitle.leadingAnchor),
            headerSub.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),
            headerSub.topAnchor.constraint(equalTo: headerTitle.bottomAnchor, constant: 6),
            tabs.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            tabs.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            tabs.topAnchor.constraint(equalTo: headerSub.bottomAnchor, constant: 12),
            tabs.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -14),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16)
        ])

        return w
    }

    func refreshSettingsControls() {
        // Profile selector
        if let popup = editingProfilePopup {
            let profiles = store.config.profiles
            if popup.numberOfItems != profiles.count {
                popup.removeAllItems()
                popup.addItems(withTitles: profiles.map(\.name))
            }
            if let idx = profiles.firstIndex(where: { $0.id == editingProfileID }) {
                popup.selectItem(at: idx)
            } else if !profiles.isEmpty {
                editingProfileID = profiles[0].id
                popup.selectItem(at: 0)
            }
        }

        if let profile = store.profile(byID: editingProfileID) {
            let bundleDesc = profile.isDefault
                ? "兜底默认（未命中专属预设的所有 App）"
                : "匹配应用：" + profile.bundleIdentifiers.joined(separator: ", ")
            editingProfileMetaLabel?.stringValue = bundleDesc
            for slot in GestureSlot.allCases {
                let spec = profile.action(for: slot)
                gestureValueLabels[slot]?.stringValue = spec.summary
            }
        }

        // Profile lock mode selector
        if let lockPopup = profileLockPopup {
            lockPopup.removeAllItems()
            lockPopup.addItem(withTitle: "自动按前台 App 切换（推荐）")
            lockPopup.itemArray.last?.representedObject = ""
            for p in store.config.profiles {
                lockPopup.addItem(withTitle: "锁定预设：\(p.name)")
                lockPopup.itemArray.last?.representedObject = p.id
            }
            let target = lockedProfileID ?? ""
            if let idx = lockPopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == target }) {
                lockPopup.selectItem(at: idx)
            }
        }

        // Device preferences
        let fresh = hid.connected && preferenceUpdated.map { Date().timeIntervalSince($0) < 180 } == true
        let editable = fresh && pendingCommand == nil && !officialRunning
        noisePopup?.isEnabled = editable && preferences.noiseLevel.map { $0 <= 1 } == true
        if let value = preferences.noiseLevel, value <= 1 { noisePopup?.selectItem(at: Int(value)) } else { noisePopup?.select(nil) }

        lightPopup?.isEnabled = editable && preferences.lightMode.map { $0 <= 2 } == true
        if let value = preferences.lightMode { lightPopup?.selectItem(withTag: Int(value)) } else { lightPopup?.select(nil) }

        sleepPopup?.isEnabled = editable && preferences.sleepSeconds != nil
        if let value = preferences.sleepSeconds { sleepPopup?.selectItem(withTag: Int(value)) } else { sleepPopup?.select(nil) }

        preferenceLabel?.stringValue = "\(fresh ? preferenceStatus : "等待硬件参数同步") · \(AudioInput.statusSummary)"

        // General checkboxes
        loginCheck?.state = SMAppService.mainApp.status == .enabled ? .on : .off
        loginCheck?.title = SMAppService.mainApp.status == .requiresApproval ? "登录启动待系统批准" : "登录 Mac 时自动启动"
        percentCheck?.state = showPercent ? .on : .off
        hudCheck?.state = hudEnabled ? .on : .off
        apiCheck?.state = apiEnabled ? .on : .off
    }
}
