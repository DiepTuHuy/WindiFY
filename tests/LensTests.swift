import XCTest
@testable import Windify

@MainActor
final class LensShapeStateTests: XCTestCase {
    func testSpringSettlesOnTargetAndOvershootsWhenGrowing() {
        let s = LensShapeState()
        s.target = CGSize(width: 260, height: 32)
        _ = s.advance(1.0 / 60)                 // lần đầu: bắt đầu từ đích
        s.target = CGSize(width: 600, height: 200)
        var maxW: CGFloat = 0
        var steps = 0
        while s.advance(1.0 / 120), steps < 2000 { maxW = max(maxW, s.size.width); steps += 1 }
        XCTAssertEqual(s.size.width, 600, accuracy: 0.1)
        XCTAssertEqual(s.size.height, 200, accuracy: 0.1)
        XCTAssertGreaterThan(maxW, 600, "lò xo phình phải nảy quá đích một chút (damping 0.72)")
        XCTAssertLessThan(steps, 1200, "phải ổn định trong ~10 giây mô phỏng")
    }

    func testFirstExpansionStartsFromPreviousTargetEvenIfNeverAdvanced() {
        let s = LensShapeState()
        s.target = CGSize(width: 260, height: 32)     // peek, view kính chưa bật nên chưa ai gọi advance
        s.target = CGSize(width: 600, height: 200)    // mở rộng
        _ = s.advance(1.0 / 120)
        XCTAssertLessThan(s.size.width, 300, "phải nở từ kích thước peek, không nhảy thẳng tới kích thước cuối")
    }

    func testRetargetMidFlightKeepsMotion() {
        let s = LensShapeState()
        s.target = CGSize(width: 260, height: 32); _ = s.advance(0.01)
        s.target = CGSize(width: 600, height: 200)
        for _ in 0..<20 { _ = s.advance(1.0 / 120) }
        let mid = s.size.width
        s.target = CGSize(width: 260, height: 32)     // thu lại giữa chừng
        XCTAssertEqual(s.size.width, mid, "đổi đích giữa chừng không được reset kích thước")
    }
}
