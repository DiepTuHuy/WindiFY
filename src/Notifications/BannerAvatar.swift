import AppKit
import ApplicationServices

/// Ảnh người gửi (avatar) cho thông báo của app nhắn tin.
/// Banner của macOS vẽ avatar người gửi vào ô biểu tượng bên trái, nhưng nó KHÔNG có phần tử AX nào chứa ảnh; nên Windify chụp chính
/// cửa sổ banner (đang nằm ngoài màn hình) rồi cắt ô biểu tượng. Chụp được cả cửa sổ ở (-3000,-3000) bằng `CGWindowListCreateImage`
/// (ScreenCaptureKit thì KHÔNG: lỗi -3811). Cần quyền Ghi màn hình; chưa có thì bỏ qua, vẫn hiện logo app như cũ.
enum BannerAvatar {
    /// App nhắn tin (so khớp tên đã bỏ dấu, chữ thường, "chứa"). Chỉ các app này mới thử lấy avatar.
    static let messagingNames = ["messages", "tin nhan", "imessage", "telegram", "zalo", "discord", "whatsapp", "messenger", "slack",
                                 "signal", "line", "viber", "wechat", "weixin", "kakaotalk", "skype", "teams", "element", "beeper"]

    static func isMessagingApp(_ name: String) -> Bool {
        if ProcessInfo.processInfo.environment["WINDIFY_AVATAR_ANY_APP"] != nil { return true }     // chỉ để kiểm thử đường chụp bằng banner của app bất kỳ
        let n = AppIndex.normalize(name)
        return messagingNames.contains { $0 == "line" ? (n == "line") : n.contains($0) }
    }

    // MARK: Cắt ô biểu tượng
    /// Ô avatar nằm sát trái banner, căn giữa theo chiều dọc (đo: banner 345x77, biểu tượng tâm ở x≈27, y≈giữa).
    /// Đơn vị điểm, tương đối với góc trên trái của nhóm banner.
    static func iconRect(bannerSize: CGSize) -> CGRect {
        let s: CGFloat = 36
        return CGRect(x: 9, y: max(0, (bannerSize.height - s) / 2), width: s, height: s)
    }

    /// Chụp avatar của banner có khung `group` (tọa độ màn hình). nil nếu không có quyền / không chụp được / ảnh trống.
    /// Chỉ chụp ĐÚNG ô biểu tượng (72x72 px), không chụp cả cửa sổ Notification Center (toàn màn hình, ~24MB ở độ phân giải Retina:
    /// sẽ đẩy RAM vượt 100MB lúc bật kính).
    static func capture(groupFrame group: CGRect) -> NSImage? {
        guard CGPreflightScreenCaptureAccess() else { return nil }
        guard let (windowID, _) = windowContaining(group) else { return nil }
        let r = iconRect(bannerSize: group.size)
        let region = CGRect(x: group.minX + r.minX, y: group.minY + r.minY, width: r.width, height: r.height)
        guard let icon = windowImage(windowID, region: region), icon.width >= 16, !isBlank(icon) else { return nil }
        Debug.log("avatar: ảnh chụp \(icon.width)x\(icon.height)px cho vùng \(Int(r.width))x\(Int(r.height))pt")
        return NSImage(cgImage: icon, size: NSSize(width: r.width, height: r.height))
    }

