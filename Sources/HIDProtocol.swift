import Foundation

// Derived from ulanzi-au05-keys (MIT License, Copyright (c) 2026 elliclee)

public enum PhysicalButton: Int, CaseIterable, Codable, Hashable {
    case voice = 0
    case confirm = 1
    case third = 2
    case dialPress = 3
    case dialRight = 4
    case dialLeft = 5

    public var displayName: String {
        switch self {
        case .voice: return "语音键"
        case .confirm: return "确认键"
        case .third: return "第三键"
        case .dialPress: return "旋钮按压"
        case .dialRight: return "旋钮右旋"
        case .dialLeft: return "旋钮左旋"
        }
    }

    public var isRotation: Bool {
        self == .dialRight || self == .dialLeft
    }
}

public struct KeyTransition: Equatable {
    public let button: PhysicalButton
    public let down: Bool

    public init(button: PhysicalButton, down: Bool) {
        self.button = button
        self.down = down
    }
}

public struct BatteryReading: Equatable {
    public let percent: Int
    public let millivolts: Int
    public let charging: Bool
    public let full: Bool

    public init(percent: Int, millivolts: Int, charging: Bool, full: Bool) {
        self.percent = percent
        self.millivolts = millivolts
        self.charging = charging
        self.full = full
    }
}

public enum BatteryProtocol {
    public static let vendorID: Int = 0xfff1
    public static let productID: Int = 0x00dd
    public static let usagePage: Int = 0xfffc

    private static let key: [UInt32] = [3399858890, 3156904557, 3394936506, 2612562890]

    public static func batteryQuery() -> [UInt8] {
        report(payload: [1, 1, 2, 1])
    }

    public static func report(payload: [UInt8]) -> [UInt8] {
        precondition(payload.count <= 56)
        let plain: [UInt8] = payload + Array(repeating: 0, count: 64 - payload.count)
        var encoded: [UInt8] = []
        encoded.reserveCapacity(64)
        for offset in stride(from: 0, to: 64, by: 8) {
            func word(_ start: Int) -> UInt32 {
                (0..<4).reduce(UInt32(0)) { $0 | UInt32(plain[start + $1]) << ($1 * 8) }
            }
            var a = word(offset)
            var b = word(offset + 4)
            var sum: UInt32 = 0
            for _ in 0..<32 {
                sum = sum &+ 0x9e3779b9
                a = a &+ (((b << 4) &+ key[0]) ^ (b &+ sum) ^ ((b >> 5) &+ key[1]))
                b = b &+ (((a << 4) &+ key[2]) ^ (a &+ sum) ^ ((a >> 5) &+ key[3]))
            }
            for w in [a, b] {
                for shift in 0..<4 {
                    encoded.append(UInt8(truncatingIfNeeded: w >> (shift * 8)))
                }
            }
        }
        return [0x55] + encoded.prefix(63)
    }

    public static func decodeBlock(_ input: [UInt8]) -> [UInt8]? {
        guard input.count == 8 else { return nil }
        func word(_ start: Int) -> UInt32 {
            (0..<4).reduce(UInt32(0)) { $0 | UInt32(input[start + $1]) << ($1 * 8) }
        }
        var a = word(0)
        var b = word(4)
        var sum: UInt32 = 0xc6ef3720
        for _ in 0..<32 {
            b = b &- (((a << 4) &+ key[2]) ^ (a &+ sum) ^ ((a >> 5) &+ key[3]))
            a = a &- (((b << 4) &+ key[0]) ^ (b &+ sum) ^ ((b >> 5) &+ key[1]))
            sum = sum &- 0x9e3779b9
        }
        return [a, b].flatMap { w in (0..<4).map { UInt8(truncatingIfNeeded: w >> ($0 * 8)) } }
    }

    public static func decodeReport(_ report: [UInt8]) -> [UInt8]? {
        guard report.count == 64, report[0] == 0x55 else { return nil }
        return stride(from: 1, to: 57, by: 8).flatMap { decodeBlock(Array(report[$0..<($0 + 8)]))! }
    }

    public static func parseBattery(_ report: [UInt8]) -> BatteryReading? {
        guard report.count == 64, report[0] == 0x55,
              let first = decodeBlock(Array(report[1...8])),
              let second = decodeBlock(Array(report[9...16])) else { return nil }
        let data = first + second
        if data[0] & 0x1f == 1, data[1] & 0x0f == 1, data[2] == 2, data[3] & 0x10 != 0 {
            let voltage = Int(data[4]) | (Int(data[5]) << 8)
            let percent = Int(data[6]) | (Int(data[7]) << 8)
            guard percent <= 100, (2000...5000).contains(voltage) else { return nil }
            return BatteryReading(percent: percent, millivolts: voltage, charging: data[10] != 0, full: data[11] & 8 != 0)
        }
        guard data[0] & 0x1f == 0x0b, data[1] == 0x7b, data[5] <= 100 else { return nil }
        let voltage = Int(data[2]) | (Int(data[3]) << 8)
        guard (2000...5000).contains(voltage) else { return nil }
        return BatteryReading(
            percent: Int(data[5]),
            millivolts: voltage,
            charging: data[4] & 8 != 0,
            full: data[4] & 16 != 0
        )
    }
}

