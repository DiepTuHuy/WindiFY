import Foundation
import IOKit
import IOKit.ps

/// Trạng thái pin tại một thời điểm (đọc từ IOKit power sources + AppleSmartBattery).
struct BatteryInfo: Equatable, Sendable {
    var percent: Int
    /// Đang cắm nguồn điện (adapter), kể cả khi không nạp (đầy / giới hạn sạc).
    var onAC: Bool
    var isCharging: Bool
    var isFull: Bool
    /// Ước tính còn dùng được bao nhiêu phút khi chạy pin; nil = đang tính / không áp dụng.
    var minutesToEmpty: Int?
    /// Ước tính bao nhiêu phút nữa đầy khi đang sạc; nil = đang tính / không áp dụng.
    var minutesToFull: Int?
    var cycleCount: Int?
    /// Dung lượng tối đa hiện tại so với thiết kế (%).
    var healthPercent: Int?
    /// Công suất tức thời: dương = đang nạp vào pin, âm = đang xả (W).
    var watts: Double?
    /// Công suất bộ sạc (W), khi cắm sạc.
    var adapterWatts: Int?

    /// Phân tích từ mô tả power source (`IOPSGetPowerSourceDescription`) và thuộc tính `AppleSmartBattery`. Tách riêng để kiểm thử.
    static func parse(description d: [String: Any], smart: [String: Any]? = nil) -> BatteryInfo? {
        guard (d["Type"] as? String) == "InternalBattery" || d["Current Capacity"] != nil else { return nil }
        let cur = Self.int(d["Current Capacity"]) ?? 0
        let maxCap = Self.int(d["Max Capacity"]) ?? 100
        let percent = maxCap > 0 ? min(100, max(0, Int((Double(cur) * 100 / Double(maxCap)).rounded()))) : 0
        let onAC = (d["Power Source State"] as? String) == "AC Power"
        let charging = (d["Is Charging"] as? Bool) ?? false
        let charged = (d["Is Charged"] as? Bool) ?? false
        func minutes(_ key: String) -> Int? { Self.int(d[key]).flatMap { $0 >= 0 && $0 < 65535 ? $0 : nil } }
        var info = BatteryInfo(percent: percent, onAC: onAC, isCharging: charging, isFull: charged || (onAC && !charging && percent >= 100),
                               minutesToEmpty: onAC ? nil : minutes("Time to Empty"),
                               minutesToFull: charging ? minutes("Time to Full Charge") : nil)
        if let s = smart {
            info.cycleCount = Self.int(s["CycleCount"])
            if let raw = Self.int(s["AppleRawMaxCapacity"]), let design = Self.int(s["DesignCapacity"]), design > 0, raw > 0 {
                info.healthPercent = min(100, Int((Double(raw) * 100 / Double(design)).rounded()))
            }
            let amp = Self.signed(s["InstantAmperage"]) ?? Self.signed(s["Amperage"])
            if let amp, let mv = Self.int(s["Voltage"]) { info.watts = Double(amp) * Double(mv) / 1_000_000 }
            if let ad = s["AdapterDetails"] as? [String: Any] { info.adapterWatts = Self.int(ad["Watts"]) }
        }
        return info
    }

    private static func int(_ v: Any?) -> Int? {
        if let n = v as? NSNumber { return n.intValue }
        return v as? Int
    }

    /// IORegistry trả dòng điện âm dưới dạng số 64 bit không dấu; đổi về có dấu.
    private static func signed(_ v: Any?) -> Int? {
        guard let n = v as? NSNumber else { return nil }
        return Int(Int64(bitPattern: n.uint64Value))
    }
}

/// Sự kiện nguồn điện để báo lên notch.
enum PowerEvent: Equatable, Sendable {
    case plugged, unplugged, full

    /// Chỉ báo khi trạng thái ĐỔI (lần đọc đầu tiên không phải sự kiện).
    static func detect(old: BatteryInfo?, new: BatteryInfo) -> PowerEvent? {
        guard let old else { return nil }
        if old.onAC != new.onAC { return new.onAC ? .plugged : .unplugged }
        if new.onAC, !old.isFull, new.isFull { return .full }
        return nil
    }
}

/// Đọc pin thật từ IOKit. Máy không có pin (Mac để bàn) trả nil.
enum BatteryReader {
    static func read() -> BatteryInfo? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  var info = BatteryInfo.parse(description: desc, smart: smartBattery()) else { continue }
            // Nếu hệ thống chưa tính được thời gian riêng, hỏi ước tính chung của macOS.
            if !info.onAC, info.minutesToEmpty == nil {
                let t = IOPSGetTimeRemainingEstimate()
                if t > 0 { info.minutesToEmpty = Int((t / 60).rounded()) }
            }
            return info
        }
        return nil
    }

    private static func smartBattery() -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else { return nil }
        return dict
    }
}