    private static func windowContaining(_ group: CGRect) -> (CGWindowID, CGRect)? {
        guard let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first,
              let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for w in list where (w[kCGWindowOwnerPID as String] as? pid_t) == nc.processIdentifier {
            guard let id = w[kCGWindowNumber as String] as? UInt32, let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: b) else { continue }
            if bounds.insetBy(dx: -1, dy: -1).contains(CGPoint(x: group.midX, y: group.midY)) { return (id, bounds) }
        }
        return nil
    }

    /// `CGWindowListCreateImage` bị đánh dấu không dùng được trong SDK mới nhưng vẫn chạy: gọi qua dlsym.
    private typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    private static let createImage: CreateImage? = {
        guard let h = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
              let s = dlsym(h, "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(s, to: CreateImage.self)
    }()

    private static func windowImage(_ id: CGWindowID, region: CGRect) -> CGImage? {
        // optionIncludingWindow (1<<3): chỉ cửa sổ đó, trong vùng `region` (tọa độ màn hình).
        // boundsIgnoreFraming (1<<0) + bestResolution (1<<3): độ phân giải THẬT của màn hình (Retina 2x = 72px cho vùng 36pt).
        // Thiếu bestResolution thì ra ảnh 1x (36px) rồi bị phóng to lên nên avatar mờ (đã gặp).
        createImage?(region, 1 << 3, id, (1 << 0) | (1 << 3))?.takeRetainedValue()
    }

    // MARK: Cắt tròn sẵn
    /// Cắt `image` thành hình tròn 72x72px MỘT lần (nền trong suốt) để giao diện chỉ vẽ ảnh bitmap thẳng, không cần `clipShape` lên ảnh
    /// (mặt nạ cắt tròn của SwiftUI đi qua một lượt vẽ GPU riêng, tốn thêm RAM lúc thông báo hiện khi kính bật).
    static func circular(_ image: NSImage, pixels: Int = 72) -> NSImage? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        ctx.addEllipse(in: rect); ctx.clip()
        ctx.interpolationQuality = .high
        // scaledToFill: phủ kín hình tròn, cắt phần thừa ở giữa
        let scale = max(CGFloat(pixels) / CGFloat(cg.width), CGFloat(pixels) / CGFloat(cg.height))
        let w = CGFloat(cg.width) * scale, h = CGFloat(cg.height) * scale
        ctx.draw(cg, in: CGRect(x: (CGFloat(pixels) - w) / 2, y: (CGFloat(pixels) - h) / 2, width: w, height: h))
        guard let out = ctx.makeImage() else { return nil }
        return NSImage(cgImage: out, size: NSSize(width: pixels / 2, height: pixels / 2))
    }

    // MARK: So sánh ảnh
    /// Ảnh thu nhỏ `n`x`n` RGB (0...1), để so sánh thô hai ảnh.
    static func thumbnail(_ image: CGImage, _ n: Int = 8) -> [Double]? {
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        var out: [Double] = []
        for i in 0..<(n * n) { for c in 0..<3 { out.append(Double(px[i * 4 + c]) / 255) } }
        return out
    }

    /// Ảnh gần như một màu (cửa sổ chưa vẽ / không có quyền thật sự): không dùng.
    static func isBlank(_ image: CGImage) -> Bool {
        guard let t = thumbnail(image) else { return true }
        let mean = t.reduce(0, +) / Double(t.count)
        return t.allSatisfy { abs($0 - mean) < 0.02 }
    }

    /// Chênh lệch trung bình (0...1) giữa hai ảnh.
    static func difference(_ a: CGImage, _ b: CGImage) -> Double? {
        guard let ta = thumbnail(a), let tb = thumbnail(b), ta.count == tb.count else { return nil }
        return zip(ta, tb).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(ta.count)
    }

    /// Màu nền của banner (đo: xám đậm 31/255) dùng để dẹt hai ảnh về cùng một nền trước khi so sánh.
    static let bannerBackground = CGColor(red: 31 / 255, green: 31 / 255, blue: 31 / 255, alpha: 1)

    /// Vẽ `image` lên khung 72x72 nền xám banner; `inset` px chừa lề (logo app trong banner nhỏ hơn ô chụp một chút).
    static func flatten(_ image: CGImage, inset: CGFloat) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: 72, height: 72, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(bannerBackground); ctx.fill(CGRect(x: 0, y: 0, width: 72, height: 72))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: inset, y: inset, width: 72 - 2 * inset, height: 72 - 2 * inset))
        return ctx.makeImage()
    }

    /// Ô biểu tượng của banner có phải chính logo app không (khi đó dùng logo app cho nét, không dùng ảnh chụp).
    /// Hai ảnh được dẹt lên cùng nền banner rồi so ở 8x8: avatar người gửi khác logo nhiều, cùng một logo thì chênh lệch nhỏ.
    /// Cùng logo (có thể khác nhẹ vì tỉ lệ/bóng) khi cả cấu trúc 8x8 gần nhau VÀ màu trung bình gần nhau; avatar ảnh thật gần như luôn lệch màu.
    static func looksLikeAppIcon(captured: NSImage, appIcon: NSImage?) -> Bool {
        guard let m = measure(captured, appIcon) else { return false }
        return m.structure < sameStructureThreshold && m.meanColor < sameMeanColorThreshold
    }
    // Hiệu chỉnh bằng MỘT banner thật (logo Script Editor: cấu trúc 0,18, màu 0,17) và một avatar giả (cấu trúc 0,39, màu 0,30): lấy giữa.
    // CHƯA kiểm với avatar thật; log debug in cả hai số cho mỗi thông báo để chỉnh lại.
    static let sameStructureThreshold = 0.28
    static let sameMeanColorThreshold = 0.23

    struct Measure { var structure: Double; var meanColor: Double }

    static func measure(_ captured: NSImage, _ appIcon: NSImage?) -> Measure? {
        guard let appIcon, let a = captured.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let b = appIcon.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let fa = flatten(a, inset: 0), let fb = flatten(b, inset: 4),
              let ta = thumbnail(fa), let tb = thumbnail(fb), ta.count == tb.count else { return nil }
        let structure = zip(ta, tb).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(ta.count)
        func mean(_ t: [Double], _ c: Int) -> Double { stride(from: c, to: t.count, by: 3).map { t[$0] }.reduce(0, +) / Double(t.count / 3) }
        let meanColor = (0..<3).reduce(0.0) { $0 + abs(mean(ta, $1) - mean(tb, $1)) } / 3
        return Measure(structure: structure, meanColor: meanColor)
    }

    /// Chỉ để ghi log hiệu chỉnh ngưỡng.
    static func differenceDescription(_ a: NSImage, _ b: NSImage?) -> String {
        guard let m = measure(a, b) else { return "n/a" }
        return String(format: "cấu trúc %.3f, màu %.3f", m.structure, m.meanColor)
    }
}