public struct VendorKeyDecoder {
    public private(set) var active: Set<PhysicalButton> = []

    public init() {}

    public mutating func consume(_ report: [UInt8]) -> [KeyTransition] {
        guard let d = BatteryProtocol.decodeReport(report),
              d[0] == 0x8b, d[1] == 0x10,
              d[4] < 6, d[3] <= 1 else { return [] }
        let expectedCodes: [UInt8] = [0x6f, 0x70, 0x71, 0x6e, 0x72, 0x73]
        let idx = Int(d[4])
        guard d[2] == expectedCodes[idx], let button = PhysicalButton(rawValue: idx) else { return [] }
        let down = d[3] == 1
        if button.isRotation {
            return down ? [KeyTransition(button: button, down: true), KeyTransition(button: button, down: false)] : []
        }
        if down {
            guard active.insert(button).inserted else { return [] }
        } else {
            guard active.remove(button) != nil else { return [] }
        }
        return [KeyTransition(button: button, down: down)]
    }

    public mutating func reset() -> [KeyTransition] {
        let releases = active.sorted { $0.rawValue < $1.rawValue }.map { KeyTransition(button: $0, down: false) }
        active.removeAll()
        return releases
    }
}

public enum VendorSession {
    public static let heartbeat: [UInt8] = [6, 1, 0x23, 0, 1]

    public static func hooks(_ enabled: Bool) -> [UInt8] {
        [1, 11, 0x89, 4, enabled ? 1 : 0]
    }

    public static func handshake(_ nonce: UInt32) -> [UInt8] {
        [6, 2, 5, 1, UInt8(nonce & 15)] + (0..<4).map { UInt8(truncatingIfNeeded: nonce >> ($0 * 8)) }
    }

    public static func hooksAcknowledgement(_ d: [UInt8]) -> Bool? {
        guard d.count >= 5, d[0] & 31 == 1, d[1] & 15 == 11, d[2] == 0x89,
              d[3] == 0x10, d[4] <= 1 else { return nil }
        return d[4] == 1
    }

    public static func isHeartbeatReply(_ d: [UInt8]) -> Bool {
        d.count >= 3 && (d[0] & 31 == 6) && d[1] == 1 && d[2] == 0x23
    }
}

public struct DevicePreferences: Equatable {
    public var noiseLevel: UInt8?
    public var noiseLow: UInt16?
    public var noiseHigh: UInt16?
    public var sleepSeconds: UInt32?
    public var lightMode: UInt8?

    public init() {}

    public static let queries: [[UInt8]] = [
        [1, 1, 0x90, 1],
        [1, 1, 0x42, 1],
        [1, 11, 0x88, 1]
    ]

    public mutating func consume(_ report: [UInt8]) -> Bool {
        guard let d = BatteryProtocol.decodeReport(report),
              d[0] & 0x1f == 1, d[3] & 0x10 != 0, d[3] & 0x0f == 1 else { return false }
        let old = self
        switch (d[1] & 0x0f, d[2]) {
        case (1, 0x90):
            noiseLevel = d[4]
            noiseLow = UInt16(d[5]) | (UInt16(d[6]) << 8)
            noiseHigh = UInt16(d[7]) | (UInt16(d[8]) << 8)
        case (1, 0x42):
            sleepSeconds = (0..<4).reduce(UInt32(0)) { $0 | (UInt32(d[4 + $1]) << ($1 * 8)) }
        case (11, 0x88):
            lightMode = d[6]
        default:
            return false
        }
        return old != self
    }

    public func noisePayload(enabled: Bool) -> [UInt8]? {
        guard let low = noiseLow, let high = noiseHigh else { return nil }
        return [
            1, 1, 0x90, 4, enabled ? 1 : 0,
            UInt8(truncatingIfNeeded: low), UInt8(low >> 8),
            UInt8(truncatingIfNeeded: high), UInt8(high >> 8)
        ]
    }

    public static func sleepPayload(seconds: UInt32) -> [UInt8]? {
        guard [0, 3600, 7200, 10800, 14400].contains(seconds) else { return nil }
        return [1, 1, 0x42, 2] + (0..<4).map { UInt8(truncatingIfNeeded: seconds >> ($0 * 8)) }
    }

    public static func lightPayload(mode: UInt8) -> [UInt8]? {
        guard mode <= 2 else { return nil }
        return [1, 11, 0x88, 4, 1, 0, mode]
    }
}
