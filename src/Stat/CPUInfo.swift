import Foundation
import Darwin

/// Tổng số nhịp CPU (cộng mọi lõi) theo từng trạng thái, tính từ lúc khởi động.
struct CPUTicks: Equatable, Sendable {
    var user: UInt64
    var system: UInt64
    var idle: UInt64
    var nice: UInt64
    var total: UInt64 { user + system + idle + nice }
}

/// Mức dùng CPU giữa hai lần đọc (giống Activity Monitor: người dùng + hệ thống trên tổng).
struct CPUInfo: Equatable, Sendable {
    /// 0...1, đã gồm người dùng + hệ thống (+ nice).
    var total: Double
    var user: Double
    var system: Double
    var cores: Int

    var idle: Double { max(0, 1 - total) }

    /// Mức dùng giữa hai mẫu. Nil nếu chưa trôi qua nhịp nào (hai lần đọc quá gần nhau) hoặc bộ đếm bị đặt lại.
    static func compute(prev: CPUTicks, cur: CPUTicks, cores: Int) -> CPUInfo? {
        guard cur.total > prev.total, cur.user >= prev.user, cur.system >= prev.system, cur.idle >= prev.idle, cur.nice >= prev.nice else { return nil }
        let d = Double(cur.total - prev.total)
        let user = Double((cur.user - prev.user) + (cur.nice - prev.nice)) / d
        let system = Double(cur.system - prev.system) / d
        return CPUInfo(total: min(1, user + system), user: user, system: system, cores: cores)
    }

    /// Đọc bộ đếm nhịp của mọi lõi (host_processor_info). Nil nếu hệ thống từ chối.
    static func readTicks() -> (ticks: CPUTicks, cores: Int)? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS, let info else { return nil }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.size)) }
        var t = CPUTicks(user: 0, system: 0, idle: 0, nice: 0)
        let stride = Int(CPU_STATE_MAX)
        for i in 0..<Int(cpuCount) {
            let base = i * stride
            t.user += UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            t.system += UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            t.idle += UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            t.nice += UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
        }
        return (t, Int(cpuCount))
    }
}
