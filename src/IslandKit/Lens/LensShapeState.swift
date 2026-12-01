import Foundation
import QuartzCore

/// Hình đảo ĐANG animate, cho shader kính vẽ đúng hình đó.
/// `GeometryReader` của SwiftUI chỉ báo kích thước ĐÍCH (animation được áp ở bước vẽ chứ không phải bước bố cục), nên ở đây
/// mô phỏng lại đúng lò xo bong bóng (cùng response/damping với `Bubble`) cho từng chiều, tiến theo nhịp màn hình.
/// Thread-safe: SwiftUI (main thread) ghi đích, luồng vẽ kính (`LensRenderer`) tiến mô phỏng và đọc kích thước.
final class LensShapeState: @unchecked Sendable {
    private let lock = NSLock()
    private var _target: CGSize = .zero
    private var _growing = true
    private var _topRadius: CGFloat = 18
    private var _bottomRadius: CGFloat = 34
    private var _ready = false
    private var _size: CGSize = .zero
    private var vw = 0.0, vh = 0.0
    private var moving = false
    private var lastTick: CFTimeInterval = 0
    /// Thời điểm (đồng hồ CACurrentMediaTime / CADisplayLink) mà mô phỏng đã được tiến tới.
    private var simClock: CFTimeInterval = 0
    var onChange: (() -> Void)?

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }

    /// Kích thước đích (SwiftUI ghi vào).
    var target: CGSize {
        get { locked { _target } }
        set {
            let changed: Bool = locked {
                guard newValue != _target else { return false }
                let old = _target
                _target = newValue
                // Chuyển động mới bắt đầu TỪ kích thước đích cũ nếu mô phỏng đang nghỉ (kể cả khi view kính chưa bật nên chưa từng được tiến):
                // nếu không, lần mở đầu tiên sẽ nhảy thẳng tới kích thước cuối (đã thấy trong video).
                let now = CACurrentMediaTime()
                let live = moving && now - lastTick < 0.2    // đang thật sự được tiến theo nhịp màn hình
                if !live { _size = old; vw = 0; vh = 0; simClock = now }     // chuyển động bắt đầu từ lúc SwiftUI đổi đích
                moving = true
                return true
            }
            if changed { onChange?() }
        }
    }
    var growing: Bool { get { locked { _growing } } set { locked { _growing = newValue } } }
    var topRadius: CGFloat { get { locked { _topRadius } } set { locked { _topRadius = newValue } } }
    var bottomRadius: CGFloat { get { locked { _bottomRadius } } set { locked { _bottomRadius = newValue } } }
    /// Đã có khung hình nền để vẽ kính (SwiftUI chờ cờ này rồi mới cho lớp đen tan đi).
    var ready: Bool { get { locked { _ready } } set { locked { _ready = newValue } } }
    /// Kích thước hiện tại (đã mô phỏng lò xo).
    var size: CGSize { locked { _size } }

    /// Tiến mô phỏng tới thời điểm `time` (cùng hệ đồng hồ với CADisplayLink.targetTimestamp). Dùng thời gian thật để khớp animation SwiftUI.
    func advance(to time: CFTimeInterval) -> Bool {
        let dt: Double = locked { let d = min(max(time - simClock, 0), 0.1); simClock = time; return d }
        return advance(dt)
    }

    /// Tiến mô phỏng `dt` giây. Trả true nếu còn đang chuyển động.
    func advance(_ dt: Double) -> Bool {
        locked {
            lastTick = CACurrentMediaTime()
            if _size == .zero { _size = _target; moving = false; return false }       // lần đầu: bắt đầu từ đích, không nở từ 0
            let spring = Bubble.shapeSpring(growing: _growing)
            let (w, nvw, mw) = Self.step(Double(_size.width), vw, Double(_target.width), spring, dt)
            let (h, nvh, mh) = Self.step(Double(_size.height), vh, Double(_target.height), spring, dt)
            _size = CGSize(width: w, height: h); vw = nvw; vh = nvh
            moving = mw || mh
            return moving
        }
    }

    /// Dao động tắt dần: k = (2π/response)², c = 4πζ/response; tích phân Euler nửa ẩn với bước nhỏ cho ổn định.
    nonisolated static func step(_ x: Double, _ v: Double, _ target: Double, _ spring: (response: Double, damping: Double), _ dt: Double) -> (Double, Double, Bool) {
        let w0 = 2 * Double.pi / spring.response
        let k = w0 * w0, c = 2 * spring.damping * w0
        var x = x, v = v
        let n = max(1, Int((dt / 0.004).rounded(.up)))
        let h = dt / Double(n)
        for _ in 0..<n {
            v += (-k * (x - target) - c * v) * h
            x += v * h
        }
        let moving = abs(x - target) > 0.05 || abs(v) > 0.5
        if !moving { return (target, 0, false) }
        return (x, v, true)
    }
}
