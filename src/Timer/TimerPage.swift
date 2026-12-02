import SwiftUI
import AppKit

enum TimerFormat {
    /// "04:07", hoặc "1:02:03" từ một giờ. Làm tròn LÊN để chỉ hiện 00:00 khi thật sự hết giờ.
    static func clock(_ seconds: TimeInterval) -> String {
        let t = Int(max(0, seconds).rounded(.up))
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    static func phaseName(_ p: PomodoroPhase) -> String {
        switch p { case .focus: "Tập trung"; case .shortBreak: "Nghỉ ngắn"; case .longBreak: "Nghỉ dài" }
    }
}

private extension TimerEngine {
    var accent: Color {
        guard mode == .pomodoro else { return Color(red: 0.35, green: 0.65, blue: 1) }
        return phase == .focus ? Color(red: 1, green: 0.42, blue: 0.32) : Color(red: 0.35, green: 0.85, blue: 0.55)
    }
    var symbolName: String {
        guard mode == .pomodoro else { return "timer" }
        return phase == .focus ? "brain.head.profile" : "cup.and.saucer.fill"
    }
}

/// Trang hẹn giờ / Pomodoro: vừa là trang cố định (tab) vừa là activity "sống" khi đang chạy hoặc tạm dừng.
@MainActor
final class TimerPage: IslandActivity {
    let id = "page.timer"
    let priority = 45
    let symbol = "timer"
    let engine: TimerEngine
    init(engine: TimerEngine) { self.engine = engine }

    var peekExtraWidth: CGFloat { 56 }
    var expandedSize: CGSize { CGSize(width: 540, height: 136) }

    func leading() -> AnyView { AnyView(TimerPeekLeading(engine: engine)) }
    func trailing() -> AnyView { AnyView(TimerPeekTrailing(engine: engine)) }
    func expanded() -> AnyView { AnyView(TimerPageView(engine: engine)) }
}

private struct TimerPeekLeading: View {
    let engine: TimerEngine
    var body: some View {
        Image(systemName: engine.symbolName)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(engine.accent.opacity(engine.isRunning ? 1 : 0.5))
            .padding(.leading, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TimerPeekTrailing: View {
    let engine: TimerEngine
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            Text(TimerFormat.clock(engine.remaining(at: ctx.date)))
                .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white.opacity(engine.isRunning ? 1 : 0.55))
                .padding(.trailing, 8)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

// MARK: - Trang

private struct TimerPageView: View {
    let engine: TimerEngine
    private let presets: [Int] = [1, 5, 10, 15, 30, 60]

    var body: some View {
        HStack(spacing: 22) {
            ring
            VStack(alignment: .leading, spacing: 10) {
                header
                middle
                Spacer(minLength: 0)
                buttons
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    // Vòng tiến độ + số giây còn lại
    private var ring: some View {
        TimelineView(.periodic(from: .now, by: engine.isRunning ? 0.25 : 1)) { ctx in
            ZStack {
                Circle().stroke(.white.opacity(0.12), lineWidth: 7)
                Circle().trim(from: 0, to: engine.isActive ? 1 - engine.progress(at: ctx.date) : 1)
                    .stroke(engine.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.25), value: engine.progress(at: ctx.date))
                VStack(spacing: 1) {
                    Text(TimerFormat.clock(engine.remaining(at: ctx.date)))
                        .font(.system(size: 25, weight: .semibold, design: .rounded)).monospacedDigit()
                    if engine.mode == .pomodoro {
                        Text(TimerFormat.phaseName(engine.phase)).font(.system(size: 10, weight: .medium)).foregroundStyle(engine.accent)
                    }
                }
            }
        }
        .frame(width: 100, height: 100)
    }

    // Chọn chế độ (khóa khi đang chạy)
    private var header: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(TimerMode.allCases, id: \.self) { m in
                    let selected = engine.mode == m
                    Button { engine.setMode(m) } label: {
                        Text(m == .countdown ? "Hẹn giờ" : "Pomodoro")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(selected ? .white : .white.opacity(0.55))
                            .padding(.horizontal, 12).frame(height: 24)
                    }
                    .buttonStyle(.plain)
                    .disabled(engine.isActive && !selected)
                    .glassEffect(selected ? .regular.tint(engine.accent.opacity(0.28)).interactive() : .clear.interactive(), in: .capsule)
                }
            }
        }
    }

    @ViewBuilder private var middle: some View {
        if engine.mode == .countdown {
            if engine.isActive {
                Text("Hẹn giờ \(TimerFormat.clock(engine.runTotal))").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
            } else {
                HStack(spacing: 6) {
                    ForEach(presets, id: \.self) { m in
                        let selected = Int(engine.countdownDuration) == m * 60
                        Button { engine.setCountdown(Double(m) * 60) } label: {
                            Text("\(m)′").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(selected ? .white : .white.opacity(0.65))
                                .frame(width: 32, height: 22)
                        }
                        .buttonStyle(.plain)
                        .background(Capsule().fill(selected ? engine.accent.opacity(0.35) : .white.opacity(0.08)))
                    }
                    stepButton("minus", -60)
                    stepButton("plus", 60)
                }
            }
        } else {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    ForEach(0..<engine.config.cyclesBeforeLong, id: \.self) { i in
                        Circle().fill(i < engine.cycleProgress ? engine.accent : .white.opacity(0.18))
                            .frame(width: 7, height: 7)
                    }
                }
                Text("Tập trung \(Int(engine.config.focus / 60))′ · nghỉ \(Int(engine.config.shortBreak / 60))′ · nghỉ dài \(Int(engine.config.longBreak / 60))′")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
        }
    }

    private func stepButton(_ symbol: String, _ delta: Double) -> some View {
        Button { engine.setCountdown(engine.countdownDuration + delta) } label: {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                .frame(width: 22, height: 22).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background(Circle().fill(.white.opacity(0.08)))
    }

    private var buttons: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button { engine.toggle() } label: {
                    Label(engine.isRunning ? "Tạm dừng" : (engine.isActive ? "Tiếp tục" : "Bắt đầu"),
                          systemImage: engine.isRunning ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 16).frame(height: 30)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(engine.accent.opacity(0.4)).interactive(), in: .capsule)
                if engine.isActive {
                    iconButton("arrow.counterclockwise") { engine.reset() }
                    if engine.mode == .pomodoro { iconButton("forward.end.fill") { engine.skip() } }
                }
            }
        }
    }

