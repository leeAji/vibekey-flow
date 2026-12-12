import Foundation

public enum GestureSlot: String, CaseIterable, Codable, Hashable {
    case voiceHold
    case confirmClick
    case confirmDouble
    case confirmLong
    case thirdClick
    case thirdDouble
    case thirdTriple
    case thirdLong
    case dialLeft
    case dialRight
    case dialClick
    case dialDouble
    case dialTriple
    case dialLong
    case dialHoldLeft
    case dialHoldRight
    case thirdHoldLeft
    case thirdHoldRight

    public var displayName: String {
        switch self {
        case .voiceHold: return "语音键 · 按住"
        case .confirmClick: return "确认键 · 单击"
        case .confirmDouble: return "确认键 · 双击"
        case .confirmLong: return "确认键 · 长按"
        case .thirdClick: return "第三键 · 单击"
        case .thirdDouble: return "第三键 · 双击"
        case .thirdTriple: return "第三键 · 三击"
        case .thirdLong: return "第三键 · 长按"
        case .dialLeft: return "旋钮 · 左旋（逆时针）"
        case .dialRight: return "旋钮 · 右旋（顺时针）"
        case .dialClick: return "旋钮 · 单击"
        case .dialDouble: return "旋钮 · 双击"
        case .dialTriple: return "旋钮 · 三击"
        case .dialLong: return "旋钮 · 长按"
        case .dialHoldLeft: return "按住旋钮 + 左旋"
        case .dialHoldRight: return "按住旋钮 + 右旋"
        case .thirdHoldLeft: return "按住第三键 + 左旋"
        case .thirdHoldRight: return "按住第三键 + 右旋"
        }
    }

    public var isHoldSlot: Bool {
        self == .voiceHold
    }

    public var isRotationSlot: Bool {
        switch self {
        case .dialLeft, .dialRight, .dialHoldLeft, .dialHoldRight, .thirdHoldLeft, .thirdHoldRight:
            return true
        default:
            return false
        }
    }
}

public enum ModifierKey: String, CaseIterable, Codable, Hashable {
    case fn
    case option
    case control
    case shift
    case command

    public var displayName: String {
        switch self {
        case .fn: return "Fn（按住）"
        case .option: return "⌥ Option（按住）"
        case .control: return "⌃ Control（按住）"
        case .shift: return "⇧ Shift（按住）"
        case .command: return "⌘ Command（按住）"
        }
    }

    public var virtualKeyCode: UInt16 {
        switch self {
        case .fn: return 63
        case .option: return 58
        case .control: return 59
        case .shift: return 56
        case .command: return 55
        }
    }
}

public struct KeyModifiers: OptionSet, Codable, Hashable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let control = KeyModifiers(rawValue: 1 << 0)
    public static let option  = KeyModifiers(rawValue: 1 << 1)
    public static let shift   = KeyModifiers(rawValue: 1 << 2)
    public static let command = KeyModifiers(rawValue: 1 << 3)

    public var symbols: String {
        var out = ""
        if contains(.control) { out += "⌃" }
        if contains(.option)  { out += "⌥" }
        if contains(.shift)   { out += "⇧" }
        if contains(.command) { out += "⌘" }
        return out
    }
}

public struct KeyShortcut: Codable, Hashable {
    public var keyCode: UInt16
    public var modifiers: KeyModifiers

    public init(keyCode: UInt16, modifiers: KeyModifiers = []) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var displayString: String {
        modifiers.symbols + KeyCodeCatalog.name(for: keyCode)
    }
}

public enum ActionKind: Codable, Hashable {
    case none
    case holdModifier(ModifierKey)
    case shortcut(KeyShortcut)
    case repeatShortcut(shortcut: KeyShortcut, intervalMs: Int)
    case scroll(pixels: Int32)
    case scrollToBottom
    case toggleApps(primary: String, secondary: String)
    case cycleApps(apps: [String])
    case invokeMenu(path: [String])

