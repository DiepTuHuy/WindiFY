import AppKit
import QuartzCore

/// Đo độ mượt khi bật WINDIFY_DEBUG: đếm khung hình bị trễ trên main thread trong một khoảng thời gian.
/// Chỉ phát hiện nghẽn main thread; nghẽn ở render server (WindowServer) thì không thấy ở đây.
@MainActor
final class FrameMonitor: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var gaps: [Double] = []
    private var label = ""

    func measure(_ label: String, for duration: TimeInterval, on screen: NSScreen) {
        stop(report: false)
        self.label = label; gaps = []; last = 0
        let l = screen.displayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in self?.stop(report: true) }
    }

    @objc private func tick(_ l: CADisplayLink) {
        if last > 0 { gaps.append((l.timestamp - last) * 1000) }
        last = l.timestamp
    }

    private func stop(report: Bool) {
        link?.invalidate(); link = nil
        guard report, !gaps.isEmpty else { return }
        let worst = gaps.max() ?? 0
        let slow = gaps.filter { $0 > 20 }.count
        Debug.log("khung hình [\(label)]: \(gaps.count) khung, trễ nhất \(Int(worst))ms, số khung >20ms = \(slow)")
    }
}
