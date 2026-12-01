import AppKit
import Observation
import IOKit.pwr_mgt

/// Cách đọc/ghi mic (tách ra để test không đụng mic thật).
struct MicBackend {
    var isMuted: () -> Bool?
    var setMuted: (Bool) -> Bool
    var canControl: () -> Bool
    var listens: Bool
    static let system = MicBackend(isMuted: { MicInput.isMuted() }, setMuted: { MicInput.setMuted($0) }, canControl: { MicInput.canControl }, listens: true)
}

/// Các "chế độ" của máy: Focus, giữ máy thức, tắt mic, khóa bàn phím, ngủ, tắt màn hình.
/// Chế độ đang bật (Focus, giữ máy thức, mic tắt, khóa bàn phím) hiện biểu tượng trên notch; tắt hết thì notch thu lại.
@MainActor @Observable
final class ModesStore {
    private(set) var keepAwake = false
    private(set) var keepAwakeUntil: Date?
    private(set) var focusMode: String?
    var focusOn: Bool { focusMode != nil }
    var focusInfo: FocusModeInfo? { focusMode.map(FocusModeInfo.info(for:)) }
    private(set) var keyboardLocked = false
    private(set) var keyboardLockUntil: Date?
    private(set) var micMuted = false
    private(set) var micAvailable = false
    private(set) var message: String?

    var isAnyActive: Bool { keepAwake || focusOn || micMuted || keyboardLocked }
    @ObservationIgnored var onActiveChange: ((Bool) -> Void)?
    @ObservationIgnored var onFocusChange: ((FocusChange) -> Void)?
    @ObservationIgnored private let focusMonitor = FocusMonitor()

    @ObservationIgnored private var assertions: [IOPMAssertionID] = []
    @ObservationIgnored private var awakeTask: Task<Void, Never>?
    @ObservationIgnored private let keyboard: KeyboardLockBackend
    @ObservationIgnored private var keyboardTask: Task<Void, Never>?
    @ObservationIgnored private let mic: MicBackend
    @ObservationIgnored private var micListener: MicInput.Listener?

    private static let focusKey = "focusMode"

    init(mic: MicBackend = .system, keyboard: KeyboardLockBackend = .system()) {
        self.mic = mic
        self.keyboard = keyboard
        focusMode = UserDefaults.standard.string(forKey: Self.focusKey)
        syncMic()
    }

