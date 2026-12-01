import AppKit
import SwiftUI

enum ArtworkColor {
    /// Màu chủ đạo của ảnh bìa: trung bình có trọng số theo độ bão hòa trên bản thu nhỏ 16x16, rồi nâng sáng/bão hòa để dùng được trên nền đen.
    static func dominant(of data: Data) -> NSColor? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 32,
              ] as CFDictionary) else { return nil }
        let w = 16, h = 16
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return average(rgba: px)
    }

    static func average(rgba px: [UInt8]) -> NSColor? {
        var r = 0.0, g = 0.0, b = 0.0, total = 0.0
        for i in stride(from: 0, to: px.count - 3, by: 4) {
            let rr = Double(px[i]) / 255, gg = Double(px[i + 1]) / 255, bb = Double(px[i + 2]) / 255
            let mx = max(rr, gg, bb), mn = min(rr, gg, bb)
            let sat = mx == 0 ? 0 : (mx - mn) / mx
            let weight = 0.05 + sat * mx            // pixel rực và sáng được ưu tiên hơn xám/đen
            r += rr * weight; g += gg * weight; b += bb * weight; total += weight
        }
        guard total > 0 else { return nil }
        let base = NSColor(red: r / total, green: g / total, blue: b / total, alpha: 1)
        var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, a: CGFloat = 0
        base.usingColorSpace(.deviceRGB)?.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &a)
        return NSColor(hue: hue, saturation: min(1, max(sat, 0.35) * 1.15), brightness: min(1, max(bri, 0.78)), alpha: 1)
    }
}
