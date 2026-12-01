import Foundation
import Darwin

/// Bộ nhớ hệ thống theo cách Activity Monitor tính.
struct MemoryInfo: Equatable, Sendable {
    enum Pressure: Int, Sendable { case normal = 1, warning = 2, critical = 4 }
    var total: UInt64
    var app: UInt64
    var wired: UInt64
    var compressed: UInt64
    /// Bộ nhớ đệm tệp + có thể thu hồi (không tính vào "đã dùng").
    var cached: UInt64
    var pressure: Pressure
    /// Bộ nhớ vật lý Windify đang chiếm (phys_footprint).
    var selfFootprint: UInt64

    /// Giống "Memory Used" của Activity Monitor: App + Wired + Compressed.
    var used: UInt64 { min(total, app + wired + compressed) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func read() -> MemoryInfo? {
        var total: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname("hw.memsize", &total, &size, nil, 0) == 0 else { return nil }
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let page = UInt64(pageSize)

        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let internalPages = UInt64(stats.internal_page_count), purgeable = UInt64(stats.purgeable_count)
        let app = (internalPages > purgeable ? internalPages - purgeable : 0) * page
        let wired = UInt64(stats.wire_count) * page
        let compressed = UInt64(stats.compressor_page_count) * page
        let cached = (UInt64(stats.external_page_count) + purgeable) * page

        var level: Int32 = 1
        var lsize = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &lsize, nil, 0)
        return MemoryInfo(total: total, app: app, wired: wired, compressed: compressed, cached: cached,
                          pressure: Pressure(rawValue: Int(level)) ?? .normal, selfFootprint: Self.footprint())
    }

    private static func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? info.phys_footprint : 0
    }
}

/// Định dạng chữ cho trang Stat (thuần, kiểm thử được).
enum StatFormat {
    /// 135 → "2 giờ 15 phút", 45 → "45 phút", 60 → "1 giờ".
    static func duration(minutes: Int) -> String {
        let m = max(0, minutes)
        let h = m / 60, r = m % 60
        if h == 0 { return "\(r) phút" }
        return r == 0 ? "\(h) giờ" : "\(h) giờ \(r) phút"
    }

    /// Dung lượng RAM dạng "10,2 GB" / "850 MB" (nhị phân, như Activity Monitor).
    static func memory(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824
        if gb >= 1 { return String(format: "%.1f GB", gb).replacingOccurrences(of: ".", with: ",") }
        return "\(Int((Double(bytes) / 1_048_576).rounded())) MB"
    }
}
