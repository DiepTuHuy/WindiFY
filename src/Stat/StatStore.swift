import Foundation
import IOKit.ps
import Observation

/// Nguồn dữ liệu cho trang Stat và sự kiện cắm/rút sạc.
/// - Pin: đăng ký thông báo IOKit (theo sự kiện, không tốn gì khi pin không đổi).
/// - RAM: chỉ lấy mẫu mỗi 2 giây khi trang Stat đang hiện (`beginSampling`/`endSampling` đếm tham chiếu).
@MainActor @Observable
final class StatStore {
    private(set) var battery: BatteryInfo?
    private(set) var memory: MemoryInfo?
    private(set) var cpu: CPUInfo?
    /// Mức dùng CPU (0...1) của ~2 phút gần nhất.
    private(set) var cpuHistory: [Double] = []
    /// Phần trăm RAM đã dùng của ~2 phút gần nhất (đường biểu đồ).
    private(set) var history: [Double] = []
    /// Gọi khi cắm / rút sạc / đầy pin.
    var onPowerEvent: ((PowerEvent, BatteryInfo) -> Void)?

    static let historyLimit = 60
    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var samplers = 0
    @ObservationIgnored private var lastSample = Date.distantPast
    /// Kiểm thử: thay hàm đọc pin thật.
    @ObservationIgnored var batteryReader: () -> BatteryInfo? = { BatteryReader.read() }
    @ObservationIgnored var memoryReader: () -> MemoryInfo? = { MemoryInfo.read() }
    @ObservationIgnored var cpuReader: () -> (ticks: CPUTicks, cores: Int)? = { CPUInfo.readTicks() }
    @ObservationIgnored private var lastTicks: (ticks: CPUTicks, cores: Int)?
    @ObservationIgnored private var firstCPUTimer: Timer?

    func start() {
        battery = batteryReader()
        guard source == nil else { return }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let cb: IOPowerSourceCallbackType = { ctx in
            guard let ctx else { return }
            let store = Unmanaged<StatStore>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { store.refreshBattery() }
        }
        guard let src = IOPSNotificationCreateRunLoopSource(cb, ctx)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        source = src
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil
        timer?.invalidate(); timer = nil
    }

    func refreshBattery() {
        let new = batteryReader()
        let old = battery
        battery = new
        if let new, let ev = PowerEvent.detect(old: old, new: new) { onPowerEvent?(ev, new) }
    }

    func beginSampling() {
        samplers += 1
        guard samplers == 1 else { return }
        if Date().timeIntervalSince(lastSample) > 30 { history.removeAll(); cpuHistory.removeAll(); lastTicks = nil; cpu = nil }
        sample()
        // CPU cần hai lần đọc: đọc lần thứ hai sớm (0,5s) để có số ngay khi mở trang thay vì chờ 2 giây.
        if cpu == nil {
            let q = Timer(timeInterval: 0.5, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.sampleCPU() } }
            RunLoop.main.add(q, forMode: .common); firstCPUTimer = q
        }
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.sample() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func endSampling() {
        samplers = max(0, samplers - 1)
        guard samplers == 0 else { return }
        timer?.invalidate(); timer = nil
        firstCPUTimer?.invalidate(); firstCPUTimer = nil
    }

    private func sampleCPU() {
        guard let now = cpuReader() else { return }
        defer { lastTicks = now }
        guard let prev = lastTicks, let info = CPUInfo.compute(prev: prev.ticks, cur: now.ticks, cores: now.cores) else { return }
        cpu = info
        cpuHistory.append(info.total)
        if cpuHistory.count > Self.historyLimit { cpuHistory.removeFirst(cpuHistory.count - Self.historyLimit) }
    }

    func sample() {
        lastSample = Date()
        sampleCPU()
        if let m = memoryReader() {
            memory = m
            history.append(m.usedFraction)
            if history.count > Self.historyLimit { history.removeFirst(history.count - Self.historyLimit) }
        }
        battery = batteryReader() ?? battery     // ước tính thời gian có thể đổi dù không có thông báo
    }

    /// Debug (WINDIFY_DEBUG_HOOKS): giả lập sự kiện nguồn điện để xem toast mà không phải rút sạc thật.
    func simulate(_ event: PowerEvent) {
        let fake: BatteryInfo
        switch event {
        case .plugged: fake = BatteryInfo(percent: 54, onAC: true, isCharging: true, isFull: false, minutesToEmpty: nil, minutesToFull: 72)
        case .unplugged: fake = BatteryInfo(percent: 54, onAC: false, isCharging: false, isFull: false, minutesToEmpty: 195, minutesToFull: nil)
        case .full: fake = BatteryInfo(percent: 100, onAC: true, isCharging: false, isFull: true, minutesToEmpty: nil, minutesToFull: nil)
        }
        onPowerEvent?(event, fake)
    }
}
