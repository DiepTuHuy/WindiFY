import XCTest
import SwiftUI
@testable import Windify

@MainActor
final class GlassTests: XCTestCase {
    func testCompositorGlassIsAvailableOnThisMac() throws {
        // Máy phát triển là macOS 26+: phải có đủ lớp/bộ lọc riêng của bộ ghép hình. Nếu một bản macOS sau này đổi tên, app tự rơi về đường dự phòng
        // và test này báo để biết mà cập nhật.
        try XCTSkipUnless(ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)))
        XCTAssertTrue(CAGlassView.isAvailable)
    }

    func testFilterAppliesKnownKeysAndIgnoresUnknown() throws {
        try XCTSkipUnless(CAGlassView.isAvailable)
        var style = CAGlassView.Style()
        style.innerRefraction = -41; style.aberrationAmount = 5
        style.extra = ["inputNoSuchKeyAtAll": 1]            // khóa lạ gây NSUnknownKeyException nếu ghi bừa: phải bị bỏ qua
        let f = CAGlassView.makeGlassFilter(style)
        XCTAssertNotNil(f)
        XCTAssertEqual((f?.value(forKey: "inputInnerRefractionAmount") as? NSNumber)?.doubleValue, -41)
        XCTAssertEqual((f?.value(forKey: "inputAberrationAmount") as? NSNumber)?.doubleValue, 5)
        XCTAssertEqual(f?.value(forKey: "inputSourceSublayerName") as? String, "@0")
        XCTAssertEqual((f?.value(forKey: "inputFaceOpacity") as? NSNumber)?.doubleValue, 0)         // kính trong, không mặt đục
    }

    func testClearGlassHasNoBlurUnlessAsked() throws {
        try XCTSkipUnless(CAGlassView.isAvailable)
        var clear = CAGlassView.Style(); clear.blur = 0
        let f0 = CAGlassView.makeGlassFilter(clear)
        XCTAssertEqual((f0?.value(forKey: "inputBlurOpacity0") as? NSNumber)?.doubleValue, 0)
        var blurry = CAGlassView.Style(); blurry.blur = 3
        let f1 = CAGlassView.makeGlassFilter(blurry)
        XCTAssertEqual((f1?.value(forKey: "inputBlurOpacity0") as? NSNumber)?.doubleValue, 1)
        XCTAssertEqual((f1?.value(forKey: "inputBlurRadius") as? NSNumber)?.doubleValue, 3)
    }

    func testIslandGlassBuildsLayersWithNamedSDFSource() throws {
        try XCTSkipUnless(CAGlassView.isAvailable)
        let v = CAGlassView(shape: LensShapeState())
        XCTAssertNotNil(v)
        let backdrop = v?.layer?.sublayers?.first
        XCTAssertEqual(backdrop?.name, "@0")                 // bộ lọc tìm hình kính theo tên lớp con "@0"
        XCTAssertEqual(backdrop?.sublayers?.first?.name, "@0")
        XCTAssertEqual((backdrop?.filters as? [NSObject])?.count, 1)
    }

    func testCardGlassBuildsAndSizesToItsBounds() throws {
        try XCTSkipUnless(CAGlassView.isAvailable)
        let v = CAGlassCardView(cornerRadius: 30)
        XCTAssertNotNil(v)
        v?.frame = CGRect(x: 0, y: 0, width: 300, height: 120); v?.layout()
        XCTAssertEqual(v?.layer?.sublayers?.first?.frame.size, CGSize(width: 300, height: 120))
    }

    func testCardBlurCanBeChangedLive() throws {
        try XCTSkipUnless(CAGlassView.isAvailable)
        let v = try XCTUnwrap(CAGlassCardView(cornerRadius: 30, blur: 0))
        func blurOpacity() -> Double? {
            ((v.layer?.sublayers?.first?.filters as? [NSObject])?.first?.value(forKey: "inputBlurOpacity0") as? NSNumber)?.doubleValue
        }
        XCTAssertEqual(blurOpacity(), 0)             // trong suốt
        v.setBlur(8)
        XCTAssertEqual(v.blur, 8); XCTAssertEqual(blurOpacity(), 1)
        v.setBlur(0)
        XCTAssertEqual(blurOpacity(), 0)
    }

    func testBlurPreferenceDefaultsToCardDefault() {
        Preferences.register()
        // Đọc MIỀN ĐĂNG KÝ (giá trị mặc định), không đọc giá trị đã lưu: máy dev có thể đã lưu giá trị riêng.
        let registered = UserDefaults.standard.volatileDomain(forName: UserDefaults.registrationDomain)
        XCTAssertEqual(registered[Preferences.Key.lockCardBlur] as? Double, CAGlassCardView.defaultBlur)
    }

    func testIslandGradientIsBlackAtTopClearAtBottomAndMonotonic() {
        let stops = CAGlassView.darkenStops
        XCTAssertEqual(stops.first?.1, 1)
        XCTAssertLessThan(stops.last?.1 ?? 1, 0.2)               // đáy gần như chỉ còn kính (còn chút tối 12% cho chữ đọc được)
        XCTAssertGreaterThan(stops.last?.1 ?? 0, 0.05)
        XCTAssertEqual(stops.count, 49)                          // nhiều điểm mẫu: chuyển mượt, không thấy vạch
        for i in 1..<stops.count { XCTAssertLessThanOrEqual(stops[i].1, stops[i - 1].1 + 1e-9) }   // chỉ giảm dần
        // đen : kính ~ 8 : 2: điểm giữa của đoạn chuyển ở ~80% chiều cao
        let atMid = stops.min { abs($0.0 - 0.80) < abs($1.0 - 0.80) }!.1
        XCTAssertGreaterThan(atMid, 0.4); XCTAssertLessThan(atMid, 0.65)
        XCTAssertEqual(stops.first { $0.0 >= 0.50 }?.1 ?? 0, 1, accuracy: 0.05)               // còn đen đặc tới ~50%
        // không có bước nhảy lớn giữa hai điểm liền kề (mượt)
        for i in 1..<stops.count { XCTAssertLessThan(abs(stops[i].1 - stops[i - 1].1), 0.09) }
    }

    /// Đảo nằm trong space riêng của SkyLight để vẫn hiện ở Mission Control (cửa sổ thường bị ẩn ở đó; đã đo bằng CGWindowList: onscreen=false -> 1).
    func testIslandSpaceIsSeparateFromLockScreenSpaceAndIgnoresInvalidWindows() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)))
        XCTAssertTrue(SkyLightSpace.island.isAvailable)
        XCTAssertFalse(SkyLightSpace.island === SkyLightSpace.shared)
        SkyLightSpace.island.attach([])                                  // không cửa sổ: không làm gì, không lỗi
        let unshown = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)   // chưa hiện: windowNumber <= 0 phải bị bỏ qua
        SkyLightSpace.island.attach([unshown])
    }

    func testBottomEdgeLightIsBuiltWithAppleEffectAndHairlineThickness() throws {
        try XCTSkipUnless(CAGlassView.isAvailable)
        let e = try XCTUnwrap(CAGlassView.makeEdgeLight())
        XCTAssertEqual(e.sdf.name, "edgelight")
        let eff = try XCTUnwrap(e.sdf.value(forKey: "effect") as? NSObject)
        XCTAssertEqual(String(describing: type(of: eff)), "CASDFKeyFillHighlightEffect")
        XCTAssertEqual((eff.value(forKey: "keyHeight") as? NSNumber)?.doubleValue, 1)     // 1 ~ vạch sáng mảnh ~1pt (2px) như ảnh mẫu (2 từng bị chê quá dày)
        XCTAssertEqual((eff.value(forKey: "keyAngle") as? NSNumber)?.doubleValue ?? 0, -Double.pi / 2, accuracy: 1e-6)   // ánh sáng chiếu vào đáy
        XCTAssertNotNil(CAGlassView(shape: LensShapeState()))
    }
}

