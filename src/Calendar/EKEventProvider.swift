import Foundation
import EventKit
import AppKit

/// Đọc lịch hệ thống bằng EventKit (cần NSCalendarsFullAccessUsageDescription trong Info.plist).
final class EKEventProvider: EventProvider, @unchecked Sendable {
    private let store = EKEventStore()

    var access: CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .authorized
        case .notDetermined: .notDetermined
        default: .denied   // gồm cả writeOnly: chỉ ghi được, không đọc được
        }
    }

    func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    func events(from: Date, to: Date) -> [CalEvent] {
        guard access == .authorized else { return [] }
        let pred = store.predicateForEvents(withStart: from, end: to, calendars: nil)
        return store.events(matching: pred).compactMap { e in
            if e.status == .canceled { return nil }
            // Bỏ sự kiện mình đã từ chối.
            if let me = e.attendees?.first(where: { $0.isCurrentUser }), me.participantStatus == .declined { return nil }
            let ns = e.calendar.cgColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }
            var color: [Double] = [0.4, 0.6, 1]
            if let ns { color = [Double(ns.redComponent), Double(ns.greenComponent), Double(ns.blueComponent)] }
            return CalEvent(id: "\(e.eventIdentifier ?? UUID().uuidString)|\(Int(e.startDate.timeIntervalSince1970))",
                            title: e.title?.isEmpty == false ? e.title! : "(Không tiêu đề)",
                            start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                            color: color, calendarName: e.calendar.title)
        }
    }

    func observeChanges(_ handler: @escaping @Sendable () -> Void) -> NSObjectProtocol? {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in handler() }
    }
}

/// Nguồn giả cho debug/test: vài sự kiện quanh thời điểm hiện tại.
final class FakeEventProvider: EventProvider, @unchecked Sendable {
    var access: CalendarAccess
    var fixed: [CalEvent]
    init(access: CalendarAccess = .authorized, events: [CalEvent] = []) { self.access = access; self.fixed = events }
    func requestAccess() async -> Bool { access = .authorized; return true }
    func events(from: Date, to: Date) -> [CalEvent] { fixed.filter { $0.end > from && $0.start < to } }
    func observeChanges(_ handler: @escaping @Sendable () -> Void) -> NSObjectProtocol? { nil }

    static func sample(now: Date = .now) -> [CalEvent] {
        let c = Calendar.current
        func at(_ dayOffset: Int, _ h: Int, _ m: Int) -> Date {
            c.date(bySettingHour: h, minute: m, second: 0, of: c.date(byAdding: .day, value: dayOffset, to: now)!)!
        }
        return [
            CalEvent(id: "1", title: "Họp nhóm sản phẩm", start: now.addingTimeInterval(7 * 60), end: now.addingTimeInterval(52 * 60), isAllDay: false, color: [0.25, 0.55, 1], calendarName: "Công việc"),
            CalEvent(id: "2", title: "Ăn trưa với Lan", start: at(0, 23, 0), end: at(0, 23, 59), isAllDay: false, color: [1, 0.6, 0.2], calendarName: "Cá nhân"),
            CalEvent(id: "3", title: "Sinh nhật mẹ", start: c.startOfDay(for: at(1, 0, 0)), end: at(1, 23, 59), isAllDay: true, color: [1, 0.35, 0.45], calendarName: "Gia đình"),
            CalEvent(id: "4", title: "Nộp báo cáo quý", start: at(2, 9, 30), end: at(2, 10, 0), isAllDay: false, color: [0.25, 0.55, 1], calendarName: "Công việc"),
        ]
    }
}
