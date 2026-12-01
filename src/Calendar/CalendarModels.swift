import Foundation

struct CalEvent: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var color: [Double]   // r, g, b (0...1)
    var calendarName: String
}

enum CalendarAccess: Equatable, Sendable { case notDetermined, denied, authorized }

/// Nguồn sự kiện. Bản thật dùng EventKit; test và debug dùng bản giả để khỏi hiện hộp thoại xin quyền.
protocol EventProvider: Sendable {
    var access: CalendarAccess { get }
    func requestAccess() async -> Bool
    func events(from: Date, to: Date) -> [CalEvent]
    /// Gọi `handler` khi dữ liệu lịch đổi ở bên ngoài.
    func observeChanges(_ handler: @escaping @Sendable () -> Void) -> NSObjectProtocol?
}

/// Lưới tháng 6 hàng x 7 cột, bắt đầu từ `calendar.firstWeekday`.
struct GridDay: Equatable, Identifiable {
    var date: Date
    var day: Int
    var inMonth: Bool
    var id: Date { date }
}

enum MonthGrid {
    static func days(of month: Date, calendar: Calendar = .current) -> [GridDay] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        let firstWeekday = calendar.component(.weekday, from: interval.start)
        let lead = (firstWeekday - calendar.firstWeekday + 7) % 7
        guard let start = calendar.date(byAdding: .day, value: -lead, to: interval.start) else { return [] }
        return (0..<42).compactMap { i in
            guard let d = calendar.date(byAdding: .day, value: i, to: start) else { return nil }
            return GridDay(date: d, day: calendar.component(.day, from: d), inMonth: calendar.isDate(d, equalTo: month, toGranularity: .month))
        }
    }

    /// Tên các thứ (T2...CN) theo thứ tự cột của lưới.
    static func weekdaySymbols(calendar: Calendar = .current, locale: Locale = .current) -> [String] {
        var c = calendar; c.locale = locale
        let s = c.veryShortStandaloneWeekdaySymbols
        let f = c.firstWeekday - 1
        return Array(s[f...] + s[..<f])
    }
}

struct EventGroup: Equatable, Identifiable {
    var label: String
    var events: [CalEvent]
    var id: String { label }
}

enum EventFormatting {
    /// Sự kiện chưa kết thúc, sắp theo giờ bắt đầu (sự kiện cả ngày lên đầu trong ngày của nó).
    static func upcoming(_ events: [CalEvent], now: Date, limit: Int) -> [CalEvent] {
        events.filter { $0.end > now }
            .sorted { ($0.start, $0.isAllDay ? 0 : 1) < ($1.start, $1.isAllDay ? 0 : 1) }
            .prefix(limit).map { $0 }
    }

    static func group(_ events: [CalEvent], now: Date, calendar: Calendar = .current, locale: Locale = .current) -> [EventGroup] {
        var groups: [EventGroup] = []
        for e in events {
            // Sự kiện đang diễn ra bắt đầu từ hôm qua vẫn thuộc "Hôm nay".
            let day = max(e.start, calendar.startOfDay(for: now))
            let label = dayLabel(day, now: now, calendar: calendar, locale: locale)
            if let i = groups.firstIndex(where: { $0.label == label }) { groups[i].events.append(e) }
            else { groups.append(EventGroup(label: label, events: [e])) }
        }
        return groups
    }

    static func dayLabel(_ d: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        if calendar.isDate(d, inSameDayAs: now) { return "Hôm nay" }
        if let t = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(d, inSameDayAs: t) { return "Ngày mai" }
        let f = DateFormatter(); f.locale = locale; f.calendar = calendar
        f.setLocalizedDateFormatFromTemplate("EEEddMMM")
        return f.string(from: d)
    }

    static func timeText(_ e: CalEvent, now: Date, locale: Locale = .current, calendar: Calendar = .current) -> String {
        if e.isAllDay { return "Cả ngày" }
        if e.start <= now && e.end > now { return "Đang diễn ra" }
        let f = DateFormatter(); f.locale = locale; f.calendar = calendar; f.dateFormat = "HH:mm"
        return "\(f.string(from: e.start))–\(f.string(from: e.end))"
    }

    /// "12 phút", "1 giờ 5 phút"; nil nếu đã bắt đầu.
    static func untilText(_ start: Date, now: Date) -> String? {
        let s = start.timeIntervalSince(now)
        guard s > 0 else { return nil }
        let m = Int((s / 60).rounded(.up))
        if m < 60 { return "\(m) phút" }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h) giờ" : "\(h) giờ \(r) phút"
    }
}