@MainActor
final class ThumbnailLayoutTests: XCTestCase {
    /// Ảnh quá rộng (10:1) trước đây làm khung thumbnail rộng bằng cả ảnh, tràn ra ngoài thẻ clipboard. Khung phải luôn bằng kích thước được đề xuất.
    func testWideImageNeverStretchesItsFrame() async throws {
        let w = 3000, h = 300
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.7, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wide-\(UUID().uuidString).png")
        try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let cell = CGSize(width: 116, height: 62)
        _ = await Thumbnails.load(url, fill: cell)          // đã có trong cache nên lần dựng đầu đã có ảnh
        // Đo kích thước mà FileThumbnail BÁO LẠI khi cha đề xuất đúng khung thẻ (116x62): phải đúng bằng đề xuất, không rộng theo ảnh.
        var reported: CGSize = .zero
        let probe = SizeProbe(record: { reported = $0 }) {
            VStack(alignment: .leading, spacing: 6) {
                FileThumbnail(url: url, fill: cell) { EmptyView() }.frame(maxWidth: .infinity).frame(height: 62)
                Text("x")
            }
        }
        let host = NSHostingView(rootView: probe)
        host.frame = CGRect(origin: .zero, size: CGSize(width: 116, height: 118))
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(reported.width, 0)
        XCTAssertLessThanOrEqual(reported.width, 116.5)
        XCTAssertLessThanOrEqual(reported.height, 118.5)
        Thumbnails.purge()
    }
}

/// Layout ghi lại kích thước con muốn có khi cha đề xuất `proposal` (dùng để kiểm bố cục thật mà không cần chụp ảnh).
private struct SizeProbe<Content: View>: View {
    let record: (CGSize) -> Void
    @ViewBuilder var content: () -> Content
    var body: some View { ProbeLayout(record: record) { content() }.frame(width: 116, height: 118) }
}
private struct ProbeLayout: Layout {
    let record: (CGSize) -> Void
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let s = subviews.first?.sizeThatFits(proposal) ?? .zero
        record(s)
        return CGSize(width: proposal.width ?? s.width, height: proposal.height ?? s.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }

}
