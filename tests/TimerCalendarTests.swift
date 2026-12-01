import XCTest
@testable import Windify

@MainActor
final class TimerEngineTests: XCTestCase {
    private var t = Date(timeIntervalSince1970: 1_000_000)
    private func make() -> TimerEngine {
        let e = TimerEngine()
        e.autoSchedule = false
        e.now = { [unowned self] in self.t }
        return e
    }

    func testCountdownRunsAndFinishesExactlyOnce() {
        let e = make(); e.setCountdown(60)
        var finishes: [TimerFinish] = []; e.onFinish = { finishes.append($0) }
        var active: [Bool] = []; e.onActiveChange = { active.append($0) }
        e.start()
        t += 30
        XCTAssertEqual(e.remaining(at: t), 30, accuracy: 0.001)
        XCTAssertEqual(e.progress(at: t), 0.5, accuracy: 0.001)
        e.checkFinish(); XCTAssertTrue(finishes.isEmpty)
        t += 31
        e.checkFinish(); e.checkFinish()
        XCTAssertEqual(finishes.count, 1)
        XCTAssertEqual(e.state, .idle)
        XCTAssertEqual(active, [true, false])
    }

    func testPauseKeepsRemainingAndResumeContinues() {
        let e = make(); e.setCountdown(100); e.start()
        t += 40; e.pause()
        XCTAssertEqual(e.state, .paused(remaining: 60))
        t += 1000                      // lâu tới đâu cũng không trôi khi đang tạm dừng
        XCTAssertEqual(e.remaining(at: t), 60, accuracy: 0.001)
        e.start(); t += 59
        XCTAssertEqual(e.remaining(at: t), 1, accuracy: 0.001)
    }

    func testWakeAfterSleepFinishesLate() {
        let e = make(); e.setCountdown(60)
        var n = 0; e.onFinish = { _ in n += 1 }
        e.start(); t += 3600           // máy ngủ một giờ
        e.checkFinish()
        XCTAssertEqual(n, 1)
    }

    func testPomodoroCyclesAndLongBreak() {
        let e = make(); e.setMode(.pomodoro)
        e.config = PomodoroConfig(focus: 10, shortBreak: 5, longBreak: 8, cyclesBeforeLong: 2, autoStartNext: true)
        var events: [TimerFinish] = []; e.onFinish = { events.append($0) }
        e.start()
        t += 10; e.checkFinish()       // xong tập trung #1 → nghỉ ngắn, tự chạy
        XCTAssertEqual(e.phase, .shortBreak); XCTAssertTrue(e.isRunning)
        XCTAssertEqual(e.remaining(at: t), 5, accuracy: 0.001)
        t += 5; e.checkFinish()        // → tập trung #2
        XCTAssertEqual(e.phase, .focus)
        t += 10; e.checkFinish()       // xong #2 → nghỉ dài
        XCTAssertEqual(e.phase, .longBreak)
        XCTAssertEqual(e.cycleProgress, 2)
        XCTAssertEqual(events.map(\.finished), [.focus, .shortBreak, .focus])
        XCTAssertEqual(events.last?.next, .longBreak)
        t += 8; e.checkFinish()
        XCTAssertEqual(e.phase, .focus); XCTAssertEqual(e.cycleProgress, 0)
    }

    func testPomodoroWithoutAutoStartStopsAfterPhase() {
        let e = make(); e.setMode(.pomodoro)
        e.config = PomodoroConfig(focus: 10, shortBreak: 5, longBreak: 8, cyclesBeforeLong: 4, autoStartNext: false)
        var active: [Bool] = []; e.onActiveChange = { active.append($0) }
        e.start(); t += 10; e.checkFinish()
        XCTAssertEqual(e.state, .idle); XCTAssertEqual(e.phase, .shortBreak)
        XCTAssertEqual(e.plannedDuration, 5)
        XCTAssertEqual(active, [true, false])
    }

