import AppKit
import QuartzCore

/// Công cụ debug: mỗi khung hình, tự vẽ view ra bitmap và đo hộp bao của các điểm ảnh không trong suốt.
/// Dùng để phát hiện lỗi "đảo tụt khỏi notch" mà không cần chụp màn hình.
/// Quy ước: top = 0 nghĩa là dán sát mép trên của cửa sổ.
@MainActor
final class GeometryProbe: NSObject {
    struct Sample { var abs: Double = 0; var t: Double; var top: Int; var left: Int; var width: Int; var height: Int }
    private var link: CADisplayLink?
    private weak var view: NSView?
    private var start: CFTimeInterval = 0
    private(set) var samples: [Sample] = []
    private var label = ""

    func run(_ label: String, view: NSView, duration: TimeInterval, on screen: NSScreen) {
        link?.invalidate()
        self.label = label; self.view = view; samples = []; start = 0
        let l = screen.displayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in self?.finish() }
    }

    @objc private func tick(_ l: CADisplayLink) {
        guard let view, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        if start == 0 { start = l.timestamp }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.bitmapData else { return }
        let w = rep.pixelsWide, h = rep.pixelsHigh, spp = rep.samplesPerPixel, bpr = rep.bytesPerRow
        guard spp == 4 else { return }
        var minX = w, maxX = -1, minY = h, maxY = -1
        for y in 0..<h {
            let row = data + y * bpr
            for x in 0..<w where row[x * spp + 3] > 128 {
                if x < minX { minX = x }; if x > maxX { maxX = x }
                if y < minY { minY = y }; maxY = y
            }
        }
        let s = rep.pixelsWide > 0 ? Double(rep.pixelsWide) / view.bounds.width : 1
        samples.append(maxX < 0
            ? Sample(abs: l.timestamp, t: (l.timestamp - start) * 1000, top: -1, left: -1, width: 0, height: 0)
            : Sample(abs: l.timestamp, t: (l.timestamp - start) * 1000, top: Int(Double(minY) / s), left: Int(Double(minX) / s),
                     width: Int(Double(maxX - minX + 1) / s), height: Int(Double(maxY - minY + 1) / s)))
    }

    private func finish() {
        link?.invalidate(); link = nil
        let detached = samples.filter { $0.top > 1 }
        Debug.log("hình dạng [\(label)]: \(samples.count) khung, số khung bị TỤT khỏi mép trên (top>1) = \(detached.count), top lớn nhất = \(samples.map(\.top).max() ?? 0)")
        for s in samples.prefix(14) {
            Debug.log(String(format: "PROBE ts=%.4f top=%3d left=%3d  %3dx%3d", s.abs, s.top, s.left, s.width, s.height))
        }
    }
}
