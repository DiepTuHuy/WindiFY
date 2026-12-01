import SwiftUI
import Observation

/// Theo dõi một ScrollView ngang đã cuộn tới mép trái/phải chưa, để biết khi nào được phép vuốt sang trang khác.
@MainActor @Observable
final class ScrollEdges {
    /// Mặc định giả định danh sách TRÀN và đang ở đầu (vì lúc đó ScrollView chưa báo gì).
    var leading = true
    var trailing = false

    /// Danh sách có tràn khỏi khung nhìn không (tính từ số lượng thẻ, không cần đo).
    static func overflows(count: Int, itemWidth: CGFloat, spacing: CGFloat, padding: CGFloat, viewport: CGFloat) -> Bool {
        guard count > 0 else { return false }
        return CGFloat(count) * itemWidth + CGFloat(count - 1) * spacing + 2 * padding > viewport
    }

    /// Quy tắc cho `IslandActivity.canSwipe(toward:)`: không tràn thì cho vuốt; tràn thì chỉ cho vuốt khi đã ở mép.
    func canSwipe(toward direction: Int, overflowing: Bool) -> Bool {
        guard overflowing else { return true }
        return direction > 0 ? trailing : leading
    }
}

private struct EdgeState: Equatable { var leading: Bool; var trailing: Bool }

extension View {
    func trackHorizontalEdges(_ edges: ScrollEdges) -> some View {
        onScrollGeometryChange(for: EdgeState.self) { g in
            EdgeState(leading: g.contentOffset.x <= 2,
                      trailing: g.contentOffset.x + g.containerSize.width >= g.contentSize.width - 2)
        } action: { _, new in
            edges.leading = new.leading
            edges.trailing = new.trailing
            Debug.log("mép cuộn: đầu=\(new.leading) cuối=\(new.trailing)")
        }
    }
}