    private func iconButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                .frame(width: 30, height: 30).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.clear.interactive(), in: .circle)
    }
}

// MARK: - Báo hết giờ

/// Hiện khi hết giờ / hết phiên: peek có chuông, hover mở ra xem.
@MainActor
final class TimerDoneActivity: IslandActivity {
    let id = "timer.done"
    let priority = 70
    let symbol = "bell.fill"
    let title: String
    let detail: String
    var expandedSize: CGSize { CGSize(width: 400, height: 96) }
    var peekExtraWidth: CGFloat { 44 }

    init(title: String, detail: String) { self.title = title; self.detail = detail }

    func leading() -> AnyView {
        AnyView(Image(systemName: "bell.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.yellow)
            .symbolEffect(.bounce, options: .repeat(3))
            .padding(.leading, 10).frame(maxWidth: .infinity, alignment: .leading))
    }
    func trailing() -> AnyView {
        AnyView(Text("Xong").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
            .padding(.trailing, 8).frame(maxWidth: .infinity, alignment: .trailing))
    }
    func expanded() -> AnyView {
        AnyView(VStack(spacing: 5) {
            Text(title).font(.system(size: 20, weight: .semibold))
            Text(detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
        }
        .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.bottom, 12))
    }
}

enum TimerSound {
    /// Tắt bằng cài đặt, và luôn tắt khi chạy kiểm thử (WINDIFY_DEBUG_HOOKS) để không làm phiền người dùng.
    @MainActor static func play() {
        guard UserDefaults.standard.bool(forKey: Preferences.Key.timerSoundEnabled),
              ProcessInfo.processInfo.environment["WINDIFY_DEBUG_HOOKS"] == nil else { return }
        NSSound(named: "Glass")?.play()
    }
}
