import Foundation
import Observation

enum TimerMode: String, CaseIterable { case countdown, pomodoro }
enum PomodoroPhase: String { case focus, shortBreak, longBreak }

enum TimerRunState: Equatable {
    case idle
    /// Chạy tới `end` (thời điểm tuyệt đối, nên ngủ máy/trễ timer không làm lệch).
    case running(end: Date)
    case paused(remaining: TimeInterval)
}

/// Sự kiện khi một lượt kết thúc.
struct TimerFinish: Equatable {
    var mode: TimerMode
    var finished: PomodoroPhase
    /// Phiên kế tiếp (chỉ có với Pomodoro) và có tự chạy luôn không.
    var next: PomodoroPhase?
    var nextStarted: Bool
    var nextDuration: TimeInterval
}

struct PomodoroConfig: Equatable {
    var focus: TimeInterval = 25 * 60
    var shortBreak: TimeInterval = 5 * 60
    var longBreak: TimeInterval = 15 * 60
    /// Sau bao nhiêu phiên tập trung thì nghỉ dài.
    var cyclesBeforeLong = 4
    var autoStartNext = true

    func duration(of p: PomodoroPhase) -> TimeInterval {
        switch p { case .focus: focus; case .shortBreak: shortBreak; case .longBreak: longBreak }
    }

    @MainActor static func fromPreferences() -> PomodoroConfig {
        let d = UserDefaults.standard
        return PomodoroConfig(focus: d.double(forKey: Preferences.Key.pomodoroFocusMinutes) * 60,
                              shortBreak: d.double(forKey: Preferences.Key.pomodoroShortMinutes) * 60,
                              longBreak: d.double(forKey: Preferences.Key.pomodoroLongMinutes) * 60,
                              cyclesBeforeLong: max(1, d.integer(forKey: Preferences.Key.pomodoroCycles)),
                              autoStartNext: d.bool(forKey: Preferences.Key.pomodoroAutoStart))
    }
}

/// Bộ đếm giờ + Pomodoro. Thời gian còn lại luôn tính từ thời điểm kết thúc tuyệt đối trừ giờ hiện tại.
/// Thuần logic (đồng hồ truyền vào được) nên test được; `autoSchedule` tắt đi khi test.
@MainActor @Observable
final class TimerEngine {
    private(set) var state: TimerRunState = .idle
    private(set) var mode: TimerMode = .countdown
    private(set) var phase: PomodoroPhase = .focus
    /// Số phiên tập trung đã xong trong vòng hiện tại.
    private(set) var completedFocus = 0
    /// Độ dài lượt đang chạy (để vẽ vòng tiến độ).
    private(set) var runTotal: TimeInterval = 0
    var countdownDuration: TimeInterval = 5 * 60
    var config = PomodoroConfig()

    @ObservationIgnored var now: () -> Date = { Date() }
    @ObservationIgnored var autoSchedule = true
    @ObservationIgnored var onFinish: ((TimerFinish) -> Void)?
    @ObservationIgnored var onActiveChange: ((Bool) -> Void)?
    @ObservationIgnored private var task: Task<Void, Never>?

    var isActive: Bool { state != .idle }
    var isRunning: Bool { if case .running = state { true } else { false } }

    /// Độ dài của lượt kế tiếp nếu bấm bắt đầu.
    var plannedDuration: TimeInterval {
        mode == .countdown ? countdownDuration : config.duration(of: phase)
    }

    /// Số chấm đã đầy trong vòng Pomodoro hiện tại (đủ vòng thì đầy cả khi đang nghỉ dài).
    var cycleProgress: Int {
        let n = max(1, config.cyclesBeforeLong)
        if completedFocus > 0, completedFocus % n == 0, phase == .longBreak { return n }
        return completedFocus % n
    }

    func remaining(at date: Date) -> TimeInterval {
        switch state {
        case .idle: plannedDuration
        case .running(let end): max(0, end.timeIntervalSince(date))
        case .paused(let r): r
        }
    }

    func progress(at date: Date) -> Double {
        guard isActive, runTotal > 0 else { return 0 }
        return min(1, max(0, 1 - remaining(at: date) / runTotal))
    }

    // MARK: Điều khiển
    func setMode(_ m: TimerMode) {
        guard !isActive else { return }
        Debug.log("hẹn giờ: chế độ \(m)")
        mode = m
    }

    func setCountdown(_ seconds: TimeInterval) {
        guard !isActive else { return }
        countdownDuration = min(max(seconds, 10), 99 * 3600 + 59 * 60)
    }

    func start() {
        switch state {
        case .idle:
            runTotal = plannedDuration
            guard runTotal > 0 else { return }
            state = .running(end: now().addingTimeInterval(runTotal))
            Debug.log("hẹn giờ: bắt đầu \(mode) \(Int(runTotal))s")
            onActiveChange?(true)
        case .paused(let r):
            state = .running(end: now().addingTimeInterval(r))
        case .running:
            return
        }
        schedule()
    }

    func pause() {
        guard case .running(let end) = state else { return }
        task?.cancel()
        state = .paused(remaining: max(0, end.timeIntervalSince(now())))
        Debug.log("hẹn giờ: tạm dừng")
    }

    func toggle() { isRunning ? pause() : start() }

    func reset() {
        task?.cancel()
        let was = isActive
        Debug.log("hẹn giờ: đặt lại")
        state = .idle
        if mode == .pomodoro { phase = .focus; completedFocus = 0 }
        if was { onActiveChange?(false) }
    }

    /// Pomodoro: bỏ qua phiên hiện tại, sang phiên kế (không tính là hoàn thành phiên tập trung).
    func skip() {
        guard mode == .pomodoro, isActive else { return }
        task?.cancel()
        phase = (phase == .focus) ? .shortBreak : .focus
        state = .idle
        onActiveChange?(false)
    }

    // MARK: Kết thúc
    /// Gọi khi tới giờ, và cả khi máy thức dậy sau khi ngủ. Chỉ phát sự kiện đúng một lần cho mỗi lượt.
    func checkFinish() {
        guard case .running(let end) = state, now() >= end else { return }
        task?.cancel()
        Debug.log("hẹn giờ: hết giờ")
        let finishedPhase = (mode == .pomodoro) ? phase : .focus
        var next: PomodoroPhase?
        if mode == .pomodoro {
            if phase == .focus {
                completedFocus += 1
                next = completedFocus % max(1, config.cyclesBeforeLong) == 0 ? .longBreak : .shortBreak
            } else {
                next = .focus
            }
            phase = next!
        }
        state = .idle
        let autoStart = mode == .pomodoro && config.autoStartNext
        let ev = TimerFinish(mode: mode, finished: finishedPhase, next: next, nextStarted: autoStart,
                             nextDuration: next.map { config.duration(of: $0) } ?? 0)
        if autoStart {
            runTotal = plannedDuration
            state = .running(end: now().addingTimeInterval(runTotal))
            schedule()
        } else {
            onActiveChange?(false)
        }
        onFinish?(ev)
    }

    private func schedule() {
        task?.cancel()
        guard autoSchedule, case .running(let end) = state else { return }
        task = Task { @MainActor [weak self] in
            let wait = end.timeIntervalSince(Date())
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            self?.checkFinish()
        }
    }
}
