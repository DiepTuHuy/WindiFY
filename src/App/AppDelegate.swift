import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var island: IslandController?
    private var menu: MenuBarController?
    private let settings = SettingsWindowController()
    private var model: IslandModel?
    private var defaultsObserver: NSObjectProtocol?
    private var clipboardStore: ClipboardStore?
    private var shelfStore: ShelfStore?
    private var clipboardMonitor: ClipboardMonitor?
    private var nowPlaying: NowPlayingStore?
    private var calendarStore: CalendarStore?
    private var timerEngine: TimerEngine?
    private var wakeObserver: NSObjectProtocol?
    private var lockScreen: LockScreenController?
    private var notificationStore: NotificationStore?
    private var systemControls: SystemControlsStore?
    private var modesStore: ModesStore?
    private var statStore: StatStore?
    private var musicGraceTask: Task<Void, Never>?

    /// Copy mã OTP thì hiện peek có mã.
    private func handleCapture(_ rec: ClipboardStore.Recorded) {
        guard rec.item.kind == .otp, let code = rec.item.detail,
              UserDefaults.standard.bool(forKey: Preferences.Key.otpPeekEnabled) else { return }
        model?.present(OTPActivity(code: code), for: 8)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Khi chạy dưới XCTest (app làm test host) thì không bật đảo/clipboard thật.
        if NSClassFromString("XCTestCase") != nil { return }
        NSApp.setActivationPolicy(.accessory)
        Preferences.register()

        let store = ClipboardStore(directory: ClipboardStore.defaultDirectory,
                                   maxItems: UserDefaults.standard.integer(forKey: Preferences.Key.clipboardMaxItems))
        // WINDIFY_PASTEBOARD: kiểm thử với một pasteboard riêng có tên, không đọc/ghi clipboard thật của người dùng.
        let pasteboard = ProcessInfo.processInfo.environment["WINDIFY_PASTEBOARD"].map { NSPasteboard(name: .init($0)) } ?? .general
        let monitor = ClipboardMonitor(store: store, pasteboard: pasteboard)
        monitor.start()
        self.clipboardStore = store; self.clipboardMonitor = monitor
        store.onCapture = { [weak self] rec in self?.handleCapture(rec) }
        // Đổi "tối đa N mục" trong Settings có hiệu lực ngay.
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self, weak store] _ in
            MainActor.assumeIsolated {
                let n = UserDefaults.standard.integer(forKey: Preferences.Key.clipboardMaxItems)
                if n > 0, store?.maxItems != n { store?.maxItems = n }
                if let engine = self?.timerEngine, !engine.isActive { engine.config = PomodoroConfig.fromPreferences() }
            }
        }

        let shelf = ShelfStore(directory: ShelfStore.defaultDirectory)
        self.shelfStore = shelf

        let shelfPage = ShelfPage(store: shelf)
        let nowPlaying = NowPlayingStore(adapter: MediaRemoteAdapter.locate(),
                                         lyricsService: LyricsService(directory: LyricsService.defaultDirectory))
        self.nowPlaying = nowPlaying
        let musicPage = MusicPage(store: nowPlaying)

        // Lịch (EventKit; WINDIFY_FAKE_CALENDAR dùng nguồn giả để thử mà không bật hộp thoại xin quyền) và hẹn giờ.
        let fakeCalendar = ProcessInfo.processInfo.environment["WINDIFY_FAKE_CALENDAR"] != nil
        let calendarStore = CalendarStore(provider: fakeCalendar ? FakeEventProvider(events: FakeEventProvider.sample()) : EKEventProvider())
        self.calendarStore = calendarStore
        let calendarPage = CalendarPage(store: calendarStore)
        let engine = TimerEngine()
        engine.config = PomodoroConfig.fromPreferences()
        self.timerEngine = engine
        let timerPage = TimerPage(engine: engine)
        let controls = SystemControlsStore()
        let modes = ModesStore()
        self.systemControls = controls; self.modesStore = modes
        let controlsPage = ControlsPage(controls: controls, modes: modes)
        let hud = LevelHUDActivity(controls: controls)
        let stat = StatStore()
        self.statStore = stat
        let statPage = StatPage(store: stat)
        let notifications = NotificationStore()
        self.notificationStore = notifications
        let notificationsPage = NotificationsPage(store: notifications)
        // Thứ tự tab (theo yêu cầu): Nhạc (trang mở mặc định), Chế độ, Hiệu năng, Khay, Đồng hồ | Lịch, Hẹn giờ, Thông báo, Clipboard cuối
        // cùng (ngay trước nút Cài đặt).
        WorldClock.migrateStoredZones()
        let model = IslandModel(pages: [musicPage, controlsPage, statPage, shelfPage, ClockPage(), calendarPage, timerPage, notificationsPage,
                                        ClipboardPage(store: store, monitor: monitor)], initialPageID: musicPage.id)
        model.isLeftMouseDown = { NSEvent.pressedMouseButtons & 1 != 0 }
        shelfPage.onDragOut = { [weak model] in model?.holdOpenWhileMouseDown() }
        model.dragPageID = "page.shelf"
        model.openSettings = { [weak self] in self?.settings.show() }
        self.model = model
        // Nhạc đang phát: peek ảnh bìa + thanh nhạc cạnh notch. Dừng thì giữ thêm vài giây (bấm tạm dừng rồi phát lại không bị nháy).
        nowPlaying.onPlayingChange = { [weak self, weak model] playing in
            guard let self, let model else { return }
            self.musicGraceTask?.cancel()
            if playing {
                if UserDefaults.standard.bool(forKey: Preferences.Key.musicPeekEnabled) { model.setLive(musicPage, true) }
            } else {
                self.musicGraceTask = Task { @MainActor in
                    try? await Task.sleep(for: .seconds(4))
                    guard !Task.isCancelled else { return }
                    model.setLive(musicPage, false)
                }
            }
        }
        calendarStore.onSoonChange = { [weak model] e in model?.setLive(calendarPage, e != nil) }
        calendarStore.start()
        engine.onActiveChange = { [weak model] active in model?.setLive(timerPage, active) }
        engine.onFinish = { [weak model] ev in
            guard let model else { return }
            let (title, detail) = Self.finishText(ev)
            let done = TimerDoneActivity(title: title, detail: detail)
            TimerSound.play()
            model.present(done, for: 10)
            if model.phase == .expanded { model.expand(showing: done) }   // đang mở trang khác thì vẫn phải thấy báo
        }
        // Sau khi máy ngủ, timer ngủ cùng nên phải kiểm tra lại ngay khi thức dậy.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak engine, weak calendarStore] _ in
            MainActor.assumeIsolated { engine?.checkFinish(); calendarStore?.refresh() }
        }
        if ProcessInfo.processInfo.environment["WINDIFY_FAKE_NOWPLAYING"] == nil { nowPlaying.start() }
        // Thanh âm lượng / độ sáng: mỗi lần bấm phím thì hiện lại (present cùng id sẽ gia hạn thời gian).
        controls.onHUD = { [weak model] _ in
            guard UserDefaults.standard.bool(forKey: Preferences.Key.hudEnabled) else { return }
            model?.present(hud, for: 1.5)
        }
        controls.start()
        modes.onActiveChange = { [weak model] active in model?.setLive(controlsPage, active) }
        let focusToast = FocusToastActivity()
        modes.onFocusChange = { [weak model] change in
            focusToast.state.change = change
            model?.present(focusToast, for: 2.2)
        }
        modes.start()
        // Cắm / rút sạc / đầy pin: viền sáng quanh đảo + viên thuốc "Đang sạc · 66%" bên dưới.
        let powerPeek = PowerPeekActivity()
        stat.onPowerEvent = { [weak model] event, info in
            guard UserDefaults.standard.bool(forKey: Preferences.Key.powerToastEnabled), let model else { return }
            let fx = ChargeEffect(event: event, percent: info.percent)
            powerPeek.state.effect = fx
            model.present(powerPeek, for: 3.4)       // đảo dãn dọc xuống dưới notch, hiện "Đang sạc · 66%"
            model.showCharge(fx)                     // vệt sáng chạy một lượt quanh viền
        }
        stat.start()
        notifications.onNew = { [weak model] item in
            guard let model else { return }
            let a = NotificationActivity(item: item)
            a.onOpen = { [weak model] in model?.setReplyHold(false); NotificationStore.open(appNamed: item.appName); model?.collapse() }
            if item.canReply {
                a.onReply = { [weak notifications] text in await notifications?.reply(to: item, text: text) ?? .failed("Không gửi được") }
                a.setHold = { [weak model] on in model?.setReplyHold(on) }
                a.onFinished = { [weak model] in model?.setReplyHold(false); model?.collapse() }
            }
            model.presentExpanded(a, for: 5.5)
        }
        model.onExpandedEnded = { [weak notifications] id in if id == "notif.current" { notifications?.dismissShownBanners() } }
        notifications.start()
        // Chưa có quyền Trợ năng thì không đọc được thông báo nào cả: nhắc một lần ngay trên notch để khỏi phải đoán.
        Task { @MainActor [weak model, weak notifications] in
            try? await Task.sleep(for: .seconds(3))
            guard let model, let notifications, !notifications.trusted,
                  UserDefaults.standard.bool(forKey: Preferences.Key.notificationsEnabled) else { return }
            model.presentExpanded(DemoActivity(id: "notif.permission", priority: 85, symbol: "hand.raised.fill",
                                       title: "Cần quyền Trợ năng để nhận thông báo",
                                       detail: "Menu bar ▸ \"Thông báo: CHƯA có quyền\" hoặc tab chuông"), for: 9)
        }
        let lock = LockScreenController(nowPlaying: nowPlaying, calendar: calendarStore)
        self.lockScreen = lock
        lock.start()
        let island = IslandController(model: model)
        island.start()
        self.island = island
        menu = MenuBarController(model: model,
                                 openSettings: { [weak self] in self?.settings.show() },
                                 clearClipboard: { [weak self] in self?.clipboardStore?.clearUnpinned() },
                                 clearShelf: { [weak self] in self?.shelfStore?.clear() },
                                 restoreNotificationCenter: { [weak notifications] in notifications?.restoreNotificationCenter() },
                                 toggleLockPreview: { [weak lock] in
                                     guard let lock else { return }
                                     if lock.isShown { lock.hide() } else { lock.show(autoHideAfter: 60) }
                                 })
        menu?.isKeyboardLocked = { [weak modes] in modes?.keyboardLocked ?? false }
        menu?.unlockKeyboard = { [weak modes] in modes?.setKeyboardLock(false) }
        DebugHooks.install(model: model, nowPlaying: nowPlaying, timer: engine, lock: lock, notifications: notifications, controls: controls, modes: modes, stat: stat) { [weak island] in island?.snapshot(to: $0) }
        Debug.startHeartbeat()
        Debug.log("Windify đã chạy")
    }

    private static func finishText(_ ev: TimerFinish) -> (String, String) {
        guard ev.mode == .pomodoro, let next = ev.next else { return ("Hết giờ", "Hẹn giờ đã kết thúc") }
        let mins = Int((ev.nextDuration / 60).rounded())
        switch ev.finished {
        case .focus:
            return ("Hết phiên tập trung", "\(TimerFormat.phaseName(next)) \(mins) phút\(ev.nextStarted ? " (đã tự bắt đầu)" : "")")
        case .shortBreak, .longBreak:
            return ("Hết giờ nghỉ", "Vào phiên tập trung \(mins) phút\(ev.nextStarted ? " (đã tự bắt đầu)" : "")")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        nowPlaying?.stop(); systemControls?.stop(); modesStore?.stop(); statStore?.stop(); notificationStore?.stop(); calendarStore?.stop(); lockScreen?.stop(); clipboardMonitor?.stop(); clipboardStore?.flush(); shelfStore?.flush(); island?.stop()
    }
}