    func testModeLockedWhileActiveAndSkipAndReset() {
        let e = make(); e.setCountdown(60); e.start()
        e.setMode(.pomodoro); XCTAssertEqual(e.mode, .countdown)
        e.setCountdown(5); XCTAssertEqual(e.countdownDuration, 60)
        e.reset(); XCTAssertEqual(e.state, .idle)
        e.setMode(.pomodoro); e.start(); e.skip()
        XCTAssertEqual(e.phase, .shortBreak); XCTAssertEqual(e.state, .idle); XCTAssertEqual(e.completedFocus, 0)
    }

    func testFormat() {
        XCTAssertEqual(TimerFormat.clock(300), "05:00")
        XCTAssertEqual(TimerFormat.clock(0.2), "00:01")     // làm tròn lên
        XCTAssertEqual(TimerFormat.clock(3725), "1:02:05")
        XCTAssertEqual(TimerFormat.clock(-4), "00:00")
    }
}

final class WorldClockTests: XCTestCase {
    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    func testOffsetsAndDayRollover() {
        let hcm = TimeZone(identifier: "Asia/Ho_Chi_Minh")!      // UTC+7
        let loc = Locale(identifier: "en_US_POSIX")
        let d = date("2026-11-30T20:00:00Z")                     // 03:00 ngày 1/12 ở HCM
        let tokyo = WorldClock.row(zoneID: "Asia/Tokyo", at: d, local: hcm, locale: loc)!
        XCTAssertEqual(tokyo.time, "05:00"); XCTAssertEqual(tokyo.difference, "+2h"); XCTAssertEqual(tokyo.dayOffset, 0)
        let ny = WorldClock.row(zoneID: "America/New_York", at: d, local: hcm, locale: loc)!
        XCTAssertEqual(ny.time, "15:00"); XCTAssertEqual(ny.difference, "-12h"); XCTAssertEqual(ny.dayOffset, -1)
        let delhi = WorldClock.row(zoneID: "Asia/Kolkata", at: d, local: hcm, locale: loc)!
        XCTAssertEqual(delhi.difference, "-1h30")
    }

    func testDaylightSavingUsesDateOfDisplay() {
        let hcm = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        let loc = Locale(identifier: "en_US_POSIX")
        let winter = WorldClock.row(zoneID: "Europe/London", at: date("2026-01-15T12:00:00Z"), local: hcm, locale: loc)!
        let summer = WorldClock.row(zoneID: "Europe/London", at: date("2026-07-15T12:00:00Z"), local: hcm, locale: loc)!
        XCTAssertEqual(winter.difference, "-7h"); XCTAssertEqual(summer.difference, "-6h")
    }

    func testDecodeIgnoresUnknownZones() {
        XCTAssertEqual(WorldClock.decode("Asia/Tokyo, Nowhere/Land ,Europe/Paris"), ["Asia/Tokyo", "Europe/Paris"])
        XCTAssertEqual(WorldClock.city("America/Los_Angeles"), "San Francisco")   // tên hiển thị thay cho Los Angeles
        XCTAssertEqual(WorldClock.city("America/Chicago"), "Chicago")
    }
}

