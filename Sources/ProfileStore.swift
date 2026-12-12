import Foundation

public struct AppProfile: Codable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var bundleIdentifiers: [String]
    public var isDefault: Bool
    public var bindings: [String: ActionSpec]

    public init(
        id: String,
        name: String,
        bundleIdentifiers: [String],
        isDefault: Bool = false,
        bindings: [GestureSlot: ActionSpec]
    ) {
        self.id = id
        self.name = name
        self.bundleIdentifiers = bundleIdentifiers
        self.isDefault = isDefault
        var raw: [String: ActionSpec] = [:]
        for (k, v) in bindings { raw[k.rawValue] = v }
        self.bindings = raw
    }

    public func typedBindings() -> [GestureSlot: ActionSpec] {
        var result: [GestureSlot: ActionSpec] = [:]
        for slot in GestureSlot.allCases {
            result[slot] = bindings[slot.rawValue] ?? .disabled
        }
        return result
    }

    public mutating func set(_ action: ActionSpec, for slot: GestureSlot) {
        bindings[slot.rawValue] = action
    }

    public func action(for slot: GestureSlot) -> ActionSpec {
        bindings[slot.rawValue] ?? .disabled
    }
}

public struct ProfileConfigFile: Codable, Equatable {
    public static let currentSchemaVersion = 9

    public var schemaVersion: Int
    public var timings: GestureTimings
    public var profiles: [AppProfile]

    public init(schemaVersion: Int = ProfileConfigFile.currentSchemaVersion, timings: GestureTimings = GestureTimings(), profiles: [AppProfile]) {
        self.schemaVersion = schemaVersion
        self.timings = timings
        self.profiles = profiles
    }
}

