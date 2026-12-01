import AppKit
import ImageIO
import SwiftUI

/// Giải mã ảnh ở ĐÚNG kích thước cần hiển thị bằng ImageIO (thumbnail), thay vì giải mã cả ảnh gốc.
/// Ảnh chụp màn hình 2242x1156 giải mã đầy đủ tốn ~10 MB; bản đủ cho thẻ clipboard 116x62pt chỉ ~0,1 MB.
/// Xem ARCHITECTURE.md mục "Hiệu năng/Bộ nhớ".
enum ImageDownsampler {
    /// Cạnh dài (pixel) cần giải mã để ảnh kích thước `source` PHỦ KÍN (aspect fill) khung `target` (pixel).
    /// Không bao giờ lớn hơn ảnh gốc (không phóng to), tối thiểu 1.
    static func fillMaxPixel(source: CGSize, target: CGSize) -> Int {
        guard source.width > 0, source.height > 0, target.width > 0, target.height > 0 else { return 1 }
        let scale = max(target.width / source.width, target.height / source.height)
        let longSide = max(source.width, source.height)
        return max(1, Int(min(longSide, (longSide * scale).rounded(.up))))
    }

    /// Kích thước điểm ảnh của ảnh (đọc header, không giải mã).
    static func pixelSize(of src: CGImageSource) -> CGSize? {
        guard let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue else { return nil }
        // Ảnh xoay 90° (EXIF 5...8) thì đổi chiều.
        let o = (p[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        return o >= 5 ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    /// Giải mã với cạnh dài tối đa `maxPixel` (giữ tỉ lệ, áp hướng EXIF, giải mã ngay để không dồn việc sang lúc vẽ).
    static func image(from src: CGImageSource, maxPixel: Int) -> CGImage? {
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixel),
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    static func image(data: Data, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return image(from: src, maxPixel: maxPixel)
    }

    /// Ảnh đủ phủ kín khung `points` (pt) ở hệ số `scale` (2 trên màn Retina).
    static func image(url: URL, fillPoints points: CGSize, scale: CGFloat) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let target = CGSize(width: points.width * scale, height: points.height * scale)
        let maxPixel = pixelSize(of: src).map { fillMaxPixel(source: $0, target: target) } ?? Int(max(target.width, target.height))
        return image(from: src, maxPixel: maxPixel)
    }

    static func nsImage(_ cg: CGImage) -> NSImage { NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)) }

    /// Số byte điểm ảnh đã giải mã (dùng làm "cost" cho NSCache).
    static func cost(of cg: CGImage) -> Int { cg.bytesPerRow * cg.height }
}

/// Ảnh thu nhỏ của file (thẻ clipboard, shelf): cache trong bộ nhớ CÓ GIỚI HẠN, giải mã ngoài main thread.
/// Trước đây: ảnh 360px giữ mãi trong NSCache không giới hạn, cộng bản sao CoreAnimation, ~30 MB với 49 ảnh chụp màn hình.
@MainActor
enum Thumbnails {
    /// Giới hạn tổng số byte điểm ảnh đang giữ (≈ 50 thẻ clipboard).
    static let costLimit = 6 << 20
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.totalCostLimit = costLimit
        c.countLimit = 120
        return c
    }()

    static var screenScale: CGFloat { NSScreen.main?.backingScaleFactor ?? 2 }

    static func key(_ url: URL, _ points: CGSize) -> NSString { "\(url.path)|\(Int(points.width))x\(Int(points.height))" as NSString }

    static func cached(_ url: URL, fill points: CGSize) -> NSImage? { cache.object(forKey: key(url, points)) }

    /// Tải (giải mã trên luồng nền) rồi đưa vào cache.
    static func load(_ url: URL, fill points: CGSize) async -> NSImage? {
        if let hit = cached(url, fill: points) { return hit }
        let scale = screenScale
        guard let cg = await Task.detached(priority: .userInitiated, operation: {
            ImageDownsampler.image(url: url, fillPoints: points, scale: scale)
        }).value else { return nil }
        let img = ImageDownsampler.nsImage(cg)
        cache.setObject(img, forKey: key(url, points), cost: ImageDownsampler.cost(of: cg))
        return img
    }

    /// Bỏ toàn bộ ảnh thu nhỏ (khi đảo thu lại: các thẻ không còn hiện nên không cần giữ điểm ảnh).
    static func purge() { cache.removeAllObjects() }
}

/// Ảnh thu nhỏ phủ kín khung (aspect fill) của một file ảnh, giải mã bất đồng bộ đúng kích thước khung.
/// Chưa tải xong thì trống (cùng khung), tải lỗi thì hiện `fallback`.
struct FileThumbnail<Fallback: View>: View {
    let url: URL
    /// Kích thước khung hiển thị (pt) để tính số điểm ảnh cần giải mã.
    let fill: CGSize
    @ViewBuilder var fallback: () -> Fallback
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        // Khung LUÔN đúng bằng kích thước được đề xuất: ảnh nằm trong `overlay` rồi bị cắt (clipped), nên ảnh quá rộng/quá cao không còn làm
        // giãn bố cục của thẻ (trước đây `scaledToFill` trần làm khung rộng bằng cả ảnh: ảnh chụp 10:1 tràn qua các thẻ bên cạnh, nút ghim/xóa lệch chỗ).
        Color.clear
            .overlay {
                if let img = image ?? Thumbnails.cached(url, fill: fill) {
                    Image(nsImage: img).resizable().scaledToFill()
                } else if failed {
                    fallback()
                }
            }
            .clipped()
        .task(id: url) {
            guard image == nil, Thumbnails.cached(url, fill: fill) == nil else { return }
            image = await Thumbnails.load(url, fill: fill)
            failed = image == nil
        }
    }
}