    func start() {
        if mic.listens { micListener = MicInput.Listener { [weak self] in MainActor.assumeIsolated { self?.syncMic(announce: true) } } }
        if isAnyActive { onActiveChange?(true) }
        // Đồng bộ trạng thái thật rồi lắng nghe thay đổi (F6, Control Center, lịch tự động...). Lần đồng bộ đầu không báo toast.
        var first = true
        focusMonitor.start { [weak self] id in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.applyFocus(id, announce: !first); first = false }
            }
        }
    }

    func stop() { focusMonitor.stop(); micListener = nil; releaseAssertions(); keyboardTask?.cancel(); keyboard.unlock() }

    // MARK: Giữ máy thức
    func setKeepAwake(_ on: Bool, minutes: Int? = nil) {
        let was = isAnyActive
        awakeTask?.cancel()
        releaseAssertions()
        keepAwake = false; keepAwakeUntil = nil
        if on {
            for type in [kIOPMAssertionTypePreventUserIdleSystemSleep, kIOPMAssertionTypePreventUserIdleDisplaySleep] {
                var id = IOPMAssertionID(0)
                if IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Windify giữ máy thức" as CFString, &id) == kIOReturnSuccess {
                    assertions.append(id)
                }
            }
            keepAwake = !assertions.isEmpty
            if keepAwake, let minutes {
                let until = Date().addingTimeInterval(Double(minutes) * 60)
                keepAwakeUntil = until
                awakeTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(until.timeIntervalSinceNow))
                    guard !Task.isCancelled else { return }
                    self?.setKeepAwake(false)
                }
            }
        }
        Debug.log("chế độ: giữ máy thức \(keepAwake ? "BẬT" : "tắt")\(minutes.map { " \($0) phút" } ?? "")")
        notifyActiveIfChanged(was)
    }

    private func releaseAssertions() {
        for id in assertions { IOPMAssertionRelease(id) }
        assertions = []
    }

    // MARK: Focus (đọc trạng thái thật từ log của donotdisturbd; bật/tắt bằng phím F6 giả)
    /// Bật/tắt Focus đúng như bấm F6 (mã phím 178): macOS tự đổi, Windify chỉ nghe thay đổi từ `FocusMonitor`.
    func toggleFocus() {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: FocusKey.keyCode, keyDown: down) else { return }
            e.flags = CGEventFlags(rawValue: FocusKey.flags)
            e.post(tap: .cghidEventTap)
        }
    }

    /// Gọi từ FocusMonitor mỗi khi chế độ Focus đang bật đổi (nil = tắt).
    func applyFocus(_ id: String?, announce: Bool = true) {
        guard id != focusMode else { return }
        let was = isAnyActive
        let previous = focusMode
        focusMode = id
        UserDefaults.standard.set(id, forKey: Self.focusKey)
        Debug.log("chế độ: Focus \(id ?? "tắt")")
        notifyActiveIfChanged(was)
        if announce { onFocusChange?(FocusChange(mode: id.map(FocusModeInfo.info(for:)) ?? previous.map(FocusModeInfo.info(for:)), on: id != nil)) }
    }

    // MARK: Mic
    /// Đọc lại trạng thái mic thật (khi khởi động, hoặc app khác tắt/bật mic, hoặc đổi thiết bị thu).
    func syncMic(announce: Bool = false) {
        let was = isAnyActive
        micAvailable = mic.canControl()
        micMuted = mic.isMuted() ?? false
        if announce { notifyActiveIfChanged(was) }
    }

    /// Tắt/bật mic cho cả hệ thống (mọi app thu âm đều nghe thấy im lặng).
    func toggleMic() { setMicMuted(!micMuted) }

    func setMicMuted(_ muted: Bool) {
        let was = isAnyActive
        guard mic.setMuted(muted) else { message = "Không chỉnh được mic của thiết bị này"; return }
        message = nil
        micMuted = mic.isMuted() ?? muted
        Debug.log("chế độ: mic \(micMuted ? "TẮT" : "bật")")
        notifyActiveIfChanged(was)
    }

    // MARK: Khóa bàn phím (lau phím)
    /// Thời gian tự mở khóa mặc định: phòng khi quên, và để không bao giờ kẹt (chuột luôn mở khóa được).
    static let defaultKeyboardLockMinutes = 5

    func toggleKeyboardLock() { setKeyboardLock(!keyboardLocked) }

    /// `minutes` nil = dùng mặc định; 0 = cho tới khi bấm mở.
    func setKeyboardLock(_ on: Bool, minutes: Int? = nil) {
        let was = isAnyActive
        keyboardTask?.cancel(); keyboardTask = nil
        if on {
            guard keyboard.lock() else { message = "Cần quyền Trợ năng để khóa bàn phím"; return }
            message = nil
            keyboardLocked = true
            let m = minutes ?? Self.defaultKeyboardLockMinutes
            if m > 0 {
                let until = Date().addingTimeInterval(Double(m) * 60)
                keyboardLockUntil = until
                keyboardTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(until.timeIntervalSinceNow))
                    guard !Task.isCancelled else { return }
                    self?.setKeyboardLock(false)
                }
            } else { keyboardLockUntil = nil }
        } else {
            keyboard.unlock()
            keyboardLocked = false; keyboardLockUntil = nil
        }
        Debug.log("chế độ: khóa bàn phím \(keyboardLocked ? "BẬT" : "tắt")")
        notifyActiveIfChanged(was)
    }

    // MARK: Hành động một lần
    func sleepNow() { run("/usr/bin/pmset", ["sleepnow"]) }
    func displayOff() { run("/usr/bin/pmset", ["displaysleepnow"]) }

    private func run(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    private func notifyActiveIfChanged(_ was: Bool) {
        if isAnyActive != was { onActiveChange?(isAnyActive) }
    }
}

/// Mã phím F6 (Không làm phiền) trên MacBook: keycode 178, cờ Fn. Đã đo bằng event tap khi bấm F6 thật.
enum FocusKey {
    static let keyCode: CGKeyCode = 178
    static let flags: UInt64 = 0x800100
}

struct FocusChange: Equatable {
    var mode: FocusModeInfo?
    var on: Bool
}

struct FocusModeInfo: Equatable {
    var id: String
    var name: String
    var symbol: String

    static func info(for id: String) -> FocusModeInfo {
        switch id {
        case "com.apple.donotdisturb.mode.default": return .init(id: id, name: "Không làm phiền", symbol: "moon.fill")
        case "com.apple.sleep.sleep-mode": return .init(id: id, name: "Ngủ", symbol: "bed.double.fill")
        case "com.apple.focus.work": return .init(id: id, name: "Công việc", symbol: "briefcase.fill")
        case "com.apple.focus.personal-time": return .init(id: id, name: "Cá nhân", symbol: "person.fill")
        case "com.apple.donotdisturb.mode.driving": return .init(id: id, name: "Lái xe", symbol: "car.fill")
        case "com.apple.donotdisturb.mode.fitness": return .init(id: id, name: "Thể dục", symbol: "figure.run")
        case "com.apple.donotdisturb.mode.gaming": return .init(id: id, name: "Chơi game", symbol: "gamecontroller.fill")
        case "com.apple.focus.mindfulness": return .init(id: id, name: "Chánh niệm", symbol: "brain.head.profile")
        case "com.apple.focus.reading": return .init(id: id, name: "Đọc sách", symbol: "book.fill")
        case "com.apple.focus.reduce-interruptions": return .init(id: id, name: "Giảm gián đoạn", symbol: "moon.fill")
        default: return .init(id: id, name: "Focus", symbol: "moon.fill")
        }
    }
}
