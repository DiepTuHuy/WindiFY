import CoreGraphics

/// Máy trạng thái thuần logic cho cú vuốt hai ngón theo chiều ngang trên trackpad.
/// Quy ước hướng: +1 = sang trang kế (ngón tay vuốt sang TRÁI, như iPhone), -1 = về trang trước.
struct SwipeGesture {
    enum Outcome: Equatable {
        /// Để sự kiện đi tiếp cho SwiftUI (cuộn bình thường).
        case passThrough
        /// Nuốt sự kiện, chưa đủ ngưỡng để chuyển trang.
        case consume
        /// Nuốt sự kiện và chuyển trang theo hướng này (chỉ phát đúng một lần cho mỗi cú vuốt).
        case switchPage(Int)
    }

    private enum State { case undecided, claimed, switched, passThrough }

    /// Quãng vuốt ngang tối thiểu để quyết định cú vuốt này là của ai.
    var claimDistance: CGFloat = 10
    /// Quãng vuốt ngang để thực sự chuyển trang.
    var switchDistance: CGFloat = 44

    private var state: State = .undecided
    private var accX: CGFloat = 0
    private var accY: CGFloat = 0
    private var direction = 0

    /// `dx`, `dy`: độ dời của NGÓN TAY (dx < 0 là ngón tay đi sang trái).
    /// `canSwitch(direction)`: trang hiện tại có cho chuyển sang hướng đó không (vd. danh sách cuộn đã tới mép chưa).
    mutating func feed(dx: CGFloat, dy: CGFloat, canSwitch: (Int) -> Bool) -> Outcome {
        switch state {
        case .passThrough:
            return .passThrough
        case .switched:
            return .consume
        case .claimed:
            accX += dx
            if abs(accX) >= switchDistance { state = .switched; return .switchPage(direction) }
            return .consume
        case .undecided:
            accX += dx; accY += dy
            if abs(accY) >= claimDistance, abs(accY) >= abs(accX) { state = .passThrough; return .passThrough }
            guard abs(accX) >= claimDistance, abs(accX) > 1.5 * abs(accY) else { return .passThrough }
            direction = accX < 0 ? 1 : -1
            guard canSwitch(direction) else { state = .passThrough; return .passThrough }
            state = .claimed
            if abs(accX) >= switchDistance { state = .switched; return .switchPage(direction) }
            return .consume
        }
    }

    /// Cú vuốt đã được nuốt (kể cả phần quán tính sau khi nhấc tay) thì vẫn phải nuốt tiếp.
    var swallowsMomentum: Bool { state == .claimed || state == .switched }

    mutating func reset() {
        state = .undecided; accX = 0; accY = 0; direction = 0
    }
}
