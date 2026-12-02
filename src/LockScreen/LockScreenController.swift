import AppKit
import SwiftUI

/// Cửa sổ nổi trên màn hình khóa: không bao giờ thành cửa sổ chính/khóa, nhận chuột lần đầu bấm.
final class LockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = SkyLightSpace.windowLevel
        canBecomeVisibleWithoutLogin = true      // bắt buộc để hiện khi chưa đăng nhập (xem spike S2)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }
}

/// Điều khiển lớp phủ màn hình khóa: thẻ nhạc và chế độ nghệ thuật.
/// Hiện khi nhận `com.apple.screenIsLocked`, ẩn khi `screenIsUnlocked`. Mỗi lần khóa tạo cửa sổ mới (đúng đường đã chạy ở spike S2).
@MainActor
final class LockScreenController {
    let model = LockScreenModel()
    private let nowPlaying: NowPlayingStore
    private let calendar: CalendarStore

    private var musicPanel: LockPanel?
    private var artworkPanel: LockPanel?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var cleanupTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var autoHideTask: Task<Void, Never>?
    private var artworkTimeout: Task<Void, Never>?
    private(set) var isShown = false
    private var debugInvisible = false

    static let musicSize = CGSize(width: 500, height: 150)
    private var defaults: UserDefaults { .standard }

    init(nowPlaying: NowPlayingStore, calendar: CalendarStore) {
        self.nowPlaying = nowPlaying
        self.calendar = calendar
        model.onArtworkModeChange = { [weak self] on in self?.artworkChanged(on) }
    }

