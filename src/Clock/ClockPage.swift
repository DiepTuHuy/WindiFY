import SwiftUI

/// Trang đồng hồ thế giới: 3 cột, mỗi cột một thành phố (mặc định San Francisco, New York, Shanghai).
/// Không hiện giờ Việt Nam vì đồng hồ trên menu bar đã có.
@MainActor
final class ClockPage: IslandActivity {
    let id = "page.clock"
    let priority = 0
    let symbol = "clock.fill"
    var expandedSize: CGSize { CGSize(width: 540, height: 128) }

    func expanded() -> AnyView { AnyView(ClockPageView()) }
}

private struct ClockPageView: View {
    @AppStorage(Preferences.Key.worldClockZones) private var zonesSetting = ""

    var body: some View {
        // Chỉ hiện giờ:phút nên vẽ lại mỗi phút là đủ.
        TimelineView(.everyMinute) { ctx in
            let rows = WorldClock.decode(zonesSetting).prefix(3).compactMap { WorldClock.row(zoneID: $0, at: ctx.date) }
            HStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                    if i > 0 { Rectangle().fill(.white.opacity(0.12)).frame(width: 1).padding(.vertical, 8) }
                    column(r, now: ctx.date)
                }
            }
            .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 12)
            .foregroundStyle(.white)
        }
    }

    private func column(_ r: WorldClockRow, now: Date) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: Self.isDaytime(r.time) ? "sun.max.fill" : "moon.stars.fill")
                    .font(.system(size: 11)).foregroundStyle(Self.isDaytime(r.time) ? Color(red: 1, green: 0.8, blue: 0.3) : Color(red: 0.62, green: 0.65, blue: 1))
                Text(r.city).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }
            Text(r.time).font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit()
            Text("\(WorldClock.dayLabel(r.dayOffset)) · \(r.difference)")
                .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    /// 06:00–17:59 là ban ngày (chỉ để chọn biểu tượng mặt trời/trăng).
    static func isDaytime(_ hhmm: String) -> Bool {
        guard let h = Int(hhmm.prefix(2)) else { return true }
        return (6..<18).contains(h)
    }
}

/// Cho test gọi được hàm chọn biểu tượng ngày/đêm của view riêng tư.
enum ClockPageViewProbe { static func isDay(_ hhmm: String) -> Bool { ClockPageView.isDaytime(hhmm) } }