final class CalendarLogicTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian); c.firstWeekday = 2; c.timeZone = TimeZone(identifier: "UTC")!; return c
    }()
    private func d(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
    private func ev(_ id: String, _ s: Date, _ e: Date, allDay: Bool = false) -> CalEvent {
        CalEvent(id: id, title: id, start: s, end: e, isAllDay: allDay, color: [1, 0, 0], calendarName: "c")
    }

    func testMonthGridStartsOnFirstWeekday() {
        let days = MonthGrid.days(of: d("2026-11-15T00:00:00Z"), calendar: cal)   // 1/11/2026 là Chủ nhật
        XCTAssertEqual(days.count, 42)
        XCTAssertEqual(days[0].day, 26)               // Thứ hai 26/10
        XCTAssertFalse(days[0].inMonth)
        XCTAssertEqual(days[6].day, 1); XCTAssertTrue(days[6].inMonth)
        XCTAssertEqual(days.filter(\.inMonth).count, 30)
        cal.firstWeekday = 1
        XCTAssertEqual(MonthGrid.days(of: d("2026-11-15T00:00:00Z"), calendar: cal)[0].day, 1)
    }

    func testUpcomingSkipsFinishedAndSorts() {
        let now = d("2026-11-30T10:00:00Z")
        let list = [ev("past", now - 7200, now - 3600), ev("later", now + 7200, now + 9000),
                    ev("ongoing", now - 600, now + 600), ev("soon", now + 300, now + 900)]
        XCTAssertEqual(EventFormatting.upcoming(list, now: now, limit: 10).map(\.id), ["ongoing", "soon", "later"])
        XCTAssertEqual(EventFormatting.upcoming(list, now: now, limit: 1).count, 1)
    }

    func testGroupingLabels() {
        let now = d("2026-11-30T10:00:00Z")
        let g = EventFormatting.group([ev("a", now + 3600, now + 7200), ev("b", now + 86400, now + 90000),
                                       ev("c", now - 86400, now + 600)], now: now, calendar: cal, locale: Locale(identifier: "en_US_POSIX"))
        XCTAssertEqual(g.map(\.label), ["Hôm nay", "Ngày mai"])
        XCTAssertEqual(g[0].events.map(\.id), ["a", "c"])    // sự kiện kéo dài từ hôm qua vẫn nằm ở "Hôm nay"
    }

    func testTimeAndUntilText() {
        let now = d("2026-11-30T10:00:00Z")
        XCTAssertEqual(EventFormatting.timeText(ev("x", now - 60, now + 60), now: now), "Đang diễn ra")
        XCTAssertEqual(EventFormatting.timeText(ev("x", now, now, allDay: true), now: now), "Cả ngày")
        XCTAssertEqual(EventFormatting.untilText(now + 12 * 60, now: now), "12 phút")
        XCTAssertEqual(EventFormatting.untilText(now + 65 * 60, now: now), "1 giờ 5 phút")
        XCTAssertNil(EventFormatting.untilText(now - 1, now: now))
    }

    @MainActor func testStoreQueriesWithFakeProvider() async {
        let now = d("2026-11-30T10:00:00Z")
        let provider = FakeEventProvider(events: [ev("soon", now + 300, now + 900), ev("far", now + 3 * 3600, now + 4 * 3600),
                                                  ev("allday", cal.startOfDay(for: now), cal.startOfDay(for: now) + 86399, allDay: true)])
        let store = CalendarStore(provider: provider, calendar: cal)
        store.now = { now }
        store.peekEnabled = { true }; store.leadMinutes = { 10 }
        var soon: [String?] = []
        store.onSoonChange = { soon.append($0?.id) }
        store.refresh()
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(store.events.count, 3)
        XCTAssertEqual(store.soonEvent(now: now, within: 10)?.id, "soon")
        XCTAssertNil(store.soonEvent(now: now, within: 2))
        XCTAssertEqual(store.nextEvent(now: now)?.id, "soon")        // sự kiện cả ngày không tính là "kế tiếp"
        XCTAssertTrue(store.daysWithEvents().contains(cal.startOfDay(for: now)))
        XCTAssertEqual(soon, ["soon"])
    }

    @MainActor func testDeniedAccessYieldsNoEvents() async {
        let store = CalendarStore(provider: FakeEventProvider(access: .denied, events: [ev("x", .now, .now + 60)]), calendar: cal)
        store.refresh()
        XCTAssertEqual(store.access, .denied); XCTAssertTrue(store.events.isEmpty)
    }
}

