import XCTest
@testable import Windify

final class BubbleTests: XCTestCase {
    /// Thu phải chậm hơn mức "cắt" cũ (response 0,24-0,26 làm đảo co xong trong ~3 khung hình) nhưng vẫn tắt dần gần hết dao động.
    func testCollapseSpringsAreSoftButDamped() {
        for s in [Bubble.widthSpring(growing: false), Bubble.heightSpring(growing: false), Bubble.shapeSpring(growing: false)] {
            XCTAssertGreaterThanOrEqual(s.response, 0.35, "thu quá gắt sẽ trông như bị cắt")
            XCTAssertLessThanOrEqual(s.response, 0.55, "thu quá chậm sẽ trông lề mề")
            XCTAssertGreaterThanOrEqual(s.damping, 0.85, "thu không được nảy mạnh")
        }
    }

    /// Mở vẫn nảy hơn thu (cảm giác bong bóng), và thu không nhanh hơn mở quá nhiều.
    func testGrowingStaysBouncierThanCollapsing() {
        XCTAssertLessThan(Bubble.shapeSpring(growing: true).damping, Bubble.shapeSpring(growing: false).damping)
        XCTAssertLessThan(Bubble.widthSpring(growing: true).damping, Bubble.widthSpring(growing: false).damping)
    }
}