    private enum CodingKeys: String, CodingKey {
        case type, modifier, shortcut, intervalMs, pixels, primary, secondary, apps, path
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "none":
            self = .none
        case "holdModifier":
            self = .holdModifier(try c.decode(ModifierKey.self, forKey: .modifier))
        case "shortcut":
            self = .shortcut(try c.decode(KeyShortcut.self, forKey: .shortcut))
        case "repeatShortcut":
            let s = try c.decode(KeyShortcut.self, forKey: .shortcut)
            let interval = (try? c.decode(Int.self, forKey: .intervalMs)) ?? 180
            self = .repeatShortcut(shortcut: s, intervalMs: max(30, interval))
        case "scroll":
            self = .scroll(pixels: try c.decode(Int32.self, forKey: .pixels))
        case "scrollToBottom":
            self = .scrollToBottom
        case "toggleApps":
            let p = try c.decode(String.self, forKey: .primary)
            let s = try c.decode(String.self, forKey: .secondary)
            self = .toggleApps(primary: p, secondary: s)
        case "cycleApps":
            let apps = try c.decode([String].self, forKey: .apps)
            self = .cycleApps(apps: apps)
        case "invokeMenu":
            let path = try c.decode([String].self, forKey: .path)
            self = .invokeMenu(path: path)
        default:
            self = .none
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .none:
            try c.encode("none", forKey: .type)
        case .holdModifier(let m):
            try c.encode("holdModifier", forKey: .type)
            try c.encode(m, forKey: .modifier)
        case .shortcut(let s):
            try c.encode("shortcut", forKey: .type)
            try c.encode(s, forKey: .shortcut)
        case .repeatShortcut(let s, let interval):
            try c.encode("repeatShortcut", forKey: .type)
            try c.encode(s, forKey: .shortcut)
            try c.encode(interval, forKey: .intervalMs)
        case .scroll(let px):
            try c.encode("scroll", forKey: .type)
            try c.encode(px, forKey: .pixels)
        case .scrollToBottom:
            try c.encode("scrollToBottom", forKey: .type)
        case .toggleApps(let p, let s):
            try c.encode("toggleApps", forKey: .type)
            try c.encode(p, forKey: .primary)
            try c.encode(s, forKey: .secondary)
        case .cycleApps(let apps):
            try c.encode("cycleApps", forKey: .type)
            try c.encode(apps, forKey: .apps)
        case .invokeMenu(let path):
            try c.encode("invokeMenu", forKey: .type)
            try c.encode(path, forKey: .path)
        }
    }

    public var isNone: Bool {
        if case .none = self { return true }
        return false
    }

    public var displayString: String {
        switch self {
        case .none: return "未绑定"
        case .holdModifier(let m): return m.displayName
        case .shortcut(let s): return s.displayString
        case .repeatShortcut(let s, let ms): return "连发 \(s.displayString) (\(ms)ms)"
        case .scroll(let px): return px > 0 ? "平滑上滚 (+\(px)px)" : "平滑下滚 (\(px)px)"
        case .scrollToBottom: return "一键回到底部"
        case .toggleApps(let p, let s):
            let pName = p.split(separator: ".").last.map(String.init) ?? p
            let sName = s.split(separator: ".").last.map(String.init) ?? s
            return "切应用 \(pName) ⇄ \(sName)"
        case .cycleApps(let apps):
            let names = apps.map { Self.friendlyAppName(for: $0) }
            return "轮切 " + names.joined(separator: " → ")
        case .invokeMenu(let path):
            return "菜单 " + path.joined(separator: " › ")
        }
    }

    private static func friendlyAppName(for bundleID: String) -> String {
        switch bundleID.lowercased() {
        case "com.google.antigravity": return "AGY"
        case "com.openai.codex": return "Codex"
        case "com.tencent.xinwechat": return "微信"
        default: return bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        }
    }
}

public struct ActionSpec: Codable, Hashable {
    public var kind: ActionKind
    public var label: String
    public var showHUD: Bool
    public var throttleMs: Int

    public init(kind: ActionKind, label: String = "", showHUD: Bool = false, throttleMs: Int = 0) {
        self.kind = kind
        self.label = label
        self.showHUD = showHUD
        self.throttleMs = throttleMs
    }

    public static let disabled = ActionSpec(kind: .none)

    public var isEnabled: Bool { !kind.isNone }

    public var summary: String {
        if label.isEmpty { return kind.displayString }
        return "\(label) (\(kind.displayString))"
    }
}

public enum KeyCodeCatalog {
    public static let returnKey: UInt16 = 36
    public static let tabKey: UInt16 = 48
    public static let spaceKey: UInt16 = 49
    public static let deleteKey: UInt16 = 51
    public static let escapeKey: UInt16 = 53
    public static let leftArrow: UInt16 = 123
    public static let rightArrow: UInt16 = 124
    public static let downArrow: UInt16 = 125
    public static let upArrow: UInt16 = 126
    public static let pageUp: UInt16 = 116
    public static let pageDown: UInt16 = 121
    public static let home: UInt16 = 115
    public static let end: UInt16 = 119
    public static let leftBracket: UInt16 = 33
    public static let rightBracket: UInt16 = 30
    public static let comma: UInt16 = 43
    public static let period: UInt16 = 47
    public static let keyA: UInt16 = 0
    public static let keyC: UInt16 = 8
    public static let keyE: UInt16 = 14
    public static let keyF: UInt16 = 3
    public static let keyM: UInt16 = 46
    public static let keyN: UInt16 = 45
    public static let keyP: UInt16 = 35
    public static let keyW: UInt16 = 13
    public static let keyX: UInt16 = 7

    private static let map: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`", 51: "⌫", 53: "⎋",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
        105: "F13", 106: "F16", 107: "F14", 109: "F10", 111: "F12", 113: "F15",
        115: "Home", 116: "PageUp", 117: "⌦", 118: "F4", 119: "End", 120: "F2",
        121: "PageDown", 122: "F1", 123: "←", 124: "→", 125: "↓", 126: "↑"
    ]

    public static func name(for keyCode: UInt16) -> String {
        map[keyCode] ?? "Key(\(keyCode))"
    }
}