@MainActor
final class HeaderLayoutTests: XCTestCase {
    func testTabsFitBesideNotchForEveryPageCount() {
        for n in 1...8 {
            let pages = (0..<n).map { DemoActivity(id: "p\($0)", title: "t", detail: "") as any IslandActivity }
            let m = IslandModel(pages: pages)
            XCTAssertEqual(m.leftTabs.count + m.rightTabs.count, n)
            // Mỗi bên notch phải đủ chỗ cho số tab (và nút cài đặt) của bên đó.
            let perSide = (m.minContentWidth - m.notch.width) / 2
            let need = { (items: Int) in IslandModel.headerInset + CGFloat(items) * IslandModel.tabWidth + CGFloat(max(0, items - 1)) * IslandModel.tabSpacing }
            XCTAssertGreaterThanOrEqual(perSide, need(m.leftTabs.count))
            XCTAssertGreaterThanOrEqual(perSide, need(m.rightTabs.count + 1))
        }
    }

    func testSixPagesFitInsidePanel() {
        let pages = (0..<6).map { DemoActivity(id: "p\($0)", title: "t", detail: "") as any IslandActivity }
        let m = IslandModel(pages: pages)
        m.expand()
        XCTAssertGreaterThanOrEqual(m.size.width - 2 * m.topRadius, m.minContentWidth)
        XCTAssertLessThanOrEqual(m.size.width, m.maxSize.width)
    }
}

@MainActor
final class NotificationTests: XCTestCase {
    func testHidePolicyHoldsThenReleases() {
        var p = BannerHidePolicy(hold: 10)
        let t0 = Date(timeIntervalSince1970: 1000)
        XCTAssertFalse(p.shouldHide(at: t0))
        p.sawNewBanner(at: t0)
        XCTAssertTrue(p.shouldHide(at: t0 + 9))
        p.sawNewBanner(at: t0 + 8)                      // banner mới gia hạn thêm
        XCTAssertTrue(p.shouldHide(at: t0 + 17))
        XCTAssertFalse(p.shouldHide(at: t0 + 19))
        p.sawNewBanner(at: t0 + 20); p.release()
        XCTAssertFalse(p.shouldHide(at: t0 + 21))      // mở Trung tâm thông báo thì thả ngay
    }

    func testBannerMatcherAcceptsAnyIdentifierFormat() {
        XCTAssertTrue(BannerMatcher.isBanner(id: "6b0d994abf048191b46f24a96b6ff883", description: "ChatGPT, Xong", hasTitle: true, hasBody: true))   // ChatGPT
        XCTAssertTrue(BannerMatcher.isBanner(id: "1883292188555623551", description: "Gmail, x", hasTitle: true, hasBody: false))             // chỉ có tiêu đề
        XCTAssertTrue(BannerMatcher.isBanner(id: "BedtimeReminderIdentifier_2026-11-30_15:14", description: "Health, x", hasTitle: false, hasBody: true))
        XCTAssertFalse(BannerMatcher.isBanner(id: "", description: "x", hasTitle: true, hasBody: true))
        XCTAssertFalse(BannerMatcher.isBanner(id: "AXNotificationListItems", description: nil, hasTitle: true, hasBody: true))
        XCTAssertFalse(BannerMatcher.isBanner(id: "abc", description: "Calendar", hasTitle: false, hasBody: false))
        XCTAssertNotEqual(BannerMatcher.dedupeKey(id: "a", title: "1", subtitle: "", body: ""), BannerMatcher.dedupeKey(id: "a", title: "2", subtitle: "", body: ""))
    }

    func testAppNameFromDescription() {
        XCTAssertEqual(BannerText.appName(fromDescription: "Messages, Lan, Tối nay ăn cơm"), "Messages")
        XCTAssertEqual(BannerText.appName(fromDescription: ""), "Thông báo")
    }

