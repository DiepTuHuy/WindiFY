import AppKit
import Observation
import IOKit.pwr_mgt

/// Các "chế độ" của máy: Focus, giữ máy thức, giao diện tối, ngủ, tắt màn hình.
/// Chế độ đang bật (Focus, giữ máy thức) hiện biểu tượng trên notch; tắt hết thì notch thu lại.
@MainActor @Observable
final class ModesStore {
    private(set) var keepAwake = false
    private(set) var keepAwakeUntil: Date?
    private(set) var focusMode: String?
    var focusOn: Bool { focusMode != nil }
    var focusInfo: FocusModeInfo? { focusMode.map(FocusModeInfo.info(for:)) }
    private(set) var darkMode = false
    private(set) var message: String?

    var isAnyActive: Bool { keepAwake || focusOn }
    @ObservationIgnored var onActiveChange: ((Bool) -> Void)?
    @ObservationIgnored var onFocusChange: ((FocusChange) -> Void)?
    @ObservationIgnored private let focusMonitor = FocusMonitor()

    @ObservationIgnored private var assertions: [IOPMAssertionID] = []
    @ObservationIgnored private var awakeTask: Task<Void, Never>?
    @ObservationIgnored private var themeObserver: NSObjectProtocol?

    private static let focusKey = "focusMode"

    init() {
        focusMode = UserDefaults.standard.string(forKey: Self.focusKey)
        darkMode = Self.systemIsDark()
    }

    func start() {
        themeObserver = DistributedNotificationCenter.default().addObserver(forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.darkMode = Self.systemIsDark() }
        }
        if focusOn { onActiveChange?(true) }
        // Đồng bộ trạng thái thật rồi lắng nghe thay đổi (F6, Control Center, lịch tự động...). Lần đồng bộ đầu không báo toast.
        var first = true
        focusMonitor.start { [weak self] id in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.applyFocus(id, announce: !first); first = false }
            }
        }
    }

    func stop() { focusMonitor.stop(); releaseAssertions(); if let o = themeObserver { DistributedNotificationCenter.default().removeObserver(o) } }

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

    // MARK: Giao diện tối
    nonisolated static func systemIsDark() -> Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    func toggleDarkMode() {
        typealias Fn = @convention(c) (Bool) -> Void
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let s = dlsym(h, "SLSSetAppearanceThemeLegacy") else { message = "Không đổi được giao diện"; return }
        unsafeBitCast(s, to: Fn.self)(!darkMode)
        darkMode.toggle()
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
