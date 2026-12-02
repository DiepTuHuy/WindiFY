import SwiftUI
import AppKit

private func eventColor(_ e: CalEvent) -> Color { Color(red: e.color[0], green: e.color[1], blue: e.color[2]) }

/// Trang lịch: lưới tháng (chấm dưới ngày có sự kiện) + danh sách sự kiện sắp tới.
/// Cũng là activity "sống" khi có sự kiện sắp bắt đầu (peek lịch + số phút còn lại).
@MainActor
final class CalendarPage: IslandActivity {
    let id = "page.calendar"
    let priority = 40
    let symbol = "calendar"
    let store: CalendarStore
    init(store: CalendarStore) { self.store = store }

    var peekExtraWidth: CGFloat { 46 }
    var expandedSize: CGSize { CGSize(width: 580, height: 206) }

    func leading() -> AnyView { AnyView(CalendarPeekLeading(store: store)) }
    func trailing() -> AnyView { AnyView(CalendarPeekTrailing(store: store)) }
    func expanded() -> AnyView { AnyView(CalendarPageView(store: store)) }
}

private struct CalendarPeekLeading: View {
    let store: CalendarStore
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let e = store.soonEvent(now: ctx.date, within: 120)
            Image(systemName: "calendar")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(e.map(eventColor) ?? .white)
                .padding(.leading, 10).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct CalendarPeekTrailing: View {
    let store: CalendarStore
    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            let mins = store.soonEvent(now: ctx.date, within: 120).map { max(1, Int((($0.start.timeIntervalSince(ctx.date)) / 60).rounded(.up))) }
            Text(mins.map { "\($0)′" } ?? "")
                .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.trailing, 10).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

// MARK: - Trang

private struct CalendarPageView: View {
    let store: CalendarStore
    @State private var selectedDay: Date?

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            monthColumn.frame(width: 214)
            Rectangle().fill(.white.opacity(0.12)).frame(width: 1).padding(.vertical, 4)
            rightColumn.frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    // MARK: Lưới tháng
    private var monthColumn: some View {
        let cal = store.calendar
        let days = MonthGrid.days(of: store.displayedMonth, calendar: cal)
        let marked = store.daysWithEvents()
        return VStack(spacing: 4) {
            HStack {
                Text(store.displayedMonth, format: .dateTime.month(.wide).year())
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                chevron("chevron.left", -1)
                chevron("chevron.right", 1)
            }
            HStack(spacing: 0) {
                ForEach(Array(MonthGrid.weekdaySymbols(calendar: cal).enumerated()), id: \.offset) { _, s in
                    Text(s).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.45)).frame(maxWidth: .infinity)
                }
            }
            VStack(spacing: 0) {
                ForEach(0..<6, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(days[(row * 7)..<(row * 7 + 7)]) { d in dayCell(d, marked: marked) }
                    }
                }
            }
        }
    }

    private func dayCell(_ d: GridDay, marked: Set<Date>) -> some View {
        let cal = store.calendar
        let isToday = cal.isDateInToday(d.date)
        let isSelected = selectedDay.map { cal.isDate($0, inSameDayAs: d.date) } ?? false
        let hasEvents = marked.contains(cal.startOfDay(for: d.date))
        return Button {
            selectedDay = isSelected ? nil : d.date
        } label: {
            VStack(spacing: 1) {
                Text("\(d.day)")
                    .font(.system(size: 11, weight: isToday ? .bold : .regular)).monospacedDigit()
                    .foregroundStyle(isToday ? .white : .white.opacity(d.inMonth ? 0.9 : 0.28))
                    .frame(width: 20, height: 19)
                    .background(Circle().fill(isToday ? Color.red : (isSelected ? .white.opacity(0.2) : .clear)))
                Circle().fill(hasEvents && d.inMonth ? .white.opacity(0.7) : .clear).frame(width: 3, height: 3)
            }
            .frame(maxWidth: .infinity, minHeight: 23)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func chevron(_ symbol: String, _ delta: Int) -> some View {
        Button {
            if let m = store.calendar.date(byAdding: .month, value: delta, to: store.displayedMonth) { store.displayedMonth = m }
            selectedDay = nil
        } label: {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                .frame(width: 24, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Cột phải
    @ViewBuilder private var rightColumn: some View {
        switch store.access {
        case .notDetermined:
            prompt(symbol: "calendar.badge.plus", text: "Cho phép Windify đọc Lịch để hiện sự kiện sắp tới",
                   button: "Cho phép truy cập") {
                NSApp.activate(ignoringOtherApps: true)   // app nền cần được kích hoạt thì hộp thoại hệ thống mới nổi lên
                Task { await store.requestAccess() }
            }
        case .denied:
            prompt(symbol: "lock.fill", text: "Windify chưa được cấp quyền đọc Lịch", button: "Mở Cài đặt hệ thống") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
            }
        case .authorized:
            TimelineView(.periodic(from: .now, by: 30)) { ctx in eventList(now: ctx.date) }
        }
    }

    private func prompt(symbol: String, text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(.white.opacity(0.7))
            Text(text).font(.system(size: 12)).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.75))
            Button(action: action) {
                Text(button).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 14).frame(height: 28).contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(.blue.opacity(0.35)).interactive(), in: .capsule)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func eventList(now: Date) -> some View {
        let cal = store.calendar
        let list: [CalEvent] = selectedDay.map { store.events(on: $0) } ?? store.upcoming(now: now, limit: 4)
        VStack(alignment: .leading, spacing: 6) {
            if let d = selectedDay {
                Text(d, format: .dateTime.weekday(.wide).day().month(.wide)).font(.system(size: 12, weight: .semibold))
            }
            if list.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.circle").font(.system(size: 20))
                    Text(selectedDay == nil ? "Không có sự kiện sắp tới" : "Không có sự kiện").font(.system(size: 12))
                }
                .foregroundStyle(.white.opacity(0.5)).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if selectedDay != nil {
                ForEach(list) { row($0, now: now) }
                Spacer(minLength: 0)
            } else {
                ForEach(Self.fit(EventFormatting.group(list, now: now, calendar: cal), maxHeight: 168)) { g in
                    Text(g.label).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.5)).textCase(.uppercase)
                    ForEach(g.events) { row($0, now: now) }
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// Cắt bớt sự kiện cho vừa chiều cao cột (mỗi nhóm tốn nhãn 16pt, mỗi sự kiện 31pt).
    private static func fit(_ groups: [EventGroup], maxHeight: CGFloat) -> [EventGroup] {
        var used: CGFloat = 0
        var out: [EventGroup] = []
        for g in groups {
            used += 16
            var kept: [CalEvent] = []
            for e in g.events { if used + 31 <= maxHeight { kept.append(e); used += 31 } }
            if kept.isEmpty { break }
            out.append(EventGroup(label: g.label, events: kept))
        }
        return out
    }

    private func row(_ e: CalEvent, now: Date) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5).fill(eventColor(e)).frame(width: 3, height: 25)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    Text(EventFormatting.timeText(e, now: now)).foregroundStyle(.white.opacity(0.6))
                    if let until = EventFormatting.untilText(e.start, now: now), !e.isAllDay, e.start.timeIntervalSince(now) < 3 * 3600 {
                        Text("· trong \(until)").foregroundStyle(eventColor(e))
                    }
                }
                .font(.system(size: 10.5))
            }
        }
    }
}
