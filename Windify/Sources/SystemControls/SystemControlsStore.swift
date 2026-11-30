import AppKit
import Observation

enum HUDKind: Equatable { case volume, brightness }

/// Âm lượng + độ sáng: đọc/chỉnh, nhận phím media (chặn HUD gốc) và báo để notch hiện thanh mức.
@MainActor @Observable
final class SystemControlsStore {
    private(set) var volume: Float = 0
    private(set) var muted = false
    private(set) var brightness: Float = 0
    private(set) var canControlVolume = false
    private(set) var canControlBrightness = false
    /// Mức đang hiện trên HUD.
    private(set) var hudKind: HUDKind = .volume

    @ObservationIgnored var onHUD: ((HUDKind) -> Void)?
    @ObservationIgnored private var tap: MediaKeyTap?
    @ObservationIgnored private var listener: AudioVolume.Listener?
    @ObservationIgnored private var lastSelfVolumeChange = Date.distantPast
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored var interceptKeys: () -> Bool = { UserDefaults.standard.bool(forKey: Preferences.Key.hudInterceptKeys) }

    func start() {
        refresh()
        listener = AudioVolume.Listener { [weak self] in self?.audioChanged() }
        startTapIfPossible()
        // Quyền Trợ năng có thể được cấp sau khi app đã chạy: thử lại mỗi 3 giây cho tới khi bật được.
        retry = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self else { return }
                if self.tap == nil { self.startTapIfPossible() }
                self.refreshAvailability()
            }
        }
    }

    func stop() { retry?.cancel(); tap?.stop(); tap = nil; listener = nil }

    private func refreshAvailability() {
        canControlVolume = AudioVolume.canSetVolume
        canControlBrightness = Brightness.isAvailable
    }

    /// Thử bật event tap (cần quyền Trợ năng); gọi lại được khi quyền vừa được cấp.
    func startTapIfPossible() {
        guard tap == nil || tap?.isRunning == false, interceptKeys(), AccessibilityPermission.isTrusted else { return }
        let t = MediaKeyTap { [weak self] key, isDown, fine in self?.handle(key: key, isDown: isDown, fine: fine) ?? false }
        if t.start() { tap = t }
    }

    func stopTap() { tap?.stop(); tap = nil }

    func refresh() {
        canControlVolume = AudioVolume.canSetVolume
        canControlBrightness = Brightness.isAvailable
        if let v = AudioVolume.volume() { volume = v }
        muted = AudioVolume.isMuted() ?? false
        if let b = Brightness.get() { brightness = b }
    }

    // MARK: Thanh trượt trong giao diện
    func setVolume(_ v: Float) {
        lastSelfVolumeChange = Date()
        if muted, v > 0 { AudioVolume.setMuted(false); muted = false }
        if AudioVolume.setVolume(v) { volume = v }
    }
    func setBrightness(_ v: Float) { if Brightness.set(v) { brightness = v } }

    // MARK: Phím
    /// true = đã xử lý và nuốt phím.
    func handle(key: MediaKey, isDown: Bool, fine: Bool) -> Bool {
        switch key {
        case .volumeUp, .volumeDown:
            guard canControlVolume || AudioVolume.canSetVolume else { return false }
            if isDown {
                let cur = AudioVolume.volume() ?? volume
                let next = LevelStep.next(current: cur, up: key == .volumeUp, fine: fine)
                setVolume(next)
                hudKind = .volume
                onHUD?(.volume)
            }
            return true
        case .mute:
            guard AudioVolume.canMute else { return false }
            if isDown {
                let now = !(AudioVolume.isMuted() ?? false)
                lastSelfVolumeChange = Date()
                AudioVolume.setMuted(now); muted = now
                hudKind = .volume
                onHUD?(.volume)
            }
            return true
        case .brightnessUp, .brightnessDown:
            guard Brightness.isAvailable else { return false }
            if isDown {
                let cur = Brightness.get() ?? brightness
                setBrightness(LevelStep.next(current: cur, up: key == .brightnessUp, fine: fine))
                hudKind = .brightness
                onHUD?(.brightness)
            }
            return true
        }
    }

    /// Âm lượng đổi từ nguồn khác (menu bar, tai nghe...) cũng hiện thanh mức.
    private func audioChanged() {
        let v = AudioVolume.volume() ?? volume
        let m = AudioVolume.isMuted() ?? false
        let selfCaused = Date().timeIntervalSince(lastSelfVolumeChange) < 0.4
        let changed = abs(v - volume) > 0.001 || m != muted
        volume = v; muted = m
        if changed, !selfCaused { hudKind = .volume; onHUD?(.volume) }
    }

    // MARK: Biểu tượng
    nonisolated static func volumeSymbol(level: Float, muted: Bool) -> String {
        if muted || level <= 0.001 { return "speaker.slash.fill" }
        switch level { case ..<0.34: return "speaker.wave.1.fill"; case ..<0.67: return "speaker.wave.2.fill"; default: return "speaker.wave.3.fill" }
    }
    nonisolated static func brightnessSymbol(level: Float) -> String { level < 0.35 ? "sun.min.fill" : "sun.max.fill" }
}
