import SwiftUI

/// Trang đồng hồ: giờ địa phương, ngày, sự kiện kế tiếp và đồng hồ thế giới.
@MainActor
final class ClockHomeActivity: IslandActivity {
    let id = "home.clock"
    let priority = 0
    let symbol = "clock.fill"
    let calendar: CalendarStore?
    var expandedSize: CGSize { CGSize(width: 540, height: 128) }

    init(calendar: CalendarStore? = nil) { self.calendar = calendar }

    func expanded() -> AnyView { AnyView(ClockHomeView(calendar: calendar)) }
}

private struct ClockHomeView: View {
    let calendar: CalendarStore?
    @AppStorage(Preferences.Key.worldClockZones) private var zonesSetting = ""

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let rows = WorldClock.decode(zonesSetting).prefix(3).compactMap { WorldClock.row(zoneID: $0, at: ctx.date) }
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ctx.date, format: .dateTime.hour().minute())
                        .font(.system(size: 50, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(ctx.date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.65))
                    nextEvent(now: ctx.date)
                }
                if !rows.isEmpty {
                    Rectangle().fill(.white.opacity(0.12)).frame(width: 1).padding(.vertical, 6)
                    VStack(spacing: 7) {
                        ForEach(rows) { r in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(r.city).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                    Text("\(WorldClock.dayLabel(r.dayOffset)) · \(r.difference)")
                                        .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Text(r.time).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                            }
                        }
                    }
                    .frame(width: 168)
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .foregroundStyle(.white)
        }
    }

    @ViewBuilder private func nextEvent(now: Date) -> some View {
        if let e = calendar?.nextEvent(now: now) {
            HStack(spacing: 5) {
                Circle().fill(Color(red: e.color[0], green: e.color[1], blue: e.color[2])).frame(width: 6, height: 6)
                Text("\(EventFormatting.timeText(e, now: now)) · \(e.title)")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
            .padding(.top, 2)
        }
    }
}
