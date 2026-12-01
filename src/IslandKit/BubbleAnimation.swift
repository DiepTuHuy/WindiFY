import SwiftUI

/// Bộ animation mô phỏng Dynamic Island trên iPhone.
/// - Phình ra: spring ít tắt dần (có overshoot), chiều ngang bật nhanh hơn chiều dọc, nên đảo "căng" ra như bong bóng.
/// - Thu lại: spring tắt dần gần hết, gần như không nảy.
/// - Nội dung: hiện lên từ mờ + nhỏ + nhòe (blur), trễ một nhịp so với hình đảo; biến mất nhanh để không đè lên hình đang co.
enum Bubble {
    /// Thông số lò xo (response, dampingFraction) tách riêng để shader kính tự mô phỏng lại ĐÚNG chuyển động này (xem LensShapeState).
    static func widthSpring(growing: Bool) -> (response: Double, damping: Double) { growing ? (0.42, 0.52) : (0.24, 0.92) }
    static func heightSpring(growing: Bool) -> (response: Double, damping: Double) { growing ? (0.50, 0.62) : (0.26, 0.92) }

    static func width(growing: Bool) -> Animation {
        let s = widthSpring(growing: growing); return .spring(response: s.response, dampingFraction: s.damping)
    }
    static func height(growing: Bool) -> Animation {
        let s = heightSpring(growing: growing); return .spring(response: s.response, dampingFraction: s.damping)
    }
    static func shapeSpring(growing: Bool) -> (response: Double, damping: Double) { growing ? (0.46, 0.72) : (0.25, 0.92) }
    static func shape(growing: Bool) -> Animation {
        let s = shapeSpring(growing: growing); return .spring(response: s.response, dampingFraction: s.damping)
    }

    /// Chuyển trang (vuốt/bấm tab): trượt ngang, nảy nhẹ.
    static let page = Animation.spring(response: 0.46, dampingFraction: 0.82)

    static let contentIn = Animation.spring(response: 0.42, dampingFraction: 0.78).delay(0.07)
    static let contentOut = Animation.easeOut(duration: 0.14)
}

/// `amount` 0 = hiển thị bình thường, 1 = ẩn hoàn toàn (mờ, nhỏ lại, nhòe).
struct BlurScale: ViewModifier {
    var amount: Double
    func body(content: Content) -> some View {
        content
            .opacity(1 - min(1, max(0, amount)))
            .scaleEffect(1 - 0.20 * amount, anchor: .top)
            .blur(radius: max(0, 14 * amount))
    }
}

extension AnyTransition {
    static var bubble: AnyTransition {
        .asymmetric(
            insertion: AnyTransition.modifier(active: BlurScale(amount: 1), identity: BlurScale(amount: 0))
                .animation(Bubble.contentIn),
            removal: AnyTransition.modifier(active: BlurScale(amount: 1), identity: BlurScale(amount: 0))
                .animation(Bubble.contentOut))
    }
}