    func testStoreDedupesTrimsAndNotifies() {
        let s = NotificationStore()
        var got: [String] = []
        s.onNew = { got.append($0.id) }
        s.receive(RawNotification(id: "a", appName: "X", title: "t", subtitle: "s", body: "b"))
        s.receive(RawNotification(id: "a", appName: "X", title: "t", subtitle: "s", body: "b"))
        XCTAssertEqual(s.items.count, 1); XCTAssertEqual(got, ["a"])
        XCTAssertEqual(s.items[0].headline, "t · s")
        for i in 0..<40 { s.receive(RawNotification(id: "n\(i)", appName: "X", title: "", subtitle: "", body: "")) }
        XCTAssertEqual(s.items.count, NotificationStore.maxItems)
        XCTAssertEqual(s.items.first?.id, "n39")        // mới nhất ở đầu
    }

    func testPresentExpandedOpensAndSettles() async {
        let m = IslandModel(pages: [DemoActivity(id: "p0", title: "0", detail: ""), DemoActivity(id: "p1", title: "1", detail: "")])
        let item = NotifItem(id: "x", appName: "Messages", title: "Lan", subtitle: "", body: "hi", date: .now)
        m.presentExpanded(NotificationActivity(item: item), for: 0.1)
        XCTAssertEqual(m.phase, .expanded)
        XCTAssertEqual(m.expandedActivity?.id, "notif.current")
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(m.phase, .closed)                // không hover thì thu về
        XCTAssertTrue(m.center.isEmpty)
    }

    func testPresentExpandedWaitsWhilePointerInside() async {
        let m = IslandModel(pages: [DemoActivity(id: "p0", title: "0", detail: "")])
        m.timing = { IslandTiming(hoverEnabled: true, openDelay: 0, closeDelay: 0.05, transient: 1) }
        m.presentExpanded(NotificationActivity(item: NotifItem(id: "y", appName: "A", title: "t", subtitle: "", body: "", date: .now)), for: 0.1)
        m.setPointerInside(true)
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(m.expandedActivity?.id, "notif.current")   // đang hover thì chưa gỡ
    }
}

final class SystemControlsTests: XCTestCase {
    func testLevelStepSnapsToSixteenths() {
        XCTAssertEqual(LevelStep.next(current: 0.63, up: true, fine: false), 11.0 / 16, accuracy: 0.0001)
        XCTAssertEqual(LevelStep.next(current: 0.63, up: false, fine: false), 10.0 / 16, accuracy: 0.0001)
        XCTAssertEqual(LevelStep.next(current: 0.625, up: true, fine: false), 11.0 / 16, accuracy: 0.0001)   // đang đúng nấc thì nhảy sang nấc kế
        XCTAssertEqual(LevelStep.next(current: 0.625, up: false, fine: false), 9.0 / 16, accuracy: 0.0001)
        XCTAssertEqual(LevelStep.next(current: 1, up: true, fine: false), 1)
        XCTAssertEqual(LevelStep.next(current: 0, up: false, fine: false), 0)
        XCTAssertEqual(LevelStep.next(current: 0.5, up: true, fine: true), 33.0 / 64, accuracy: 0.0001)
    }

    func testSymbols() {
        XCTAssertEqual(SystemControlsStore.volumeSymbol(level: 0.5, muted: true), "speaker.slash.fill")
        XCTAssertEqual(SystemControlsStore.volumeSymbol(level: 0, muted: false), "speaker.slash.fill")
        XCTAssertEqual(SystemControlsStore.volumeSymbol(level: 0.2, muted: false), "speaker.wave.1.fill")
        XCTAssertEqual(SystemControlsStore.volumeSymbol(level: 0.9, muted: false), "speaker.wave.3.fill")
    }

    func testFocusLogParsing() {
        let on = "2026-11-30 23:41:50.605 Df donotdisturbd[44023:329fdc] [com.apple.donotdisturb:ServiceProvider] Delivering active mode update: pid=34440, activeModeIdentifier=com.apple.donotdisturb.mode.default, connection=<BSXPC>"
        let off = "2026-11-30 23:41:52.307 Df donotdisturbd[44023:329fdf] [com.apple.donotdisturb:ServiceProvider] Delivering active mode update: pid=34440, activeModeIdentifier=(null), connection=<BSXPC>"
        XCTAssertEqual(FocusMonitor.parse(line: on), .some("com.apple.donotdisturb.mode.default"))
        XCTAssertEqual(FocusMonitor.parse(line: off), .some(nil))
        XCTAssertNil(FocusMonitor.parse(line: "chuyện khác hoàn toàn"))
    }

