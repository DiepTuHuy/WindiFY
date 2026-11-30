import XCTest
import AppKit
@testable import Windify

/// Các thay đổi để giảm bộ nhớ (ARCHITECTURE.md mục "Hiệu năng/Bộ nhớ"): giải mã ảnh đúng cỡ, cache có giới hạn,
/// không giữ dữ liệu ảnh bìa thừa.
@MainActor
final class MemoryTests: XCTestCase {

    /// PNG `w`x`h` có nội dung (sọc màu) để bộ nén không làm nó quá nhỏ.
    private func png(_ w: Int, _ h: Int) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for i in 0..<20 {
            NSColor(hue: CGFloat(i) / 20, saturation: 0.8, brightness: 0.9, alpha: 1).setFill()
            NSRect(x: CGFloat(i) * CGFloat(w) / 20, y: 0, width: CGFloat(w) / 20 + 1, height: CGFloat(h)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }

    private func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("windify-mem-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: d) }
        return d
    }

    // MARK: Tính cỡ giải mã
    func testFillMaxPixelCoversTargetWithoutUpscaling() {
        // Ảnh chụp màn hình rộng vào khung thẻ clipboard 232x124 px: chiều cao là ràng buộc.
        XCTAssertEqual(ImageDownsampler.fillMaxPixel(source: CGSize(width: 2242, height: 1156), target: CGSize(width: 232, height: 124)), 241)
        // Ảnh dọc: chiều ngang là ràng buộc (232 px), cạnh dài phải gấp đôi.
        XCTAssertEqual(ImageDownsampler.fillMaxPixel(source: CGSize(width: 600, height: 1200), target: CGSize(width: 232, height: 124)), 464)
        // Ảnh nhỏ hơn khung: không phóng to.
        XCTAssertEqual(ImageDownsampler.fillMaxPixel(source: CGSize(width: 100, height: 50), target: CGSize(width: 232, height: 124)), 100)
        XCTAssertEqual(ImageDownsampler.fillMaxPixel(source: .zero, target: CGSize(width: 10, height: 10)), 1)
    }

    func testDownsampledFileFillsFrameAndIsSmall() throws {
        let url = try tempDir().appendingPathComponent("shot.png")
        try png(2400, 1300).write(to: url)
        let cg = try XCTUnwrap(ImageDownsampler.image(url: url, fillPoints: CGSize(width: 116, height: 62), scale: 2))
        XCTAssertGreaterThanOrEqual(cg.width, 232)       // vẫn phủ kín khung (không mờ)
        XCTAssertGreaterThanOrEqual(cg.height, 124)
        XCTAssertLessThanOrEqual(max(cg.width, cg.height), 242)
        // ~0,1 MB thay vì 12,5 MB nếu giải mã cả ảnh.
        XCTAssertLessThan(ImageDownsampler.cost(of: cg), 200_000)
    }

    func testThumbnailCacheIsBoundedAndPurgeable() async throws {
        XCTAssertLessThanOrEqual(Thumbnails.costLimit, 8 << 20)
        let dir = try tempDir()
        let size = CGSize(width: 52, height: 52)
        var urls: [URL] = []
        for i in 0..<3 {
            let u = dir.appendingPathComponent("\(i).png"); try png(1200 + i, 900).write(to: u); urls.append(u)
        }
        for u in urls {
            let img = await Thumbnails.load(u, fill: size)
            XCTAssertNotNil(img)
            XCTAssertLessThanOrEqual(max(img!.size.width, img!.size.height), 140)   // 104 px * 4:3
        }
        XCTAssertNotNil(Thumbnails.cached(urls[0], fill: size))
        Thumbnails.purge()
        XCTAssertNil(Thumbnails.cached(urls[0], fill: size))
        let missing = await Thumbnails.load(dir.appendingPathComponent("none.png"), fill: size)
        XCTAssertNil(missing)
    }

    // MARK: Ảnh bìa
    private func line(_ payload: String, diff: Bool) -> Data { Data(#"{"type":"data","diff":\#(diff),"payload":\#(payload)}"#.utf8) }

    func testStreamKeepsOnlyArtworkFingerprint() {
        var s = NowPlayingStream()
        let full = s.apply(line: line(#"{"title":"T","artworkData":"QUJDRA=="}"#, diff: false))!
        XCTAssertTrue(full.artworkChanged); XCTAssertEqual(full.artworkBase64, "QUJDRA==")
        XCTAssertNil(s.raw[NowPlayingStream.artworkKey])        // không giữ chuỗi base64 trong trạng thái ghép
        XCTAssertNotNil(s.artworkFingerprint)
        // Payload đầy đủ gửi lại cùng ảnh: không coi là ảnh mới, không trả lại base64.
        let same = s.apply(line: line(#"{"title":"T","playing":true,"artworkData":"QUJDRA=="}"#, diff: false))!
        XCTAssertFalse(same.artworkChanged); XCTAssertNil(same.artworkBase64)
        // Diff đổi ảnh.
        let changed = s.apply(line: line(#"{"artworkData":"RUZHSA=="}"#, diff: true))!
        XCTAssertTrue(changed.artworkChanged); XCTAssertEqual(changed.artworkBase64, "RUZHSA==")
        // Payload đầy đủ không có ảnh = bài không còn ảnh.
        let gone = s.apply(line: line(#"{"title":"U"}"#, diff: false))!
        XCTAssertTrue(gone.artworkChanged); XCTAssertNil(gone.artworkBase64); XCTAssertNil(s.artworkFingerprint)
    }

    func testStoreDownsamplesLargeArtwork() throws {
        let store = NowPlayingStore(adapter: nil, lyricsService: LyricsService(directory: nil))
        store.lyricsEnabled = { false }
        let info = NowPlayingInfo(payload: ["title": "T", "playing": false, "bundleIdentifier": "b"])!
        store.apply(info: info, artwork: .some(png(3000, 2000)))
        let img = try XCTUnwrap(store.artwork)
        let cg = try XCTUnwrap(img.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(max(cg.width, cg.height), NowPlayingStore.artworkMaxPixel)
        XCTAssertEqual(Double(cg.width) / Double(cg.height), 1.5, accuracy: 0.01)
        // Ảnh nhỏ giữ nguyên cỡ.
        store.apply(info: info, artwork: .some(png(300, 300)))
        XCTAssertEqual(store.artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width, 300)
        store.apply(info: info, artwork: .some(Data("không phải ảnh".utf8)))
        XCTAssertNil(store.artwork)
    }
}
