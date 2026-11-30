import Foundation
import Observation

/// Kho sự kiện lịch: tải ngoài main thread, làm mới khi lịch đổi, mỗi phút, và khi đổi tháng đang xem.
@MainActor @Observable
final class CalendarStore {
    private(set) var access: CalendarAccess
    private(set) var events: [CalEvent] = []
    /// Ngày đầu tháng đang xem trong lưới.
    var displayedMonth: Date {
        didSet { if displayedMonth != oldValue { Debug.log("lịch: xem tháng \(displayedMonth.formatted(.dateTime.month().year()))"); refresh() } }
    }
    /// Tăng mỗi phút để các view phụ thuộc "bây giờ" tính lại.
    private(set) var minuteTick = 0

    @ObservationIgnored let provider: EventProvider
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored var now: () -> Date = { Date() }
    @ObservationIgnored var leadMinutes: () -> Int = { UserDefaults.standard.integer(forKey: Preferences.Key.calendarPeekMinutes) }
    @ObservationIgnored var peekEnabled: () -> Bool = { UserDefaults.standard.bool(forKey: Preferences.Key.calendarPeekEnabled) }
    /// Gọi khi sự kiện "sắp diễn ra" (để hiện peek) đổi: nil = không còn.
    @ObservationIgnored var onSoonChange: ((CalEvent?) -> Void)?
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var lastSoonID: String?

    init(provider: EventProvider, calendar: Calendar = .current) {
        self.provider = provider
        self.calendar = calendar
        self.access = provider.access
        self.displayedMonth = calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
    }

    func start() {
        observer = provider.observeChanges { [weak self] in Task { @MainActor in self?.refresh() } }
        refresh()
        loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                // Ngủ tới đầu phút kế tiếp.
                let n = Date(); let next = Calendar.current.nextDate(after: n, matching: DateComponents(second: 0), matchingPolicy: .nextTime) ?? n.addingTimeInterval(60)
                try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSince(n))))
                guard let self, !Task.isCancelled else { return }
                self.minuteTick += 1
                if self.minuteTick % 5 == 0 { self.refresh() } else { self.evaluateSoon() }
            }
        }
    }

    func stop() {
        loop?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func requestAccess() async {
        _ = await provider.requestAccess()
        access = provider.access
        refresh()
    }

    // MARK: Tải
    /// Khoảng cần tải: lưới tháng đang xem + 8 ngày tới (để luôn có danh sách "sắp tới").
    func fetchRange() -> (Date, Date) {
        let grid = MonthGrid.days(of: displayedMonth, calendar: calendar)
        let today = calendar.startOfDay(for: now())
        let start = min(grid.first?.date ?? today, today)
        let end = max(calendar.date(byAdding: .day, value: 1, to: grid.last?.date ?? today) ?? today,
                      calendar.date(byAdding: .day, value: 8, to: today) ?? today)
        return (start, end)
    }

    func refresh() {
        access = provider.access
        guard access == .authorized else { events = []; evaluateSoon(); return }
        generation += 1
        let gen = generation
        let (from, to) = fetchRange()
        let provider = self.provider
        Task { [weak self] in
            let list = await Task.detached(priority: .utility) { provider.events(from: from, to: to) }.value
            guard let self, gen == self.generation else { return }
            self.events = list
            self.evaluateSoon()
        }
    }

    // MARK: Truy vấn (thuần theo `now` truyền vào)
    func upcoming(now: Date, limit: Int = 6) -> [CalEvent] {
        EventFormatting.upcoming(events, now: now, limit: limit)
    }

    /// Những ngày (đầu ngày) có sự kiện trong khoảng của lưới.
    func daysWithEvents() -> Set<Date> {
        var s = Set<Date>()
        for e in events {
            var d = calendar.startOfDay(for: e.start)
            let last = e.isAllDay ? calendar.startOfDay(for: e.end.addingTimeInterval(-1)) : calendar.startOfDay(for: max(e.start, e.end.addingTimeInterval(-1)))
            var guardCount = 0
            while d <= last, guardCount < 60 {
                s.insert(d)
                d = calendar.date(byAdding: .day, value: 1, to: d) ?? last.addingTimeInterval(86400)
                guardCount += 1
            }
        }
        return s
    }

    func events(on day: Date) -> [CalEvent] {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return events.filter { $0.start < end && $0.end > start }.sorted { $0.start < $1.start }
    }

    /// Sự kiện (không phải cả ngày) bắt đầu trong vòng `within` phút tới.
    func soonEvent(now: Date, within minutes: Int) -> CalEvent? {
        let limit = now.addingTimeInterval(Double(minutes) * 60)
        return events.filter { !$0.isAllDay && $0.start > now && $0.start <= limit }.min { $0.start < $1.start }
    }

    /// Sự kiện kế tiếp còn chưa kết thúc (kể cả đang diễn ra), cho dòng "Tiếp theo" ở trang đồng hồ.
    func nextEvent(now: Date) -> CalEvent? {
        events.filter { !$0.isAllDay && $0.end > now }.min { $0.start < $1.start }
    }

    private func evaluateSoon() {
        let e = (peekEnabled() && access == .authorized) ? soonEvent(now: now(), within: max(1, leadMinutes())) : nil
        guard e?.id != lastSoonID else { return }
        lastSoonID = e?.id
        onSoonChange?(e)
    }
}
