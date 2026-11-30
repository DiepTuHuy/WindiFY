import AppKit
import Metal
import ScreenCaptureKit
import CoreMedia

/// Chụp liên tục vùng màn hình NẰM SAU đảo (loại trừ chính cửa sổ đảo) làm "hình nền" cho shader kính tự dựng.
/// Chỉ chạy khi đảo đang mở rộng và chỉ chụp đúng vùng panel ở độ phân giải điểm (1x) để tốn ít RAM/GPU.
/// Cần quyền Ghi màn hình (Screen Recording).
final class ScreenBackdrop: NSObject, SCStreamOutput, @unchecked Sendable {
    private let device: MTLDevice
    private var cache: CVMetalTextureCache?
    private var stream: SCStream?
    private let lock = NSLock()
    private var texture: MTLTexture?
    private var retained: CVMetalTexture?
    private let queue = DispatchQueue(label: "windify.backdrop", qos: .userInteractive)
    /// Gọi (trên hàng đợi chụp) mỗi khi có khung hình mới.
    var onFrame: (() -> Void)?

    init(device: MTLDevice) {
        self.device = device
        super.init()
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
    }

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }
    /// Hiện hộp thoại xin quyền (chỉ gọi khi người dùng bấm nút).
    static func requestPermission() { _ = CGRequestScreenCaptureAccess() }

    /// Khung hình mới nhất cùng bản giữ sống của nó (GPU có thể còn đang đọc khung cũ khi khung mới tới).
    func latest() -> (MTLTexture, CVMetalTexture)? {
        lock.lock(); defer { lock.unlock() }
        guard let t = texture, let r = retained else { return nil }
        return (t, r)
    }

    var isRunning: Bool { stream != nil }

    func start(region: CGRect, displayID: CGDirectDisplayID, excludingWindowIDs: [CGWindowID]) async throws {
        guard stream == nil else { return }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else { return }
        let mine = content.windows.filter { excludingWindowIDs.contains($0.windowID) }
        let cfg = SCStreamConfiguration()
        cfg.sourceRect = region
        cfg.width = max(1, Int(region.width)); cfg.height = max(1, Int(region.height))
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.queueDepth = 3
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        cfg.showsCursor = false
        let s = SCStream(filter: SCContentFilter(display: display, excludingWindows: mine), configuration: cfg, delegate: nil)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        stream = s                       // PHẢI giữ tham chiếu: nếu stream bị giải phóng thì ngừng chụp và không có khung nào
        try await s.startCapture()
    }

    func stop() async {
        guard let s = stream else { return }
        stream = nil
        try? await s.stopCapture()
        lock.lock(); texture = nil; retained = nil; lock.unlock()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let pb = CMSampleBufferGetImageBuffer(sb), let cache else { return }
        var cv: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb), 0, &cv)
        guard let cv, let tex = CVMetalTextureGetTexture(cv) else { return }
        lock.lock(); texture = tex; retained = cv; lock.unlock()
        onFrame?()
    }
}