    // MARK: Khởi động
    func start() {
        let dnc = DistributedNotificationCenter.default()
        observers.append((dnc, dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { Debug.log("khóa màn hình: máy ĐÃ KHÓA"); self?.lockHappened() }
        }))
        observers.append((dnc, dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { Debug.log("khóa màn hình: máy ĐÃ MỞ KHÓA"); self?.hide() }
        }))
        // Màn hình ngủ: thoát chế độ nghệ thuật để lần thức dậy sau thấy ô mật khẩu, TRỪ khi nhạc đang phát (người dùng đã chủ động phóng to,
        // nhạc lặp thì màn hình vẫn nên ở đó); nhạc dừng thì mới thu về như trước.
        let ws = NSWorkspace.shared.notificationCenter
        observers.append((ws, ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !Self.shouldKeepArtworkAcrossSleep(isPlaying: self.nowPlaying.isPlaying) else { return }
                self.model.setArtworkMode(false)
            }
        }))
        let nc = NotificationCenter.default
        observers.append((nc, nc.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }))
        if Self.sessionIsLocked() { lockHappened() }   // app khởi động khi máy đang khóa
    }

    func stop() {
        for (c, o) in observers { c.removeObserver(o) }
        observers = []
        closePanels()
    }

    static func sessionIsLocked() -> Bool {
        let d = CGSessionCopyCurrentDictionary() as? [String: Any]
        return (d?["CGSSessionScreenIsLocked"] as? Bool) == true
    }

    private func lockHappened() {
        guard defaults.bool(forKey: Preferences.Key.lockEnabled) else { return }
        show()
    }

    // MARK: Hiện / ẩn
    /// `autoHideAfter`: dùng cho chế độ xem thử khi máy chưa khóa. `invisible`: chỉ để chụp ảnh debug.
    func show(autoHideAfter: TimeInterval? = nil, invisible: Bool = false) {
        guard SkyLightSpace.shared.isAvailable, let screen = NotchGeometry.notchScreen() ?? NSScreen.main else { return }
        cleanupTask?.cancel(); autoHideTask?.cancel()
        if isShown { closePanels() }
        isShown = true
        debugInvisible = invisible
        model.setArtworkMode(false)

        var windows: [NSWindow] = []
        if defaults.bool(forKey: Preferences.Key.lockMusicEnabled) {
            musicPanel = makePanel(size: Self.musicSize, rootView: AnyView(LockMusicCard(model: model, store: nowPlaying)))
            windows.append(musicPanel!)
        }
        reposition(on: screen)
        for w in windows { w.alphaValue = invisible ? 0 : 1; w.orderFrontRegardless() }
        SkyLightSpace.shared.attach(windows)
        Debug.log("khóa màn hình: hiện lớp phủ (\(windows.count) thẻ) trên màn hình \(screen.frame)")
        // Bật cờ hiện ở vòng lặp sau để SwiftUI chạy hiệu ứng nổi lên.
        DispatchQueue.main.async { [weak self] in self?.model.visible = true }
        tickTask?.cancel()
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.updateInteractivity()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        if let autoHideAfter {
            autoHideTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(autoHideAfter))
                guard !Task.isCancelled else { return }
                self?.hide()
            }
        }
    }

    func hide() {
        autoHideTask?.cancel(); tickTask?.cancel(); artworkTimeout?.cancel()
        guard isShown else { return }
        model.visible = false
        model.setArtworkMode(false)
        cleanupTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled, let self else { return }
            self.closePanels()
            self.isShown = false
            Debug.log("khóa màn hình: đã ẩn lớp phủ")
        }
    }

    /// Màn hình ngủ khi nhạc đang phát thì giữ chế độ ảnh bìa (thuần hàm để kiểm thử).
    nonisolated static func shouldKeepArtworkAcrossSleep(isPlaying: Bool) -> Bool { isPlaying }

    var isPreviewing: Bool { isShown && !Self.sessionIsLocked() }

    private func closePanels() {
        for p in [musicPanel, artworkPanel] { p?.orderOut(nil); p?.close() }
        musicPanel = nil; artworkPanel = nil
    }

    private func makePanel(size: CGSize, rootView: AnyView) -> LockPanel {
        let panel = LockPanel(frame: CGRect(origin: .zero, size: size))
        let host = FirstMouseHostingView(rootView: rootView)
        host.frame = CGRect(origin: .zero, size: size)
        panel.contentView = host
        return panel
    }

    // MARK: Chế độ nghệ thuật
    private func artworkChanged(_ on: Bool) {
        artworkTimeout?.cancel()
        guard isShown, let screen = NotchGeometry.notchScreen() ?? NSScreen.main else { return }
        if on {
            guard nowPlaying.info != nil else { model.setArtworkMode(false); return }
            // Khung thẻ nhạc và ô ảnh nhỏ trên đó, đổi sang tọa độ panel toàn màn hình (gốc trên-trái), để nở ra từ đúng chỗ đó.
            let f = screen.frame
            let card = musicPanel.map { $0.frame.insetBy(dx: 20, dy: 22) } ?? CGRect(x: f.midX - 230, y: f.minY + f.height * 0.2 - 53, width: 460, height: 106)
            let fromCard = CGRect(x: card.minX - f.minX, y: f.maxY - card.maxY, width: card.width, height: card.height)
            let fromArt = CGRect(x: fromCard.minX + 16, y: fromCard.midY - 37, width: 74, height: 74)
            let p = makePanel(size: f.size, rootView: AnyView(LockArtworkView(model: model, store: nowPlaying, fromCard: fromCard, fromArt: fromArt)))
            p.setFrame(screen.frame, display: true)
            p.alphaValue = debugInvisible ? 0 : 1
            p.orderFrontRegardless()
            SkyLightSpace.shared.attach([p])
            artworkPanel = p
            Debug.log("khóa màn hình: vào chế độ nghệ thuật")
            // KHÔNG còn tự thoát sau 3 phút: người dùng đã chủ động phóng to (nhạc lặp lâu) thì giữ nguyên. Lối thoát: nút X, mở khóa, hoặc màn hình ngủ
            // khi không còn nhạc phát; nút X luôn có ở góc trên phải. Nếu có trục trặc vẫn thoát được bằng menu bar "Xem thử màn hình khóa".
        } else {
            let p = artworkPanel
            artworkPanel = nil
            Debug.log("khóa màn hình: thoát chế độ nghệ thuật")
            Task { @MainActor in
                // Chờ lò xo thu về xong rồi mới gỡ cửa sổ (trước đây gỡ ở 0,6s khi lò xo còn đang chạy: bị cắt cụt giữa chừng, nhìn như giật).
                try? await Task.sleep(for: .milliseconds(Int(LockArtworkView.closeDuration * 1000)))
                p?.orderOut(nil); p?.close()
            }
        }
    }

    // MARK: Vị trí & tương tác
    private func reposition(on screen: NSScreen? = nil) {
        guard let screen = screen ?? NotchGeometry.notchScreen() ?? NSScreen.main else { return }
        place(musicPanel, y: defaults.double(forKey: Preferences.Key.lockMusicY), on: screen)
    }

    private func place(_ panel: LockPanel?, y fraction: Double, on screen: NSScreen) {
        guard let panel else { return }
        let f = screen.frame
        let size = panel.frame.size
        let centerY = f.maxY - CGFloat(min(max(fraction, 0.05), 0.95)) * f.height
        let originY = min(max(centerY - size.height / 2, f.minY), f.maxY - size.height)
        panel.setFrameOrigin(CGPoint(x: f.midX - size.width / 2, y: originY))
    }

    /// Thẻ nhạc chỉ nhận chuột khi đang có nhạc, để vùng trong suốt không chặn thứ gì trên màn hình khóa.
    private func updateInteractivity() {
        musicPanel?.ignoresMouseEvents = nowPlaying.info == nil
    }

    // MARK: Debug
    /// Lưu ảnh từng thẻ ra PNG (không cần quyền Screen Recording; kính Liquid Glass không hiện trong ảnh này).
    func snapshots(to dir: URL) {
        for (name, p) in [("lock-music", musicPanel), ("lock-artwork", artworkPanel)] {
            guard let host = p?.contentView, let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
            host.cacheDisplay(in: host.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: dir.appendingPathComponent("\(name).png")) }
        }
    }
}