    func testFocusModeNames() {
        XCTAssertEqual(FocusModeInfo.info(for: "com.apple.donotdisturb.mode.default").symbol, "moon.fill")
        XCTAssertEqual(FocusModeInfo.info(for: "com.apple.sleep.sleep-mode").symbol, "bed.double.fill")
        XCTAssertEqual(FocusModeInfo.info(for: "x.unknown").name, "Focus")
    }

    @MainActor func testApplyFocusAnnouncesChangesOnly() {
        let m = ModesStore(mic: .inert)
        m.applyFocus(nil, announce: false)
        var changes: [FocusChange] = []; var actives: [Bool] = []
        m.onFocusChange = { changes.append($0) }; m.onActiveChange = { actives.append($0) }
        m.applyFocus("com.apple.donotdisturb.mode.default")
        m.applyFocus("com.apple.donotdisturb.mode.default")      // lặp: bỏ qua
        m.applyFocus(nil)
        XCTAssertEqual(changes.map(\.on), [true, false])
        XCTAssertEqual(changes.last?.mode?.name, "Không làm phiền")   // báo "tắt" vẫn biết đang tắt chế độ nào
        XCTAssertEqual(actives, [true, false])
        UserDefaults.standard.removeObject(forKey: "focusMode")
    }

    @MainActor func testKeepAwakeAssertionsComeAndGo() {
        let m = ModesStore(mic: .inert)
        var events: [Bool] = []
        m.onActiveChange = { events.append($0) }
        m.setKeepAwake(true, minutes: 5)
        XCTAssertTrue(m.keepAwake); XCTAssertNotNil(m.keepAwakeUntil)
        m.setKeepAwake(false)
        XCTAssertFalse(m.keepAwake); XCTAssertNil(m.keepAwakeUntil)
        XCTAssertEqual(events, [true, false])
    }
}

final class RequiredZonesTests: XCTestCase {
    func testRequiredZonesAreSanFranciscoNewYorkShanghai() {
        XCTAssertEqual(WorldClock.requiredZones.map(WorldClock.city), ["San Francisco", "New York", "Shanghai"])
        XCTAssertEqual(WorldClock.defaultZones, WorldClock.requiredZones)
        XCTAssertTrue(WorldClock.requiredZones.allSatisfy { TimeZone(identifier: $0) != nil })
    }

    func testWithRequiredZonesPrependsAndKeepsExtras() {
        XCTAssertEqual(WorldClock.withRequiredZones(["America/New_York", "Asia/Shanghai"]), WorldClock.requiredZones)
        XCTAssertEqual(WorldClock.withRequiredZones(["Asia/Tokyo", "America/New_York"]),
                       WorldClock.requiredZones + ["Asia/Tokyo"])
    }

    func testSanFranciscoRowUsesLosAngelesTimeZone() {
        let utc = ISO8601DateFormatter().date(from: "2026-12-01T16:00:00Z")!
        let hcm = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        let sf = WorldClock.row(zoneID: "America/Los_Angeles", at: utc, local: hcm, locale: Locale(identifier: "en_US_POSIX"))!
        XCTAssertEqual(sf.city, "San Francisco"); XCTAssertEqual(sf.time, "08:00"); XCTAssertEqual(sf.difference, "-15h")
    }

    func testDaytimeIcon() {
        XCTAssertTrue(ClockPageViewProbe.isDay("12:00")); XCTAssertFalse(ClockPageViewProbe.isDay("23:38")); XCTAssertFalse(ClockPageViewProbe.isDay("05:59"))
    }
}
