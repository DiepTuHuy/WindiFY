import SwiftUI

/// Một "việc" mà đảo có thể hiển thị (nhạc, timer, thông báo, đồng hồ...).
/// Lõi đảo chỉ biết giao thức này; mỗi tính năng tự khai báo giao diện của mình.
@MainActor
protocol IslandActivity: AnyObject {
    var id: String { get }
    /// Số lớn hơn = quan trọng hơn (thông báo > nhạc > timer > nền).
    var priority: Int { get }
    /// Bề ngang thêm ở MỖI bên notch khi thu gọn (peek).
    var peekExtraWidth: CGFloat { get }
    /// Chiều cao thêm DƯỚI notch khi thu gọn (peek dọc: đảo dãn xuống, bề ngang giữ nguyên; thường đi kèm peekExtraWidth = 0).
    var peekExtraHeight: CGFloat { get }
    /// Nội dung vùng thêm bên dưới notch (cao `peekExtraHeight`).
    func below() -> AnyView
    /// Kích thước vùng nội dung khi mở rộng (chưa tính dải notch ở trên).
    var expandedSize: CGSize { get }
    /// Biểu tượng SF Symbol hiện trên tab (chỉ dùng cho các trang cố định).
    var symbol: String { get }

    func leading() -> AnyView
    func trailing() -> AnyView
    func expanded() -> AnyView
    /// Có cho vuốt ngang sang trang khác không? `direction` +1 = sang trang kế, -1 = trang trước.
    /// Trang có danh sách cuộn ngang chỉ cho phép khi đã cuộn tới mép.
    func canSwipe(toward direction: Int) -> Bool
}

extension IslandActivity {
    func canSwipe(toward direction: Int) -> Bool { true }
    var symbol: String { "circle.fill" }
    var peekExtraWidth: CGFloat { 44 }
    var peekExtraHeight: CGFloat { 0 }
    func below() -> AnyView { AnyView(EmptyView()) }
    func leading() -> AnyView { AnyView(EmptyView()) }
    func trailing() -> AnyView { AnyView(EmptyView()) }
}
