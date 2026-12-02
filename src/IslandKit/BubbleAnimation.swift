import SwiftUI

/// Bộ animation mô phỏng Dynamic Island trên iPhone.
/// - Phình ra: spring ít tắt dần (có overshoot), chiều ngang bật nhanh hơn chiều dọc, nên đảo "căng" ra như bong bóng.
/// - Thu lại: spring chậm hơn lúc mở một chút, tắt dần gần hết (chỉ nảy rất nhẹ), nên đảo "gập" lại êm thay vì giật về.
/// - Nội dung: hiện lên từ mờ + nhỏ + nhòe (blur), trễ một nhịp so với hình đảo. Khi thu, nội dung cũ mờ + nhòe + co dần TRONG LÚC
///   đảo đang co (không biến mất trước), còn nội dung peek mới hiện lên khi đảo gần chạm kích thước cuối.
enum Bubble {
    /// Thông số lò xo (response, dampingFraction) tách riêng để shader kính tự mô phỏng lại ĐÚNG chuyển động này (xem LensShapeState).
    static func widthSpring(growing: Bool) -> (response: Double, damping: Double) { growing ? (0.42, 0.52) : (0.40, 0.88) }
    static func heightSpring(growing: Bool) -> (response: Double, damping: Double) { growing ? (0.50, 0.62) : (0.44, 0.88) }

    static func width(growing: Bool) -> Animation {
        let s = widthSpring(growing: growing); return .spring(response: s.response, dampingFraction: s.damping)
    }
    static func height(growing: Bool) -> Animation {
        let s = heightSpring(growing: growing); return .spring(response: s.response, dampingFraction: s.damping)
    }
    static func shapeSpring(growing: Bool) -> (response: Double, damping: Double) { growing ? (0.46, 0.72) : (0.42, 0.90) }
    static func shape(growing: Bool) -> Animation {
        let s = shapeSpring(growing: growing); return .spring(response: s.response, dampingFraction: s.damping)
    }

    /// Chuyển trang (vuốt/bấm tab): trượt ngang, nảy nhẹ.
    static let page = Animation.spring(response: 0.46, dampingFraction: 0.82)

    static let contentIn = Animation.spring(response: 0.42, dampingFraction: 0.78).delay(0.07)
    /// Nội dung peek hiện lên sau khi thu từ trạng thái mở rộng: chờ đảo co gần xong rồi mới hiện (không đè lên nội dung cũ đang tan).
    static let contentInAfterCollapse = Animation.spring(response: 0.38, dampingFraction: 0.86).delay(0.16)
    static let contentOut = Animation.easeOut(duration: 0.14)
    /// Nội dung mở rộng tan đi cùng nhịp đảo co: bắt đầu ngay, mờ hẳn khi hình đảo đã co phần lớn.
    static let contentOutCollapse = Animation.timingCurve(0.4, 0.0, 0.7, 1.0, duration: 0.30)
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

/// Như `BlurScale` nhưng KHÔNG co nhỏ: chỉ mờ + nhòe. Dùng lúc đảo thu lại (nội dung không "gập" theo mà tan tại chỗ).
struct FadeBlur: ViewModifier {
    var amount: Double
    func body(content: Content) -> some View {
        content
            .opacity(1 - min(1, max(0, amount)))
            .blur(radius: max(0, 10 * amount))
    }
}

extension AnyTransition {
    static var bubble: AnyTransition {
        .asymmetric(
            insertion: AnyTransition.modifier(active: BlurScale(amount: 1), identity: BlurScale(amount: 0)).animation(Bubble.contentIn),
            removal: AnyTransition.modifier(active: BlurScale(amount: 1), identity: BlurScale(amount: 0)).animation(Bubble.contentOut))
    }

    /// Nội dung của trạng thái mở rộng (trang, header): hiện như cũ, nhưng khi bị gỡ thì mờ dần theo nhịp đảo đang co.
    static var bubbleExpanded: AnyTransition {
        .asymmetric(
            insertion: AnyTransition.modifier(active: BlurScale(amount: 1), identity: BlurScale(amount: 0)).animation(Bubble.contentIn),
            removal: AnyTransition.modifier(active: FadeBlur(amount: 1), identity: FadeBlur(amount: 0)).animation(Bubble.contentOutCollapse))
    }

    /// Nội dung peek: khi đảo vừa thu từ mở rộng (`afterCollapse`) thì hiện trễ hơn, không co, để không đè lên nội dung cũ đang tan.
    static func bubblePeek(afterCollapse: Bool) -> AnyTransition {
        .asymmetric(
            insertion: afterCollapse
                ? AnyTransition.modifier(active: FadeBlur(amount: 1), identity: FadeBlur(amount: 0)).animation(Bubble.contentInAfterCollapse)
                : AnyTransition.modifier(active: BlurScale(amount: 1), identity: BlurScale(amount: 0)).animation(Bubble.contentIn),
            removal: AnyTransition.modifier(active: BlurScale(amount: 1), identity: BlurScale(amount: 0)).animation(Bubble.contentOut))
    }
}
