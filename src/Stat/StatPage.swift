import SwiftUI

/// Trang Stat: CPU, RAM hệ thống + pin (ước tính thời gian còn lại / đầy).
@MainActor
final class StatPage: IslandActivity {
    let id = "page.stat"
    let priority = 0
    let symbol = "gauge.with.dots.needle.50percent"
    let store: StatStore
    /// Ba cột: CPU, RAM, pin.
    let expandedSize = CGSize(width: 760, height: 150)

    init(store: StatStore) { self.store = store }
    func expanded() -> AnyView { AnyView(StatView(store: store)) }
}

private let statGreen = Color(red: 0.35, green: 0.85, blue: 0.5)
private let statYellow = Color(red: 1, green: 0.8, blue: 0.3)
private let statRed = Color(red: 1, green: 0.4, blue: 0.4)

private struct StatView: View {
    let store: StatStore

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                // Bề ngang cố định cho CPU và RAM, cột pin lấy phần còn lại (chữ pin dài nhất: "Chu kỳ sạc 100 · sức khỏe 96%").
                CPUColumn(cpu: store.cpu, history: store.cpuHistory).frame(width: 196)
                divider
                MemoryColumn(memory: store.memory, history: store.history).frame(width: 218)
                divider
                BatteryColumn(battery: store.battery)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .foregroundStyle(.white)
        .onAppear { store.beginSampling() }
        .onDisappear { store.endSampling() }
    }
}

private var divider: some View { Rectangle().fill(.white.opacity(0.12)).frame(width: 1).padding(.vertical, 8) }

/// Vòng tiến độ có số ở giữa.
private struct Ring: View {
    let fraction: Double
    let tint: Color
    let label: String
    var overlay: String? = nil

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.14), lineWidth: 6.5)
            Circle().trim(from: 0, to: max(0.01, min(1, fraction)))
                .stroke(tint, style: StrokeStyle(lineWidth: 6.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(label).font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit()
                if let overlay { Image(systemName: overlay).font(.system(size: 9, weight: .bold)).foregroundStyle(tint) }
            }
        }
        .frame(width: 66, height: 66)
        .animation(.smooth(duration: 0.4), value: fraction)
    }
}

private struct CPUColumn: View {
    let cpu: CPUInfo?
    let history: [Double]

    private var tint: Color {
        guard let c = cpu?.total else { return statGreen }
        return c >= 0.9 ? statRed : (c >= 0.7 ? statYellow : statGreen)
    }

    var body: some View {
        HStack(spacing: 12) {
            Ring(fraction: cpu?.total ?? 0, tint: tint, label: cpu.map { "\(Int(($0.total * 100).rounded()))%" } ?? "–")
            VStack(alignment: .leading, spacing: 3) {
                Text("CPU").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                if let c = cpu {
                    Text("\(c.cores) lõi").font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
                    detail("Người dùng", c.user); detail("Hệ thống", c.system); detail("Rảnh", c.idle)
                    Sparkline(values: history, tint: tint).frame(height: 14).padding(.top, 1)
                } else {
                    Text("Đang đọc…").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
    }

    private func detail(_ name: String, _ fraction: Double) -> some View {
        HStack(spacing: 4) {
            Text(name).foregroundStyle(.white.opacity(0.5))
            Text("\(Int((fraction * 100).rounded()))%").monospacedDigit()
        }
        .font(.system(size: 10.5))
    }
}

private struct MemoryColumn: View {
    let memory: MemoryInfo?
    let history: [Double]

    private var tint: Color {
        switch memory?.pressure ?? .normal { case .normal: statGreen; case .warning: statYellow; case .critical: statRed }
    }

    var body: some View {
        HStack(spacing: 12) {
            Ring(fraction: memory?.usedFraction ?? 0, tint: tint, label: memory.map { "\(Int(($0.usedFraction * 100).rounded()))%" } ?? "–")
            VStack(alignment: .leading, spacing: 3) {
                Text("RAM").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                if let m = memory {
                    Text("\(StatFormat.memory(m.used)) / \(StatFormat.memory(m.total))")
                        .font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
                    detail("App", m.app); detail("Wired", m.wired); detail("Nén", m.compressed)
                    Sparkline(values: history, tint: tint).frame(height: 14).padding(.top, 1)
                    Text("Windify \(StatFormat.memory(m.selfFootprint))")
                        .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.45))
                } else {
                    Text("Đang đọc…").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
    }

    private func detail(_ name: String, _ bytes: UInt64) -> some View {
        HStack(spacing: 4) {
            Text(name).foregroundStyle(.white.opacity(0.5))
            Text(StatFormat.memory(bytes)).monospacedDigit()
        }
        .font(.system(size: 10.5))
    }
}

private struct BatteryColumn: View {
    let battery: BatteryInfo?

    private func tint(_ b: BatteryInfo) -> Color {
        if b.onAC { return statGreen }
        return b.percent <= 10 ? statRed : (b.percent <= 20 ? statYellow : .white)
    }

    var body: some View {
        if let b = battery {
            HStack(spacing: 12) {
                Ring(fraction: Double(b.percent) / 100, tint: tint(b), label: "\(b.percent)%", overlay: b.isCharging ? "bolt.fill" : (b.onAC ? "powerplug.fill" : nil))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Pin").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    Text(headline(b)).font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(caption(b)).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(1).minimumScaleFactor(0.85)
                    if let w = b.watts, abs(w) >= 0.1 { line("Công suất", String(format: "%@%.1f W", w > 0 ? "+" : "−", abs(w))) }
                    if let a = b.adapterWatts, b.onAC { line("Bộ sạc", "\(a) W") }
                    if let c = b.cycleCount { line("Chu kỳ sạc", "\(c)\(b.healthPercent.map { " · sức khỏe \($0)%" } ?? "")") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 8) {
                Image(systemName: "battery.0percent").font(.system(size: 20)).foregroundStyle(.white.opacity(0.5))
                Text("Máy này không có pin").font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// Dòng lớn: thời gian ước tính.
    private func headline(_ b: BatteryInfo) -> String {
        if b.isFull { return "Đã đầy" }
        if b.isCharging { return b.minutesToFull.map { "Đầy sau \(StatFormat.duration(minutes: $0))" } ?? "Đang tính…" }
        if b.onAC { return "Đã cắm sạc" }
        return b.minutesToEmpty.map { "Còn \(StatFormat.duration(minutes: $0))" } ?? "Đang tính…"
    }

    private func caption(_ b: BatteryInfo) -> String {
        if b.isFull { return "Đang dùng nguồn điện" }
        if b.isCharging { return "Đang sạc · ước tính" }
        if b.onAC { return "Không sạc (giới hạn sạc / chờ)" }
        return "Đang dùng pin · ước tính"
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(name).foregroundStyle(.white.opacity(0.5))
            Text(value).monospacedDigit()
        }
        .font(.system(size: 10.5))
    }
}

/// Đường biểu đồ mảnh (0...1).
private struct Sparkline: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        GeometryReader { g in
            Path { p in
                guard values.count > 1 else { return }
                let step = g.size.width / CGFloat(StatStore.historyLimit - 1)
                let x0 = g.size.width - step * CGFloat(values.count - 1)
                for (i, v) in values.enumerated() {
                    let pt = CGPoint(x: x0 + step * CGFloat(i), y: g.size.height * (1 - CGFloat(min(max(v, 0), 1))))
                    i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                }
            }
            .stroke(tint.opacity(0.85), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
    }
}
