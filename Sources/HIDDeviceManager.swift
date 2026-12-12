import Foundation
import IOKit.hid

final class HIDDeviceManager {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private var pollTimer: Timer?

    private(set) var reading: BatteryReading?
    private(set) var updated: Date?
    private(set) var connected = false
    private(set) var running = false

    var onChange: (() -> Void)?
    var onRawReport: (([UInt8]) -> Void)?

    var batteryDisplay: String {
        guard connected else { return "电量：设备未连接" }
        guard let r = reading, let date = updated else { return "电量：等待设备上报" }
        guard Date().timeIntervalSince(date) <= 180 else { return "电量：\(r.percent)%（等待刷新）" }
        return "电量：\(r.percent)%" + (r.full ? " · 已充满" : r.charging ? " · 充电中" : "")
    }

    var shortBatteryDisplay: String {
        guard connected, let r = reading, let date = updated, Date().timeIntervalSince(date) <= 180 else { return "" }
        return "\(r.percent)%" + (r.charging ? " ⚡︎" : "")
    }

    func start() {
        guard !running else { return }
        running = true
        let match: [String: Any] = [
            kIOHIDVendorIDKey: BatteryProtocol.vendorID,
            kIOHIDProductIDKey: BatteryProtocol.productID,
            kIOHIDPrimaryUsagePageKey: BatteryProtocol.usagePage
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { c, result, _, _ in
            guard let c else { return }
            let mgr = Unmanaged<HIDDeviceManager>.fromOpaque(c).takeUnretainedValue()
            mgr.connected = (result == kIOReturnSuccess)
            mgr.onChange?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak mgr] in
                mgr?.queryBattery()
            }
        }, context)

        IOHIDManagerRegisterDeviceRemovalCallback(manager, { c, _, _, _ in
            guard let c else { return }
            let mgr = Unmanaged<HIDDeviceManager>.fromOpaque(c).takeUnretainedValue()
            mgr.connected = false
            mgr.reading = nil
            mgr.updated = nil
            mgr.onChange?()
        }, context)

        IOHIDManagerRegisterInputReportCallback(manager, { c, result, _, _, _, buffer, count in
            guard result == kIOReturnSuccess, let c else { return }
            let mgr = Unmanaged<HIDDeviceManager>.fromOpaque(c).takeUnretainedValue()
            let bytes = Array(UnsafeBufferPointer(start: buffer, count: count))
            mgr.onRawReport?(bytes)
            if let value = BatteryProtocol.parseBattery(bytes) {
                mgr.reading = value
                mgr.updated = Date()
                mgr.onChange?()
            }
        }, context)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.commonModes.rawValue)
        if IOHIDManagerOpen(manager, 0) != kIOReturnSuccess {
            connected = false
        }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.queryBattery()
        }
        if let pollTimer {
            RunLoop.main.add(pollTimer, forMode: .common)
        }
    }

    func queryBattery() {
        _ = send(BatteryProtocol.batteryQuery())
    }

    @discardableResult
    func send(_ report: [UInt8]) -> IOReturn {
        guard running,
              let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>,
              !devices.isEmpty else {
            return kIOReturnNoDevice
        }
        for device in devices {
            return report.withUnsafeBufferPointer { bytes in
                IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0x55, bytes.baseAddress!, bytes.count)
            }
        }
        return kIOReturnNoDevice
    }

    func stop() {
        guard running else { return }
        running = false
        connected = false
        reading = nil
        updated = nil
        pollTimer?.invalidate()
        pollTimer = nil
        onChange?()
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, 0)
    }
}