public final class ProfileStore {
    public static let defaultConfigURL: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/VibeKeyFlow/profiles.json")
    }()

    public var config: ProfileConfigFile
    public let fileURL: URL

    public init(fileURL: URL = ProfileStore.defaultConfigURL) {
        self.fileURL = fileURL
        if let loaded = ProfileStore.load(from: fileURL),
           !loaded.profiles.isEmpty,
           loaded.schemaVersion >= ProfileConfigFile.currentSchemaVersion {
            self.config = loaded
        } else {
            self.config = ProfileConfigFile(profiles: ProfileStore.builtInProfiles())
            try? save()
        }
    }

    public static func builtInProfiles() -> [AppProfile] {
        let ctrlAlt: KeyModifiers = [.control, .option]
        let cmdAlt: KeyModifiers = [.command, .option]
        let cycleCoreApps = ActionSpec(
            kind: .cycleApps(apps: ["com.google.antigravity", "com.openai.codex", "com.tencent.xinWeChat"]),
            label: "轮切 AGY → Codex → 微信"
        )
        let repeatDelete = ActionSpec(
            kind: .repeatShortcut(shortcut: KeyShortcut(keyCode: KeyCodeCatalog.deleteKey), intervalMs: 180),
            label: "连续退格删字"
        )

        let antigravity = AppProfile(
            id: "antigravity",
            name: "Antigravity",
            bundleIdentifiers: ["com.google.antigravity"],
            isDefault: false,
            bindings: [
                .voiceHold: ActionSpec(kind: .holdModifier(.fn), label: "语音输入"),
                .confirmClick: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.returnKey, modifiers: ctrlAlt)), label: "智能确认"),
                .confirmDouble: .disabled,
                .confirmLong: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.rightArrow, modifiers: ctrlAlt)), label: "回底/选项目"),
                .thirdClick: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.escapeKey)), label: "返回/关浮层"),
                .thirdDouble: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.rightBracket, modifiers: ctrlAlt)), label: "思考升档 ↑"),
                .thirdTriple: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.leftBracket, modifiers: ctrlAlt)), label: "思考降档 ↓"),
                .thirdLong: repeatDelete,
                .dialLeft: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.comma, modifiers: ctrlAlt)), label: "向上滚屏/选上项"),
                .dialRight: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.period, modifiers: ctrlAlt)), label: "向下滚屏/选下项"),
                .dialClick: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.keyM, modifiers: ctrlAlt)), label: "模型/思考面板"),
                .dialDouble: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.keyN, modifiers: ctrlAlt)), label: "新对话/选项目"),
                .dialTriple: cycleCoreApps,
                .dialLong: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.keyP, modifiers: ctrlAlt)), label: "急停/选项目"),
                .dialHoldLeft: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.upArrow, modifiers: ctrlAlt)), label: "上一对话/思考↓", throttleMs: 180),
                .dialHoldRight: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.downArrow, modifiers: ctrlAlt)), label: "下一对话/思考↑", throttleMs: 180),
                .thirdHoldLeft: .disabled,
                .thirdHoldRight: .disabled,
            ]
        )

        let codex = AppProfile(
            id: "codex",
            name: "Codex (ChatGPT)",
            bundleIdentifiers: ["com.openai.codex"],
            isDefault: false,
            bindings: [
                .voiceHold: ActionSpec(kind: .holdModifier(.fn), label: "语音输入"),
                .confirmClick: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.returnKey)), label: "发送消息"),
                .confirmDouble: .disabled,
                .confirmLong: ActionSpec(kind: .scrollToBottom, label: "一键回到底部"),
                .thirdClick: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.escapeKey)), label: "返回/关浮层"),
                .thirdDouble: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.rightBracket, modifiers: ctrlAlt)), label: "思考升档 ↑"),
                .thirdTriple: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.leftBracket, modifiers: ctrlAlt)), label: "思考降档 ↓"),
                .thirdLong: repeatDelete,
                .dialLeft: ActionSpec(kind: .scroll(pixels: 64), label: "向上滚屏"),
                .dialRight: ActionSpec(kind: .scroll(pixels: -64), label: "向下滚屏"),
                .dialClick: .disabled,
                .dialDouble: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.keyN, modifiers: [.command])), label: "新建对话"),
                .dialTriple: cycleCoreApps,
                .dialLong: .disabled,
                .dialHoldLeft: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.leftBracket, modifiers: cmdAlt)), label: "上一对话", throttleMs: 200),
                .dialHoldRight: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.rightBracket, modifiers: cmdAlt)), label: "下一对话", throttleMs: 200),
                .thirdHoldLeft: .disabled,
                .thirdHoldRight: .disabled,
            ]
        )

        let wechat = AppProfile(
            id: "wechat",
            name: "微信",
            bundleIdentifiers: ["com.tencent.xinWeChat"],
            isDefault: false,
            bindings: [
                .voiceHold: ActionSpec(kind: .holdModifier(.fn), label: "语音输入"),
                .confirmClick: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.returnKey)), label: "发送消息"),
                .confirmDouble: .disabled,
                .confirmLong: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.returnKey, modifiers: [.shift])), label: "换行"),
                .thirdClick: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.escapeKey)), label: "取消/关闭"),
                .thirdDouble: cycleCoreApps,
                .thirdTriple: .disabled,
                .thirdLong: repeatDelete,
                .dialLeft: ActionSpec(kind: .scroll(pixels: 64), label: "上翻聊天"),
                .dialRight: ActionSpec(kind: .scroll(pixels: -64), label: "下翻聊天"),
                .dialClick: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.keyF, modifiers: [.command])), label: "搜索聊天", showHUD: true),
                .dialDouble: ActionSpec(kind: .invokeMenu(path: ["显示", "显示下一个未读会话"]), label: "下一未读会话", showHUD: true),
                .dialTriple: cycleCoreApps,
                .dialLong: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.keyW, modifiers: [.command])), label: "关闭窗口", showHUD: true),
                .dialHoldLeft: ActionSpec(kind: .invokeMenu(path: ["显示", "显示上一个会话"]), label: "上一微信会话", showHUD: true, throttleMs: 220),
                .dialHoldRight: ActionSpec(kind: .invokeMenu(path: ["显示", "显示下一个会话"]), label: "下一微信会话", showHUD: true, throttleMs: 220),
                .thirdHoldLeft: .disabled,
                .thirdHoldRight: .disabled,
            ]
        )

        let fallback = AppProfile(
            id: "default",
            name: "全局默认",
            bundleIdentifiers: [],
            isDefault: true,
            bindings: [
                .voiceHold: ActionSpec(kind: .holdModifier(.fn), label: "语音输入"),
                .confirmClick: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.returnKey)), label: "确认"),
                .confirmDouble: .disabled,
                .confirmLong: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.returnKey, modifiers: [.shift])), label: "换行"),
                .thirdClick: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.escapeKey)), label: "Esc"),
                .thirdDouble: cycleCoreApps,
                .thirdTriple: .disabled,
                .thirdLong: repeatDelete,
                .dialLeft: ActionSpec(kind: .scroll(pixels: 52), label: "向上滚动"),
                .dialRight: ActionSpec(kind: .scroll(pixels: -52), label: "向下滚动"),
                .dialClick: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.spaceKey)), label: "空格"),
                .dialDouble: .disabled,
                .dialTriple: cycleCoreApps,
                .dialLong: .disabled,
                .dialHoldLeft: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.upArrow)), label: "上方向", throttleMs: 100),
                .dialHoldRight: ActionSpec(kind: .shortcut(KeyShortcut(keyCode: KeyCodeCatalog.downArrow)), label: "下方向", throttleMs: 100),
                .thirdHoldLeft: .disabled,
                .thirdHoldRight: .disabled,
            ]
        )

        return [antigravity, codex, wechat, fallback]
    }

    public func resolveProfile(forBundleID bundleID: String?, lockedProfileID: String? = nil) -> AppProfile {
        if let locked = lockedProfileID,
           let matched = config.profiles.first(where: { $0.id == locked }) {
            return matched
        }
        if let bid = bundleID, !bid.isEmpty {
            let lower = bid.lowercased()
            if let matched = config.profiles.first(where: { profile in
                profile.bundleIdentifiers.contains { $0.lowercased() == lower }
            }) {
                return matched
            }
        }
        return config.profiles.first(where: \.isDefault) ?? config.profiles[0]
    }

    public func profile(byID id: String) -> AppProfile? {
        config.profiles.first { $0.id == id }
    }

    public func updateProfile(_ profile: AppProfile) {
        if let idx = config.profiles.firstIndex(where: { $0.id == profile.id }) {
            config.profiles[idx] = profile
        } else {
            config.profiles.append(profile)
        }
        try? save()
    }

    public func resetToBuiltIn() {
        config = ProfileConfigFile(profiles: ProfileStore.builtInProfiles())
        try? save()
    }

    public func save() throws {
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: fileURL, options: .atomic)
    }

    public func exportJSON(to destination: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: destination, options: .atomic)
    }

    public func importJSON(from source: URL) throws {
        let data = try Data(contentsOf: source)
        let decoded = try JSONDecoder().decode(ProfileConfigFile.self, from: data)
        guard !decoded.profiles.isEmpty else {
            throw NSError(domain: "VibeKeyFlow", code: 1, userInfo: [NSLocalizedDescriptionKey: "配置文件中没有有效预设"])
        }
        config = decoded
        try save()
    }

    public static func load(from url: URL) -> ProfileConfigFile? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ProfileConfigFile.self, from: data)
    }
}
