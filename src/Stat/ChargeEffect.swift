import SwiftUI

/// Hiệu ứng cắm / rút sạc: đảo dãn DỌC xuống dưới với đúng bề ngang notch vật lý (chỗ chứa chữ "Đang sạc · 66%"),
/// và một vệt sáng chạy MỘT lượt quanh viền đảo rồi tắt (không có viền sáng nào nằm lại).
struct ChargeEffect: Equatable, Identifiable {
    let id = UUID()
    let start = Date()
    var event: PowerEvent
    var percent: Int

    var tint: Color { event == .unplugged ? .white : chargeGreen }
    var title: String {
        switch event { case .plugged: "Đang sạc"; case .unplugged: "Đã rút sạc"; case .full: "Pin đầy" }
    }
    /// Biểu tượng pin theo mức; cắm sạc / đầy luôn có tia sét.
    var symbol: String {
        switch event {
        case .plugged, .full: return "battery.100percent.bolt"
        case .unplugged:
            switch percent { case 88...: return "battery.100percent"; case 63...: return "battery.75percent"
            case 38...: return "battery.50percent"; case 13...: return "battery.25percent"; default: return "battery.0percent" }
        }
    }
}

let chargeGreen = Color(red: 0.36, green: 0.88, blue: 0.46)

/// Peek dọc: bề ngang = notch (peekExtraWidth 0), thêm một hàng bên dưới notch chứa biểu tượng pin + trạng thái + phần trăm.
@MainActor @Observable
final class PowerPeekState {
    var effect = ChargeEffect(event: .plugged, percent: 0)
}

@MainActor
final class PowerPeekActivity: IslandActivity {
    let id = "power.peek"
    let priority = 91
    let symbol = "bolt.fill"
    let state = PowerPeekState()
    var peekExtraWidth: CGFloat { 0 }
    var peekExtraHeight: CGFloat { 36 }
    var expandedSize: CGSize { CGSize(width: 420, height: 90) }

    func below() -> AnyView { AnyView(PowerPeekRow(state: state)) }
    func expanded() -> AnyView { AnyView(PowerPeekRow(state: state)) }
}

private struct PowerPeekRow: View {
    let state: PowerPeekState

    var body: some View {
        let fx = state.effect
        HStack(spacing: 7) {
            Image(systemName: fx.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(fx.tint)
            Text(fx.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
            Text("·").foregroundStyle(.white.opacity(0.45))
            Text("\(fx.percent)%").font(.system(size: 12.5, weight: .semibold).monospacedDigit()).foregroundStyle(fx.tint)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 2)
    }
}

/// Một vệt sáng chạy từ trái sang phải dọc viền đảo đúng MỘT lượt (easeInOut), rồi không còn gì được vẽ.
struct ChargeGlow<S: Shape>: View {
    let shape: S
    let effect: ChargeEffect?
    static var duration: Double { 1.25 }

    var body: some View {
        if let fx = effect, Date().timeIntervalSince(fx.start) < Self.duration + 0.1 {
            TimelineView(.animation) { ctx in
                let f = min(max(ctx.date.timeIntervalSince(fx.start) / Self.duration, 0), 1)
                if f < 1 {
                    let e = f * f * (3 - 2 * f)
                    let c = -0.3 + 1.6 * e
                    let fade = min(1, min(f * 7, (1 - f) * 7))      // vào / ra mờ dần, không nhấp nháy
                    let core = LinearGradient(stops: [.init(color: fx.tint.opacity(0), location: 0), .init(color: .white.opacity(0.95 * fade), location: 0.5),
                                                      .init(color: fx.tint.opacity(0), location: 1)],
                                              startPoint: UnitPoint(x: c - 0.2, y: 0.5), endPoint: UnitPoint(x: c + 0.2, y: 0.5))
                    let halo = LinearGradient(stops: [.init(color: fx.tint.opacity(0), location: 0), .init(color: fx.tint.opacity(fade), location: 0.5),
                                                      .init(color: fx.tint.opacity(0), location: 1)],
                                              startPoint: UnitPoint(x: c - 0.32, y: 0.5), endPoint: UnitPoint(x: c + 0.32, y: 0.5))
                    ZStack {
                        shape.stroke(halo, lineWidth: 7).blur(radius: 5)
                        shape.stroke(halo, lineWidth: 2.4)
                        shape.stroke(core, lineWidth: 1.6)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}
