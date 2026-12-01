import XCTest
import SwiftUI
@testable import Windify

@MainActor
final class IslandTests: XCTestCase {

    // MARK: - Hình học
    func testTopCenteredFrameSticksToTopAndCenters() {
        let g = NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), notchSize: CGSize(width: 185, height: 32))
        let f = g.topCenteredFrame(size: CGSize(width: 400, height: 100))
        XCTAssertEqual(f.midX, 756)
        XCTAssertEqual(f.maxY, 982)
        XCTAssertEqual(f.size, CGSize(width: 400, height: 100))
    }

    // MARK: - Hình dạng
    func testShapeFillsItsRectAndHasConcaveTopCorners() {
        let rect = CGRect(x: 0, y: 0, width: 300, height: 120)
        let path = NotchShape(topRadius: 16, bottomRadius: 30).path(in: rect)
        XCTAssertEqual(path.boundingRect, rect)
        XCTAssertTrue(path.contains(CGPoint(x: 150, y: 10)))      // thân đảo
        XCTAssertFalse(path.contains(CGPoint(x: 3, y: 12)))       // góc lõm: phần cắt bỏ ở góc trên
        XCTAssertFalse(path.contains(CGPoint(x: 18, y: 118)))     // góc dưới bo tròn
    }

    func testClosedShapeIsPlainRectangleAtTop() {
        let rect = CGRect(x: 0, y: 0, width: 185, height: 32)
        let path = NotchShape(topRadius: 0, bottomRadius: 9).path(in: rect)
        XCTAssertTrue(path.contains(CGPoint(x: 1, y: 1)))
        XCTAssertTrue(path.contains(CGPoint(x: 184, y: 1)))
    }

    func testShapeAnimatableDataRoundTrips() {
        var s = NotchShape(topRadius: 4, bottomRadius: 9)
        s.animatableData = AnimatablePair(10, 20)
        XCTAssertEqual(s.topRadius, 10); XCTAssertEqual(s.bottomRadius, 20)
    }

    // MARK: - ActivityCenter
    func testCenterPicksHighestPriorityThenLatest() {
        let c = ActivityCenter()
        let a = DemoActivity(id: "a", priority: 5, title: "a", detail: "")
        let b = DemoActivity(id: "b", priority: 9, title: "b", detail: "")
        let d = DemoActivity(id: "d", priority: 9, title: "d", detail: "")
        c.post(a); c.post(b)
        XCTAssertEqual(c.current?.id, "b")
        c.post(d)
        XCTAssertEqual(c.current?.id, "d")              // cùng ưu tiên: lấy cái đến sau
        c.remove(id: "d"); c.remove(id: "b")
        XCTAssertEqual(c.current?.id, "a")
        c.remove(id: "a")
        XCTAssertNil(c.current); XCTAssertTrue(c.isEmpty)
    }

    func testPostSameIdReplaces() {
        let c = ActivityCenter()
        c.post(DemoActivity(id: "x", title: "1", detail: ""))
        c.post(DemoActivity(id: "x", title: "2", detail: ""))
        XCTAssertEqual(c.live.count, 1)
        XCTAssertEqual((c.current as? DemoActivity)?.title, "2")
    }

    // MARK: - State machine
    private func makeModel(open: TimeInterval = 0, close: TimeInterval = 0, transient: TimeInterval = 0.05) -> IslandModel {
        let m = IslandModel(home: DemoActivity(id: "home.clock", title: "Giờ", detail: ""))
        m.timing = { IslandTiming(hoverEnabled: true, openDelay: open, closeDelay: close, transient: transient) }
        m.geometry = NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), notchSize: CGSize(width: 185, height: 32))
        return m
    }

    private func wait(until cond: () -> Bool, timeout: TimeInterval = 1) async {
        let end = Date().addingTimeInterval(timeout)
        while !cond() && Date() < end { try? await Task.sleep(for: .milliseconds(5)) }
    }

    func testSizesPerPhase() {
        let m = makeModel()
        XCTAssertEqual(m.phase, .closed)
        XCTAssertEqual(m.size, CGSize(width: 185, height: 32))
        m.expand()
        XCTAssertEqual(m.phase, .expanded)
        XCTAssertGreaterThan(m.size.width, 185)
        XCTAssertGreaterThan(m.size.height, 32)
        XCTAssertLessThanOrEqual(m.size.width, m.maxSize.width)
    }

    func testHoverOpensAndClosesWithHomeActivity() async {
        let m = makeModel()
        m.setPointerInside(true)
        await wait { m.phase == .expanded }
        XCTAssertEqual(m.phase, .expanded)
        XCTAssertEqual(m.expandedActivity?.id, "home.clock")
        m.setPointerInside(false)
        await wait { m.phase == .closed }
        XCTAssertEqual(m.phase, .closed)
        XCTAssertNil(m.expandedActivity)
    }

    func testHoverIgnoredWhenDisabled() async {
        let m = makeModel()
        m.timing = { IslandTiming(hoverEnabled: false, openDelay: 0, closeDelay: 0, transient: 0.05) }
        m.setPointerInside(true)
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(m.phase, .closed)
    }

    func testTransientActivityPeeksThenReturnsToClosed() async {
        let m = makeModel(transient: 0.05)
        m.present(DemoActivity(title: "t", detail: "d"))
        XCTAssertEqual(m.phase, .peek)
        XCTAssertGreaterThan(m.size.width, 185)
        await wait { m.phase == .closed }
        XCTAssertEqual(m.phase, .closed)
        XCTAssertTrue(m.center.isEmpty)
    }

    func testTransientWhileHoveringStaysExpandedThenShowsHome() async {
        let m = makeModel(transient: 0.05)
        m.setPointerInside(true)
        await wait { m.phase == .expanded }
        m.present(DemoActivity(id: "n", title: "n", detail: ""))
        m.expand()                                           // đang xem activity "n"
        XCTAssertEqual(m.expandedActivity?.id, "n")
        await wait { m.center.isEmpty }
        XCTAssertEqual(m.phase, .expanded)                   // con trỏ vẫn ở trong nên không thu
        XCTAssertEqual(m.expandedActivity?.id, "home.clock") // activity hết hạn thì quay về home
    }

    func testPersistentActivityKeepsPeekAfterHoverEnds() async {
        let m = makeModel()
        m.center.post(DemoActivity(id: "music", title: "m", detail: ""))
        m.setPointerInside(true)
        await wait { m.phase == .expanded }
        XCTAssertEqual(m.expandedActivity?.id, "music")      // hover mở activity ưu tiên nhất
        m.setPointerInside(false)
        await wait { m.phase == .peek }
        XCTAssertEqual(m.phase, .peek)
    }

    func testHitRectGrowsWithIsland() {
        let m = makeModel()
        let closed = m.hitRect()!
        m.expand()
        let open = m.hitRect()!
        XCTAssertGreaterThan(open.width, closed.width)
        XCTAssertEqual(open.maxY, 982 + 14)                  // dán mép trên + lề
    }
}

@MainActor
final class PagesTests: XCTestCase {
    func testSelectPageSwitchesExpandedActivity() {
        let a = DemoActivity(id: "pa", title: "A", detail: "")
        let b = DemoActivity(id: "pb", title: "B", detail: "")
        let m = IslandModel(pages: [a, b])
        m.timing = { IslandTiming(hoverEnabled: true, openDelay: 0, closeDelay: 0, transient: 1) }
        m.expand()
        XCTAssertEqual(m.expandedActivity?.id, "pa")
        m.select(pageID: "pb")
        XCTAssertEqual(m.expandedActivity?.id, "pb")
        XCTAssertEqual(m.home.id, "pb")                 // lần mở sau nhớ trang đã chọn
        m.collapse(); m.expand()
        XCTAssertEqual(m.expandedActivity?.id, "pb")
    }
}
